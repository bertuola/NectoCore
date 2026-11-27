defmodule OpenDSC.Management.Operations do
  @moduledoc """
  Single authenticated role, precondition and audit boundary for server operations.

  Resource adapters supply a trusted two-argument effect using documented core
  APIs. It receives only the current authenticated actor and parsed expected
  version (`:null` for unversioned operations). Neither an effect, provider,
  actor nor capture-ownership context may originate in client JSON. HTTP routes
  must bind a fixed reviewed operation ID, not accept one from a request body.

  All mutations and administrator-only reads, including authenticated role
  denials and invalid preconditions, require synchronized audit admission and
  outcome. Authentication failures are audited with an unknown actor for every
  route class, including unknown operations, so audit availability cannot reveal
  whether a protected operation exists. Authority is checked again inside an
  admitted effect so queueing cannot retain a revoked identity. Authenticated
  ordinary reads do not depend on the audit store.

  DOIC ledger provisioning always uses this synchronized audit boundary, even
  when a caller requests the native configuration-command shortcut.

  Definite privileged results use the core's `{:audited, original, id}` reply;
  ordinary results are unchanged. Deadline expiry never implies cancellation
  of a core operation already submitted. This module exposes no HTTP routes.

  ## Configuration

  This module reads no application environment. Trusted options are
  `timeout_ms` (100..300000, default 5000), test-only `provider`, authoritative
  capture `context`, and `anonymous` (default `false`). When the listener's
  `auth` setting is `"none"`, `anonymous: true` lets a request without an
  Authorization header run viewer operations as the fixed anonymous viewer,
  without audit. Privileged and unknown operations without a token take the
  ordinary authentication-failure path; a presented token is always verified. Authentication and ordinary reads use bounded calls;
  admitted actions share the native owner's single audit deadline.
  """

  alias OpenDSC.Management.{Audit, Auth, Authorization, Core, Input}

  @anonymous %{user_id: "anonymous", token_id: "anonymous", role: :viewer}

  @viewer ~w(
    listPeerStatuses getPeerStatus getPeerConfigurations getPeerConfiguration getConfiguration
    getLiveness getReadiness getRoutes getRoute getScreeningPolicies
    listScreeningPartners getScreeningPartner getBackendBinding listScreeningRoles getScreeningRole
    getTopologyHidingPolicies getBackendBindings listConfigurationVersions
    getConfigurationVersion getGlobalConfiguration listActiveAlarms listAlarmHistory listBackups getBackup getMetrics
  )
  @operator ~w(rollbackConfiguration acknowledgeAlarm startCapture stopCapture)
  @administrator ~w(
    setPeerAdministrativeState replaceConfiguration applyConfiguration patchConfiguration
    replaceGlobalConfiguration patchGlobalConfiguration
    createPeerConfiguration patchPeerConfiguration removePeer replaceRoutes
    addRoute updateRoute removeRoute migrateRouteIds clearRoutes replaceScreeningPolicies
    clearScreeningPolicies clearBackendBindings addScreeningPartner updateScreeningPartner
    removeScreeningPartner replaceScreeningPartners clearScreeningPartners
    addScreeningRole updateScreeningRole removeScreeningRole replaceScreeningRoles clearScreeningRoles
    addBackendBinding updateBackendBinding removeBackendBinding
    replaceTopologyHidingPolicies replaceBackendBindings createBackup restoreBackup
    createToken revokeToken rotateToken listManagementUsers changeUserRole
    listKeyMetadata rotateKey listAuditHistory provisionDoicSequenceLedger
  )
  @versioned ~w(
    setPeerAdministrativeState replaceConfiguration applyConfiguration patchConfiguration
    replaceGlobalConfiguration patchGlobalConfiguration
    createPeerConfiguration patchPeerConfiguration removePeer replaceRoutes
    addRoute updateRoute removeRoute migrateRouteIds clearRoutes replaceScreeningPolicies
    clearScreeningPolicies clearBackendBindings addScreeningPartner updateScreeningPartner
    removeScreeningPartner replaceScreeningPartners clearScreeningPartners
    addScreeningRole updateScreeningRole removeScreeningRole replaceScreeningRoles clearScreeningRoles
    addBackendBinding updateBackendBinding removeBackendBinding
    replaceTopologyHidingPolicies replaceBackendBindings rollbackConfiguration
    restoreBackup createToken revokeToken rotateToken changeUserRole rotateKey
  )
  @policies Map.new(
              for {role, operations} <- [
                    viewer: @viewer,
                    operator: @operator,
                    administrator: @administrator
                  ],
                  operation <- operations do
                {operation,
                 %{
                   minimum_role: role,
                   audited: role != :viewer,
                   versioned: operation in @versioned
                 }}
              end
            )

  @doc "Look up only a reviewed operation's role, version-precondition and audit policy."
  def policy(operation), do: Map.fetch(@policies, operation)

  @doc "Authenticate, authorize and admit a trusted server effect, never a request-supplied callback."
  def execute(operation, headers, effect, options \\ []) when is_function(effect, 2) do
    config =
      Keyword.validate!(options,
        timeout_ms: 5000,
        provider: Core.Erlang,
        context: %{},
        native_command: false,
        anonymous: false
      )

    timeout = config[:timeout_ms]

    unless is_integer(timeout) and timeout >= 100 and timeout <= 300_000 and
             is_map(config[:context]) and is_boolean(config[:native_command]) and
             is_boolean(config[:anonymous]) do
      raise ArgumentError, "invalid management operation options"
    end

    provider = config[:provider]

    {actor, result, denied} =
      case authenticate(operation, headers, config) do
        {:ok, actor} ->
          {result, denied} = dispatch(actor, operation, headers, effect, config)
          {actor, result, denied}

        {:error, _} = failure ->
          actor = %{user_id: :null, role: :null}

          result =
            Audit.execute(actor, safe_operation(operation), :null, fn -> failure end,
              timeout_ms: timeout,
              provider: provider
            )

          {actor, result, Audit.classification(failure) == :denied}
      end

    finish(actor, operation, result, denied, provider)
  end

  defp authenticate(operation, headers, config) do
    if config[:anonymous] and not List.keymember?(headers, "authorization", 0) do
      case policy(operation) do
        {:ok, %{audited: false}} -> {:ok, @anonymous}
        _ -> {:error, :unauthenticated}
      end
    else
      bounded(fn -> Auth.authenticate(headers, config[:provider]) end, config[:timeout_ms])
    end
  end

  defp dispatch(actor, operation, headers, effect, config) do
    case policy(operation) do
      {:ok, policy} ->
        native_command =
          config[:native_command] and operation != "provisionDoicSequenceLedger"

        authorization = Authorization.authorize(actor, operation, config[:context])
        expected = if policy.versioned, do: Input.if_match(headers), else: {:ok, :null}

        version =
          case expected do
            {:ok, value} -> value
            {:error, _} -> :null
          end

        invoke = fn ->
          if native_command or actor == @anonymous do
            with :ok <- authorization,
                 {:ok, version} <- expected do
              effect.(actor, version)
            end
          else
            with :ok <- authorization,
                 {:ok, current} <- Auth.authenticate(headers, config[:provider]),
                 true <- current == actor,
                 :ok <- Authorization.authorize(current, operation, config[:context]),
                 {:ok, version} <- expected do
              effect.(current, version)
            else
              false -> {:error, :forbidden}
              {:error, _} = failure -> failure
            end
          end
        end

        result =
          cond do
            policy.audited and native_command and authorization == :ok and
                match?({:ok, _}, expected) ->
              bounded(invoke, config[:timeout_ms])

            policy.audited ->
              Audit.execute(actor, operation, version, invoke,
                timeout_ms: config[:timeout_ms],
                provider: config[:provider]
              )

            true ->
              bounded(invoke, config[:timeout_ms])
          end

        {result, authorization != :ok}

      :error ->
        {{:error, :not_found}, false}
    end
  end

  defp finish(actor, operation, reply, denied, provider) do
    {original, correlation} =
      case reply do
        {:audited, result, id} -> {result, %{operation_id: id}}
        {:error, %{operation_id: id}} -> {reply, %{operation_id: id}}
        _ -> {reply, %{}}
      end

    fields =
      Map.merge(correlation, %{
        actor_id: actor.user_id,
        actor_role: actor.role,
        operation: safe_operation(operation),
        result: Audit.classification(original)
      })

    if denied or fields.result == :denied,
      do: Core.emit_event("authorization.denied", %{fields | result: :denied}, provider)

    Core.emit_event("management.request", fields, provider)
    reply
  end

  defp safe_operation(operation),
    do: if(Map.has_key?(@policies, operation), do: operation, else: :unknown_operation)

  defp bounded(effect, timeout) do
    task = Task.async(fn -> invoke_safely(effect) end)

    case Task.yield(task, timeout) do
      {:ok, result} ->
        result

      nil ->
        Task.shutdown(task, :brutal_kill)
        {:error, :core_timeout}
    end
  end

  # Never let a provider's exception payload reach Task's runtime crash report.
  defp invoke_safely(effect) do
    try do
      effect.()
    rescue
      _ -> {:error, :uncertain}
    catch
      :exit, _ -> {:error, :uncertain}
      :throw, _ -> {:error, :uncertain}
    end
  end
end
