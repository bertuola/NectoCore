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
  @methods %{"get" => :get, "post" => :post, "put" => :put, "delete" => :delete}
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
    {~w(peers list), "listPeers", [], nil},
    {~w(peers add), "addPeer", [], :stdin},
    {~w(peers remove), "removePeer", [:peer_id], nil},
    {~w(peers update), "updatePeer", [:peer_id], :stdin},
    {~w(peers enable), "setPeerAdministrativeState", [:peer_id], %{"enabled" => true}},
    {~w(peers disable), "setPeerAdministrativeState", [:peer_id], %{"enabled" => false}},
    {~w(routes show), "getRoutes", [], nil},
    {~w(routes replace), "replaceRoutes", [], :stdin},
    {~w(screening show), "getScreeningPolicies", [], nil},
    {~w(screening replace), "replaceScreeningPolicies", [], :stdin},
    {~w(topology show), "getTopologyHidingPolicies", [], nil},
    {~w(topology replace), "replaceTopologyHidingPolicies", [], nil},
    {~w(backends show), "getBackendBindings", [], nil},
    {~w(backends replace), "replaceBackendBindings", [], :stdin},
    {~w(config versions), "listConfigurationVersions", [], nil},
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
  defp argument(_, value), do: Input.identifier(value)
end
