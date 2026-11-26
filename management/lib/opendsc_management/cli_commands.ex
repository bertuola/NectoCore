defmodule OpenDSC.Management.CLICommands do
  @moduledoc """
  Fixed management command inventory and REST request translation.

  Methods, route templates and policy metadata come from the canonical OpenAPI
  document. Policy metadata is descriptive; only the server authorizes actions.
  Dynamic identifiers are single encoded path segments. Peer IDs retain their
  F10 semantics within the bounded CLI argument size; management-owned IDs
  retain their stricter limit. No command dispatches to the Erlang core or
  chooses a provider.

  Resource add/replace commands and capture start consume one bounded JSON
  object from standard input through the CLI client. F14 key operations retain
  their unavailable contracts without inventing engine results.
  """
  alias OpenDSC.Management.Input
  @external_resource Path.expand("../../openapi.json", __DIR__)
  @document @external_resource |> File.read!() |> JSON.decode!()
  @methods %{
    "get" => :get,
    "post" => :post,
    "put" => :put,
    "delete" => :delete,
    "patch" => :patch
  }
  @rest Map.new(
          for {path, item} <- @document["paths"],
              {method, operation} <- item,
              is_map_key(@methods, method) do
            {operation["operationId"],
             %{
               method: Map.fetch!(@methods, method),
               path: "/v1" <> path,
               minimum_role: operation["x-required-role"],
               audited: operation["x-audit-required"],
               paginated:
                 Enum.any?(
                   operation["parameters"] || [],
                   &(&1["$ref"] == "#/components/parameters/Limit")
                 ),
               history_bounded:
                 Enum.any?(
                   operation["parameters"] || [],
                   &(&1["$ref"] == "#/components/parameters/HistoryFrom")
                 ),
               versioned:
                 Enum.any?(
                   operation["parameters"] || [],
                   &(&1["$ref"] == "#/components/parameters/IfMatch")
                 )
             }}
          end
        )

  @definitions [
    {~w(health live), "getLiveness", [], nil},
    {~w(health ready), "getReadiness", [], nil},
    {~w(peers list), "listPeerStatuses", [], nil},
    {~w(peers show), "getPeerStatus", [:peer_id], nil},
    {~w(peers status), "listPeerStatuses", [], nil},
    {~w(peers status-one), "getPeerStatus", [:peer_id], nil},
    {~w(peers configuration), "getPeerConfigurations", [], nil},
    {~w(peers configuration-one), "getPeerConfiguration", [:peer_id], nil},
    {~w(peers replace-one), "replacePeerConfiguration", [:peer_id], :stdin},
    {~w(peers create), "createPeerConfiguration", [:peer_id], :stdin},
    {~w(peers patch-one), "patchPeerConfiguration", [:peer_id], :stdin},
    {~w(peers remove), "removePeer", [:peer_id], nil},
    {~w(peers update), "patchPeerConfiguration", [:peer_id], :stdin},
    {~w(peers enable), "patchPeerConfiguration", [:peer_id],
     %{"administrative_state" => "enabled"}},
    {~w(peers disable), "patchPeerConfiguration", [:peer_id],
     %{"administrative_state" => "disabled"}},
    {~w(routes show), "getRoutes", [], nil},
    {~w(routes replace), "replaceRoutes", [], :stdin},
    {~w(routes clear), "clearRoutes", [], nil},
    {~w(routes get), "getRoute", [:route_id], nil},
    {~w(routes add), "addRoute", [], :stdin},
    {~w(routes update), "updateRoute", [:route_id], :stdin},
    {~w(routes remove), "removeRoute", [:route_id], nil},
    {~w(routes migrate-ids), "migrateRouteIds", [], nil},
    {~w(screening show), "getScreeningPolicies", [], nil},
    {~w(screening replace), "replaceScreeningPolicies", [], :stdin},
    {~w(screening clear), "clearScreeningPolicies", [], nil},
    {~w(partners list), "listScreeningPartners", [], nil},
    {~w(partners add), "addScreeningPartner", [], :stdin},
    {~w(partners replace), "replaceScreeningPartners", [], :stdin},
    {~w(partners clear), "clearScreeningPartners", [], nil},
    {~w(partners get), "getScreeningPartner", [:partner_id], nil},
    {~w(partners update), "updateScreeningPartner", [:partner_id], :stdin},
    {~w(partners remove), "removeScreeningPartner", [:partner_id], nil},
    {~w(roles list), "listScreeningRoles", [], nil},
    {~w(roles add), "addScreeningRole", [], :stdin},
    {~w(roles replace), "replaceScreeningRoles", [], :stdin},
    {~w(roles clear), "clearScreeningRoles", [], nil},
    {~w(roles get), "getScreeningRole", [:realm, :application_id], nil},
    {~w(roles update), "updateScreeningRole", [:realm, :application_id], :stdin},
    {~w(roles remove), "removeScreeningRole", [:realm, :application_id], nil},
    {~w(topology show), "getTopologyHidingPolicies", [], nil},
    {~w(topology replace), "replaceTopologyHidingPolicies", [], :stdin},
    {~w(backends show), "getBackendBindings", [], nil},
    {~w(backends replace), "replaceBackendBindings", [], :stdin},
    {~w(backends clear), "clearBackendBindings", [], nil},
    {~w(backends get), "getBackendBinding", [:backend_id], nil},
    {~w(backends add), "addBackendBinding", [], :stdin},
    {~w(backends update), "updateBackendBinding", [:backend_id], :stdin},
    {~w(backends remove), "removeBackendBinding", [:backend_id], nil},
    {~w(config versions), "listConfigurationVersions", [], nil},
    {~w(config show), "getConfiguration", [], nil},
    {~w(config replace), "replaceConfiguration", [], :stdin},
    {~w(config apply), "applyConfiguration", [], :stdin},
    {~w(config patch), "patchConfiguration", [], :stdin},
    {~w(config view), "getConfigurationVersion", [:version], nil},
    {~w(config rollback), "rollbackConfiguration", [:version], {:fields, [:version]}},
    {~w(alarms active), "listActiveAlarms", [], nil},
    {~w(alarms history), "listAlarmHistory", [], nil},
    {~w(alarms acknowledge), "acknowledgeAlarm", [:alarm_id], nil},
    {~w(backup list), "listBackups", [], nil},
    {~w(backup view), "getBackup", [:backup_id], nil},
    {~w(backup create), "createBackup", [], nil},
    {~w(backup restore), "restoreBackup", [:backup_id], nil},
    {~w(capture start), "startCapture", [], :stdin},
    {~w(capture stop), "stopCapture", [:capture_id], nil},
    {~w(tokens create), "createToken", [:user_id, :role], {:fields, [:user_id, :role]}},
    {~w(tokens rotate), "rotateToken", [:token_id], nil},
    {~w(tokens revoke), "revokeToken", [:token_id], nil},
    {~w(users list), "listManagementUsers", [], nil},
    {~w(users set-role), "changeUserRole", [:user_id, :role], {:fields, [:role]}},
    {~w(keys list), "listKeyMetadata", [], nil},
    {~w(keys rotate), "rotateKey", [], nil},
    {~w(audit history), "listAuditHistory", [], nil}
  ]
  @inventory Enum.map(@definitions, fn {words, id, arguments, body} ->
               Map.merge(Map.fetch!(@rest, id), %{
                 command: words,
                 operation: id,
                 arguments: arguments,
                 body_policy: body,
                 token_delivery: id in ~w(createToken rotateToken)
               })
             end)

  @doc "Return the reviewed CLI inventory for help and deterministic contract/parity checks."
  def inventory, do: @inventory

  @doc "Translate exact command arguments without effects, raw-input diagnostics or dynamic atoms."
  def resolve([group, command | arguments]) do
    entry = Enum.find(@inventory, &(&1.command == [group, command]))

    with %{} <- entry,
         true <- length(arguments) == length(entry.arguments),
         {:ok, values} <- arguments(entry.arguments, arguments) do
      path =
        Enum.reduce(values, entry.path, fn {name, value}, path ->
          segment =
            URI.encode(to_string(value), fn byte -> URI.char_unreserved?(byte) and byte != ?. end)

          String.replace(path, "{" <> Atom.to_string(name) <> "}", segment)
        end)

      body =
        case entry.body_policy do
          {:fields, names} -> Map.new(names, &{Atom.to_string(&1), Map.fetch!(values, &1)})
          literal -> literal
        end

      {:ok, entry |> Map.drop([:arguments, :body_policy]) |> Map.merge(%{path: path, body: body})}
    else
      _ -> {:error, :invalid_arguments}
    end
  end

  def resolve(_), do: {:error, :invalid_arguments}

  defp arguments(names, values) do
    Enum.zip(names, values)
    |> Enum.reduce_while({:ok, %{}}, fn {name, value}, {:ok, acc} ->
      case argument(name, value) do
        {:ok, value} -> {:cont, {:ok, Map.put(acc, name, value)}}
        _ -> {:halt, {:error, :invalid_arguments}}
      end
    end)
  end

  defp argument(:role, value) when value in ~w(viewer operator administrator), do: {:ok, value}
  defp argument(:role, _), do: {:error, :invalid_arguments}

  defp argument(:version, value) when is_binary(value) and byte_size(value) in 1..126 do
    case Integer.parse(value) do
      {version, ""} when version > 0 -> {:ok, version}
      _ -> {:error, :invalid_arguments}
    end
  end

  defp argument(:version, _), do: {:error, :invalid_arguments}
  defp argument(:peer_id, value), do: Input.peer_identifier(value)
  defp argument(:route_id, value), do: Input.peer_identifier(value)
  defp argument(:partner_id, value), do: Input.peer_identifier(value)
  defp argument(:realm, value), do: Input.peer_identifier(value)
  defp argument(:application_id, value), do: Input.peer_identifier(value)
  defp argument(_, value), do: Input.identifier(value)
end
