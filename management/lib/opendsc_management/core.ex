defmodule OpenDSC.Management.Core do
  @moduledoc """
  Documented Erlang API boundary for the management adapter.

  Explicit provider injection is for in-process tests, never a request field.
  Results preserve core failure and lifecycle semantics without inventing state.
  Further providers must be documented core operations before dispatch is added.
  """

  @doc "Read core lifecycle status through the documented provider without changing its result."
  def status(provider \\ OpenDSC.Management.Core.Erlang), do: provider.status()

  @doc "Read version-bound, allowlisted configured/live peer views through the public core facade."
  def peers(provider \\ OpenDSC.Management.Core.Erlang), do: provider.peers()

  @doc "Read current native alarms through the documented F5 alarm API."
  def active_alarms(provider \\ OpenDSC.Management.Core.Erlang), do: provider.active_alarms()

  @doc "Read one version-consistent, allowlisted observability snapshot."
  def metrics_snapshot(provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.metrics_snapshot()

  @doc "Start a bounded capture using the verified actor and validated request settings."
  def start_capture(
        peer_id,
        owner_id,
        mode,
        duration_ms,
        provider \\ OpenDSC.Management.Core.Erlang
      ),
      do: provider.start_capture(peer_id, owner_id, mode, duration_ms)

  @doc "Read trusted owner and masking state for an active capture."
  def capture_info(capture_id, provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.capture_info(capture_id)

  @doc "Stop an active capture using the current authenticated owner or administrator role."
  def stop_capture(
        capture_id,
        owner_id,
        administrator?,
        provider \\ OpenDSC.Management.Core.Erlang
      ),
      do: provider.stop_capture(capture_id, owner_id, administrator?)

  @doc "Read bounded native alarm history without substituting incomplete results."
  def alarm_history(options, provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.alarm_history(options)

  @doc "Acknowledge a native alarm key with the verified operator identity."
  def acknowledge_alarm(key, operator, provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.acknowledge_alarm(key, operator)

  @doc "List authenticated backup metadata from the configured protected directory."
  def backups(options, provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.backups(options)

  @doc "Read authenticated metadata for one server-owned backup identifier."
  def backup_metadata(backup_id, provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.backup_metadata(backup_id)

  @doc "Create an online F11 backup using only server-owned paths and credentials."
  def create_backup(provider \\ OpenDSC.Management.Core.Erlang), do: provider.create_backup()

  @doc "Request an identifier-scoped F11 restore with the current F10 version precondition."
  def restore_backup(backup_id, expected_version, provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.restore_backup(backup_id, expected_version)

  @doc "Read credential-free native users; the HTTP caller must enforce administrator auditing."
  def management_users(provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.management_users()

  @doc "Read one version-bound screening role by realm and application identity."
  def management_role(realm, application, provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.management_role(realm, application)

  @doc "Read a bounded current route page from the configuration authority."
  def management_routes(limit, cursor, provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.management_routes(limit, cursor)

  @doc "Read one current route by its ID from the configuration authority."
  def management_route(id, provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.management_route(id)

  @doc "Read a bounded version-bound page of screening partners or roles."
  def management_screening_items(
        collection,
        limit,
        cursor,
        provider \\ OpenDSC.Management.Core.Erlang
      ),
      do: provider.management_screening_items(collection, limit, cursor)

  @doc "Read one screening partner without exporting unrelated configuration."
  def management_partner(id, provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.management_partner(id)

  @doc "Read a bounded version-bound page of backend bindings."
  def management_backends(limit, cursor, provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.management_backends(limit, cursor)

  @doc "Read one backend binding without exporting unrelated configuration."
  def management_backend(id, provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.management_backend(id)

  @doc "Read topology settings, one peer policy or a bounded native peer page."
  def management_topology(query, provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.management_topology(query)

  @doc "Require current provisioned authority and synchronized native audit recovery before binding."
  def prepare_management(provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.prepare_management()

  @doc "Check current credential/audit availability independently of core Diameter readiness."
  def management_readiness(provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.management_readiness()

  @doc "Verify an opaque token through the current F10 authority without caching its result."
  def authenticate(token, provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.authenticate(token)

  @doc "Read F10's public version inventory without obtaining a private runtime snapshot."
  def configuration_history(provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.configuration_history()

  @doc "Export exactly one retained F10 version using its credential-free public representation."
  def configuration_export(version, provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.configuration_export(version)

  @doc "Submit rollback and current actor together to F10's manager-atomic authority."
  def rollback_configuration(version, target, actor, provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.rollback_configuration(version, target, actor)

  @doc "Query bounded native audit history; callers must enforce administrator auditing."
  def audit_history(options, provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.audit_history(options)

  @doc "Submit a trusted resource operation and verified actor to F10's atomic authority."
  def update_configuration(version, operation, actor, provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.update_configuration(version, operation, actor)

  @doc "Submit an authenticated F10 request through the native intent/permit boundary with socket-observed source attribution."
  def configuration_command(token, request, source, provider \\ OpenDSC.Management.Core.Erlang),
    do: dispatch_configuration_command(provider, token, request, source)

  @doc "Emit an allowlisted operational event through the shared core logger, not a durability barrier."
  def emit_event(name, fields, provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.emit_event(name, fields)

  @doc "Run a trusted effect through core-owned synchronized audit admission, never an async logger flush."
  def execute_audit(context, effect, timeout, provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.execute_audit(context, effect, timeout)

  defp dispatch_configuration_command(provider, token, request, source) do
    if function_exported?(provider, :configuration_command, 3) do
      provider.configuration_command(token, request, source)
    else
      test_provider_command(provider, token, request)
    end
  end

  defp test_provider_command(provider, token, {:update, version, {:audit, _action, operation}}) do
    with {:ok, actor} <- provider.authenticate(token) do
      provider.update_configuration(version, operation, actor)
    end
  end

  defp test_provider_command(provider, token, {:update, version, operation}) do
    with {:ok, actor} <- provider.authenticate(token) do
      provider.update_configuration(version, operation, actor)
    end
  end

  defp test_provider_command(provider, token, {:rollback, version, target}) do
    with {:ok, actor} <- provider.authenticate(token) do
      provider.rollback_configuration(version, target, actor)
    end
  end

  defp test_provider_command(_, _, _), do: {:error, :invalid_request}
end

defmodule OpenDSC.Management.Core.Erlang do
  @moduledoc """
  Production provider using documented lifecycle, configuration and authentication APIs.

  The Erlang application remains independent of this Elixir adapter.
  """

  @doc "Return the documented Erlang lifecycle status or its explicit unavailable result."
  def status, do: :opendsc.status()

  @doc "Preserve the documented peer snapshot and its explicit consistency or availability errors."
  def peers, do: :opendsc.peers()

  @doc "Preserve the version-consistent, payload-free metrics snapshot and its explicit source errors."
  def metrics_snapshot, do: :opendsc.metrics_snapshot()

  @doc "Preserve core capture admission, authorization metadata and storage failures."
  def start_capture(peer_id, owner_id, mode, duration_ms),
    do: :opendsc.start_capture(peer_id, owner_id, mode, duration_ms)

  @doc "Read authoritative capture owner and masking mode for role enforcement."
  def capture_info(capture_id), do: :opendsc.capture_info(capture_id)

  @doc "Stop the named capture with the authenticated identity and administrator override."
  def stop_capture(capture_id, owner_id, administrator?),
    do: :opendsc.stop_capture(capture_id, owner_id, administrator?)

  @doc "Preserve the documented active-alarm result and explicit unavailable error."
  def active_alarms, do: :opendsc_alarm.active()

  @doc "Preserve native durable alarm history, including incompleteness, gaps and cursor errors."
  def alarm_history(options), do: :opendsc_alarm.history_query(options)

  @doc "Preserve native acknowledgement semantics and attribute the verified user."
  def acknowledge_alarm(key, operator), do: :opendsc_alarm.ack(key, operator)

  @doc "Translate optional cursors at the Elixir/Erlang boundary for the bounded protected F11 backup page."
  def backups(options) when is_map(options) do
    options = Map.update(options, :cursor, :undefined, &if(is_nil(&1), do: :undefined, else: &1))

    case :opendsc_backup.list(options) do
      {:ok, %{next_cursor: :undefined} = page} -> {:ok, %{page | next_cursor: nil}}
      result -> result
    end
  end

  def backups(options), do: :opendsc_backup.list(options)

  @doc "Authenticate one identifier-scoped F11 artifact and return bounded metadata."
  def backup_metadata(backup_id), do: :opendsc_backup.metadata(backup_id)

  @doc "Create an encrypted online backup without accepting client filesystem paths."
  def create_backup, do: :opendsc_backup.create_managed()

  @doc "Preserve F10 version checking and F11 offline-only restore behavior."
  def restore_backup(backup_id, expected_version),
    do: :opendsc_backup.restore_managed(backup_id, expected_version)

  @doc "Return the native credential-free user/version view without exposing token records."
  def management_users, do: :opendsc_config.management_users()

  @doc "Read one credential-free screening role from the configuration authority."
  def management_role(realm, application), do: :opendsc_config.management_role(realm, application)

  @doc "Preserve the version-bound native route page and explicit errors."
  def management_routes(limit, cursor), do: :opendsc_config.management_routes(limit, cursor)

  @doc "Preserve the version-bound native route item and explicit errors."
  def management_route(id), do: :opendsc_config.management_route(id)

  @doc "Delegate bounded screening pages to the configuration authority."
  def management_screening_items(collection, limit, cursor),
    do: :opendsc_config.management_screening_items(collection, limit, cursor)

  @doc "Delegate a screening partner read to the configuration authority."
  def management_partner(id), do: :opendsc_config.management_partner(id)

  @doc "Delegate bounded backend pages to the configuration authority."
  def management_backends(limit, cursor),
    do: :opendsc_config.management_backends(limit, cursor)

  @doc "Delegate one backend binding read to the configuration authority."
  def management_backend(id), do: :opendsc_config.management_backend(id)

  @doc "Read version-bound topology resources from the single configuration authority."
  def management_topology(query), do: :opendsc_config.management_topology(query)

  @doc "Activate only the fixed core audit service after F10 confirms provisioned authority."
  def prepare_management do
    with :ok <- credentials_ready(:management_authority_starting) do
      case :opendsc_audit_sup.activate() do
        {:ok, _} -> audit_ready()
        {:error, _} -> {:error, :management_audit_unavailable}
      end
    end
  end

  @doc "Check live authority and native synchronized journal availability without changing core health."
  def management_readiness do
    with :ok <- credentials_ready(), do: audit_ready()
  end

  @doc "Return the current F10 identity or its explicit invalid/unavailable result."
  def authenticate(token), do: :opendsc_config.authenticate(token)

  @doc "Preserve the documented F10 history result, including unavailable authority."
  def configuration_history, do: :opendsc_config.history()

  @doc "Preserve the credential-free export of the requested retained F10 version."
  def configuration_export(version), do: :opendsc_config.export(version)

  @doc "Preserve role-aware F10 rollback, effective credential checks and new-version results."
  def rollback_configuration(version, target, actor),
    do: :opendsc_config.rollback(version, target, actor)

  @doc "Use the public journal facade without recursively admitting another audit transaction."
  def audit_history(options), do: :opendsc.audit_history(options)

  @doc "Keep candidate construction, authority checks, validation and publication inside F10."
  def update_configuration(version, operation, actor),
    do: :opendsc_config.update(version, operation, actor)

  def configuration_command(token, request, source) do
    case :opendsc_config.command(token, request, source) do
      {:ok, %{operation_id: id} = result} when is_binary(id) ->
        {:audited, {:ok, Map.delete(result, :operation_id)}, id}

      {:error, %{operation_id: id, reason: reason}} when is_binary(id) ->
        {:audited, {:error, reason}, id}

      {:error, :audit_unavailable} ->
        {:error, %{reason: :audit_failure}}

      other ->
        other
    end
  end

  @doc "Emit a registered operational event through the shared core logging pipeline."
  def emit_event(name, fields), do: :opendsc_log.emit(name, fields)

  @doc "Preserve the documented native audit transaction result, including explicit uncertainty."
  def execute_audit(context, effect, timeout),
    do: :opendsc_audit.execute(context, effect, timeout)

  defp credentials_ready(starting \\ :management_authentication_unavailable) do
    case :opendsc_config.management_status() do
      {:ok, %{provisioned: true}} -> :ok
      {:ok, %{provisioned: false}} -> {:error, :management_not_provisioned}
      {:error, :starting} -> {:error, starting}
      {:error, :not_ready} -> {:error, :management_authentication_unavailable}
    end
  end

  defp audit_ready do
    with {:ok, timeout} <- :opendsc_audit.timeout(),
         {:ok, _} <- :opendsc_audit.history(%{limit: 1, timeout: timeout}) do
      :ok
    else
      {:error, _} -> {:error, :management_audit_unavailable}
    end
  end
end
