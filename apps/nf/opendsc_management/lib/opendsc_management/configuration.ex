defmodule OpenDSC.Management.Configuration do
  @moduledoc """
  Version-bound configuration resource construction through the public F10 API.

  Reads select resource fields from a credential-free export of the version
  captured from public history. That version may cease to be current; it is
  never substituted with a newer export. Peer edits use the same captured
  version for the manager's final compare-and-swap. Duplicate peers and invalid
  definitions remain F10 validation input, not adapter-side schema decisions.

  Resource writes submit selected fields through typed native commands.
  Whole-configuration replacement and merge patch also run inside the manager,
  which preserves current credentials rather than trusting a redacted export
  as the complete authority. The verified actor comes from the trusted operation
  boundary, never JSON. Native change results, persistence, compensation, cold
  rejection and authority errors are preserved.

  This module performs no authentication or audit admission, enables no route,
  and does not provide live peer status. HTTP controllers must use the shared
  `Router.request/5` boundary. Bulk topology configuration remains available
  through F10 exports and audited configuration commands; dedicated topology
  resources use narrow native reads and manager-atomic patches instead.

  ## Configuration

  Reads no application environment. Export decoding uses the shared 1048576-byte
  and 32-container bounds; excess is an explicit result failure. The enclosing
  operation must bound all core calls. Provider injection is trusted test
  configuration, never request input.
  """

  alias OpenDSC.Management.{Auth, Core, Input}

  @fields %{
    global: ~w(global),
    peers: ~w(peers),
    partners: ~w(partners),
    roles: ~w(roles),
    routes: ~w(routes default_route),
    screening: ~w(partners roles),
    backends: ~w(backends),
    topology: ~w(topology_hiding)
  }
  @operational_fields ~w(schema_version global peers routes default_route partners roles backends topology_hiding sctp_parameter_sets diameter_timer_sets)

  @doc "Read complete public operational configuration without credentials or publication metadata."
  def operational(provider \\ Core.Erlang) do
    with {:ok, version} <- active_version(provider),
         {:ok, document} <- document(version, provider),
         true <- document["schema_version"] == 1,
         :ok <-
           readable_fields(document, ~w(peers routes partners roles backends topology_hiding)),
         {:ok, fields} <- public_fields(Map.take(document, @operational_fields)) do
      {:ok, %{version: version, fields: fields}}
    else
      false -> {:error, :invalid_response}
      {:error, _} = error -> error
    end
  end

  @doc "Check the public operational envelope; native validation owns field semantics."
  def operational_fields?(fields),
    do: is_map(fields) and Map.keys(fields) -- @operational_fields == []

  @doc "Present native peer booleans as public administrative-state values."
  def public_fields(%{"peers" => peers} = fields) when is_list(peers) do
    with {:ok, peers} <- map_peers(peers, &public_peer/1),
         do: {:ok, Map.put(fields, "peers", peers)}
  end

  def public_fields(%{"peers" => _}), do: {:error, :invalid_response}
  def public_fields(fields) when is_map(fields), do: {:ok, fields}

  @doc "Project one peer's native administrative flag without exposing the boolean."
  def public_peer(peer) when is_map(peer) do
    case {Map.fetch(peer, "enabled"), Map.fetch(peer, "administrative_state")} do
      {{:ok, enabled}, :error} when is_boolean(enabled) ->
        {:ok,
         peer
         |> Map.delete("enabled")
         |> Map.put("administrative_state", if(enabled, do: "enabled", else: "disabled"))}

      {:error, :error} ->
        {:ok, Map.put(peer, "administrative_state", "enabled")}

      {:error, {:ok, state}} when state in ["enabled", "disabled"] ->
        {:ok, peer}

      _ ->
        {:error, :invalid_response}
    end
  end

  def public_peer(_), do: {:error, :invalid_response}

  @doc "Translate public peer envelopes before native validation; preserve merge-patch nulls."
  def native_fields(%{"peers" => peers} = fields) when is_list(peers) do
    with {:ok, peers} <- map_peers(peers, &native_peer/1),
         do: {:ok, Map.put(fields, "peers", peers)}
  end

  def native_fields(fields) when is_map(fields), do: {:ok, fields}

  @doc "Translate public administrative state, rejecting the obsolete public boolean."
  def native_peer(%{"enabled" => _}), do: {:error, :invalid_request}

  def native_peer(peer) when is_map(peer) do
    case Map.pop(peer, "administrative_state", :not_supplied) do
      {:not_supplied, peer} -> {:ok, peer}
      {"enabled", peer} -> {:ok, Map.put(peer, "enabled", true)}
      {"disabled", peer} -> {:ok, Map.put(peer, "enabled", false)}
      {nil, peer} -> {:ok, Map.put(peer, "enabled", nil)}
      _ -> {:error, :invalid_request}
    end
  end

  def native_peer(_), do: {:error, :invalid_request}

  defp map_peers(peers, convert) do
    Enum.reduce_while(peers, {:ok, []}, fn peer, {:ok, acc} ->
      case convert.(peer) do
        {:ok, peer} -> {:cont, {:ok, [peer | acc]}}
        {:error, _} = error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, peers} -> {:ok, Enum.reverse(peers)}
      error -> error
    end
  end

  @doc "Read selected configuration fields and their exact retained F10 version, not live peer status."
  def read(resource, provider \\ Core.Erlang) do
    with {:ok, fields} <- resource_fields(resource),
         {:ok, version} <- active_version(provider),
         {:ok, document} <- document(version, provider),
         :ok <- readable_fields(document, fields) do
      {:ok, %{version: version, fields: Map.take(document, fields)}}
    end
  end

  @doc "Update selected fields of one peer through the typed, audited F10 command."
  def update_peer_command(version, id, fields, conn, provider \\ Core.Erlang)

  def update_peer_command(version, id, fields, conn, provider)
      when is_integer(version) and version > 0 and is_binary(id) and is_map(fields) do
    Auth.configuration_command_from_conn(
      conn,
      {:update, version, {:audit, :update_peer, {:update_peer, id, fields}}},
      provider
    )
  end

  def update_peer_command(_version, _id, _fields, conn, provider),
    do: Auth.configuration_command_from_conn(conn, :invalid_request, provider)

  @doc "Replace only named resource fields using F10's manager-atomic, actor-authorized primitive."
  def replace(resource, version, fields, actor, provider \\ Core.Erlang) do
    with {:ok, allowed} <- resource_fields(resource),
         true <- is_map(fields) and map_size(fields) > 0 and Map.keys(fields) -- allowed == [] do
      Core.update_configuration(version, {:replace, fields}, actor, provider)
    else
      false -> {:error, :invalid_request}
      {:error, _} = failure -> failure
    end
  end

  @doc "Replace selected fields through the native typed command and synchronized audit boundary."
  def replace_command(resource, version, fields, conn, provider \\ Core.Erlang) do
    action =
      case resource do
        :peers -> :replace_peers
        :partners -> :replace_partners
        :roles -> :replace_roles
        :routes -> :replace_routes
        :screening -> :replace_screening_policies
        :backends -> :replace_backend_bindings
        :topology -> :replace_topology_hiding_policies
        _ -> :replace_configuration
      end

    replace_command(resource, version, fields, conn, provider, action)
  end

  defp replace_command(resource, version, fields, conn, provider, action) do
    with {:ok, allowed} <- resource_fields(resource),
         true <- is_map(fields) and map_size(fields) > 0 and Map.keys(fields) -- allowed == [] do
      if resource == :routes and Map.get(fields, "default_route", :not_supplied) == nil do
        Auth.configuration_command_from_conn(
          conn,
          {:update, version,
           {:audit, :remove_default_route,
            {:remove_default_route, Map.delete(fields, "default_route")}}},
          provider
        )
      else
        Auth.configuration_command_from_conn(
          conn,
          {:update, version, {:audit, action, {:replace, fields}}},
          provider
        )
      end
    else
      false -> Auth.configuration_command_from_conn(conn, :invalid_request, provider)
      {:error, _} -> Auth.configuration_command_from_conn(conn, :invalid_request, provider)
    end
  end

  @doc "Append a peer without overwriting an existing definition; F10 validates the resulting list."
  def add_peer(version, peer, actor, provider \\ Core.Erlang) do
    with {:ok, peers} <- peer_candidate(version, provider) do
      replace(:peers, version, %{"peers" => peers ++ [peer]}, actor, provider)
    end
  end

  @doc "Add a peer by modifying an exact-version export through the audited native command."
  def add_peer_command(version, peer, conn, provider \\ Core.Erlang) do
    with {:ok, peers} <- peer_candidate_at(version, provider),
         true <- is_map(peer) do
      replace_command(
        :peers,
        version,
        %{"peers" => peers ++ [peer]},
        conn,
        provider,
        :add_peer
      )
    else
      false -> Auth.configuration_command_from_conn(conn, :invalid_request, provider)
      {:error, _} -> Auth.configuration_command_from_conn(conn, :invalid_request, provider)
    end
  end

  @doc "Remove one configured peer from an exact-version export, preserving every unedited field."
  def remove_peer(version, id, actor, provider \\ Core.Erlang) do
    with {:ok, peers} <- peer_candidate(version, provider) do
      if Enum.any?(peers, &(&1["id"] == id)) do
        replace(
          :peers,
          version,
          %{"peers" => Enum.reject(peers, &(&1["id"] == id))},
          actor,
          provider
        )
      else
        {:error, :not_found}
      end
    end
  end

  @doc "Remove one peer with manager-atomic disabled-state and version checks."
  def remove_peer_command(version, id, conn, provider \\ Core.Erlang)

  def remove_peer_command(version, id, conn, provider)
      when is_integer(version) and version > 0 and is_binary(id) do
    Auth.configuration_command_from_conn(
      conn,
      {:update, version, {:audit, :remove_peer, {:remove_peer, id}}},
      provider
    )
  end

  def remove_peer_command(_version, _id, conn, provider),
    do: Auth.configuration_command_from_conn(conn, :invalid_request, provider)

  @doc "Set a configured peer's administrative enabled state through F10's versioned operation."
  def set_peer_enabled(version, id, enabled, actor, provider \\ Core.Erlang)

  def set_peer_enabled(version, id, enabled, actor, provider)
      when is_integer(version) and version > 0 and is_binary(id) and is_boolean(enabled) do
    with {:ok, peers} <- peer_candidate(version, provider) do
      if Enum.any?(peers, &(&1["id"] == id)) do
        Core.update_configuration(version, {:set_peer_enabled, id, enabled}, actor, provider)
      else
        {:error, :not_found}
      end
    end
  end

  def set_peer_enabled(_, _, _, _, _), do: {:error, :invalid_request}

  @doc "Change peer administrative state through the native typed command and synchronized audit boundary."
  def set_peer_enabled_command(version, id, enabled, conn, provider \\ Core.Erlang)

  def set_peer_enabled_command(version, id, enabled, conn, provider)
      when is_integer(version) and version > 0 and is_binary(id) and is_boolean(enabled) do
    Auth.configuration_command_from_conn(
      conn,
      {:update, version, {:set_peer_enabled, id, enabled}},
      provider
    )
  end

  def set_peer_enabled_command(_version, _id, _enabled, conn, provider),
    do: Auth.configuration_command_from_conn(conn, :invalid_request, provider)

  defp peer_candidate(expected, provider) do
    with {:ok, version} <- active_version(provider),
         :ok <- current_version(expected, version),
         {:ok, document} <- document(version, provider),
         :ok <- readable_fields(document, ["peers"]) do
      peers = document["peers"]

      if Enum.all?(peers, &(is_map(&1) and is_binary(&1["id"]))),
        do: {:ok, peers},
        else: {:error, :invalid_response}
    end
  end

  defp peer_candidate_at(version, provider) when is_integer(version) and version > 0 do
    with {:ok, document} <- document(version, provider),
         :ok <- readable_fields(document, ["peers"]) do
      peers = document["peers"]

      if Enum.all?(peers, &(is_map(&1) and is_binary(&1["id"]))),
        do: {:ok, peers},
        else: {:error, :invalid_response}
    end
  end

  defp peer_candidate_at(_, _), do: {:error, :invalid_request}

  @doc "Read public history with exactly one active version and credential-free summary fields."
  def history(provider \\ Core.Erlang) do
    case Core.configuration_history(provider) do
      {:ok, %{versions: versions}} when is_list(versions) ->
        valid =
          Enum.all?(versions, fn
            %{version: version, active: active} = item
            when is_integer(version) and version > 0 and is_boolean(active) ->
              not Map.has_key?(item, :persisted) or is_boolean(item.persisted)

            _ ->
              false
          end)

        unique =
          valid and length(Enum.uniq_by(versions, &Map.get(&1, :version))) == length(versions)

        case {valid and unique, Enum.filter(versions, &match?(%{active: true}, &1))} do
          {true, [%{version: version}]} ->
            {:ok,
             %{
               version: version,
               items: Enum.map(versions, &Map.take(&1, [:version, :active, :persisted]))
             }}

          _ ->
            {:error, :invalid_response}
        end

      {:error, _} = failure ->
        failure

      _ ->
        {:error, :invalid_response}
    end
  end

  defp active_version(provider) do
    with {:ok, %{version: version}} <- history(provider), do: {:ok, version}
  end

  defp current_version(version, version), do: :ok
  defp current_version(_, current), do: {:error, {:version_conflict, current}}

  @doc "Decode one exact public F10 export within the shared JSON byte and depth bounds."
  def document(version, provider \\ Core.Erlang) do
    case Core.configuration_export(version, provider) do
      {:ok, bytes} when is_binary(bytes) ->
        case Input.json(bytes) do
          {:ok, document} -> {:ok, document}
          {:error, :request_too_large} -> {:error, :response_too_large}
          {:error, :json_too_deep} -> {:error, :response_too_deep}
          {:error, _} -> {:error, :invalid_response}
        end

      {:error, _} = failure ->
        failure

      _ ->
        {:error, :invalid_response}
    end
  end

  defp readable_fields(document, fields) do
    valid =
      Enum.all?(fields, fn
        "default_route" ->
          not Map.has_key?(document, "default_route") or is_map(document["default_route"])

        key when key in ["global", "topology_hiding"] ->
          is_map(document[key])

        key ->
          is_list(document[key])
      end)

    if valid, do: :ok, else: {:error, :invalid_response}
  end

  defp resource_fields(resource) do
    case Map.fetch(@fields, resource) do
      {:ok, fields} -> {:ok, fields}
      :error -> {:error, :invalid_request}
    end
  end
end
