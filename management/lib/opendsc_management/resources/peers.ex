defmodule OpenDSC.Management.Resources.Peers do
  @moduledoc """
  Fixed peer REST operations over public core APIs and the common security boundary.

  Live/admin state comes from `opendsc:peers/0`; configured JSON comes from a
  credential-free F10 export at the same version. Missing rows, malformed
  providers and version changes fail explicitly. No registry internals,
  normalized sockets or arbitrary provider fields are projected; from the
  capabilities exchange only the negotiated Application-Id lists of a connected
  peer are shown.

  Continuations encode only a configuration version and offset, not live state
  or credentials. Every page reauthenticates and observes current connectivity.
  Stale versions require restarting pagination. Cursors are not access grants.
  Writes retain the native F10 result and require synchronized auditing.

  ## Configuration

  Uses the endpoint's validated page/identifier limits and the shared request,
  response and core-call bounds. Trusted options accept the common router
  options; provider injection is for in-process tests, never request fields.
  """

  alias OpenDSC.Management.{Auth, Configuration, Core, Input, Pagination, Router}
  alias OpenDSC.Management.Resources.Configuration, as: HTTPConfiguration

  @external_resource Path.expand("../../../openapi.json", __DIR__)
  @peer_schema @external_resource
               |> File.read!()
               |> JSON.decode!()
               |> get_in(["components", "schemas", "Peer"])
  @peer_fields Map.keys(@peer_schema["properties"])
  @required_fields @peer_schema["required"]
  @update_fields ~w(
    diameter_host diameter_realm direction transport address addresses local_address local_addresses
    port local_port bind_device sctp_parameters local_identity s6a_node_type cx_transit
    transit_agent advertised_applications validation_mode diameter_timer_set
  )

  @doc "List bounded canonical peer definitions with version-consistent public live/admin observations."
  def list(conn, options \\ []) do
    settings = Map.get(conn.private, :management_settings, [])
    page = Pagination.parameters(conn.query_string, settings)
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "listPeers",
      fn _, _, _ ->
        with {:ok, page} <- page do
          collect(page, provider)
        end
      end,
      fn {:ok, page}, _ -> page end,
      options
    )
  end

  @doc "Add a peer through manager-owned candidate construction and native validation."
  def add(conn, options \\ []) do
    query = conn.query_string
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "addPeer",
      fn _actor, version, peer ->
        case no_query(query) do
          :ok -> Configuration.add_peer_command(version, peer, conn, provider)
          _ -> Auth.configuration_command_from_conn(conn, :invalid_request, provider)
        end
      end,
      &HTTPConfiguration.change/2,
      options
      |> Keyword.put(:body, :json)
      |> Keyword.put(:native_command, true)
    )
  end

  @doc "Remove a transport-bounded peer identifier using an exact-version F10 candidate."
  def remove(conn, id, options \\ []) do
    target = target(conn, id)
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "removePeer",
      fn _actor, version, _ ->
        case target do
          {:ok, id} -> Configuration.remove_peer_command(version, id, conn, provider)
          _ -> Auth.configuration_command_from_conn(conn, :invalid_request, provider)
        end
      end,
      &HTTPConfiguration.change/2,
      Keyword.put(options, :native_command, true)
    )
  end

  @doc "Update selected writable peer fields using F10 validation and transport replacement."
  def update(conn, id, options \\ []) do
    query = conn.query_string
    target = target(conn, id)
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "updatePeer",
      fn _actor, version, fields ->
        with :ok <- no_query(query),
             {:ok, id} <- target,
             true <-
               is_map(fields) and map_size(fields) > 0 and
                 Enum.all?(Map.keys(fields), &(&1 in @update_fields)) do
          Configuration.update_peer_command(version, id, fields, conn, provider)
        else
          _ -> Auth.configuration_command_from_conn(conn, :invalid_request, provider)
        end
      end,
      &HTTPConfiguration.change/2,
      options
      |> Keyword.put(:body, :json)
      |> Keyword.put(:native_command, true)
    )
  end

  @doc "Set only the Boolean administrative flag through F10's authorized versioned operation."
  def administrative_state(conn, id, options \\ []) do
    target = target(conn, id)
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "setPeerAdministrativeState",
      fn _actor, version, body ->
        with {:ok, id} <- target,
             %{"enabled" => enabled} when map_size(body) == 1 and is_boolean(enabled) <- body do
          Configuration.set_peer_enabled_command(version, id, enabled, conn, provider)
        else
          _ -> Auth.configuration_command_from_conn(conn, :invalid_request, provider)
        end
      end,
      &HTTPConfiguration.change/2,
      options
      |> Keyword.put(:body, :json)
      |> Keyword.put(:native_command, true)
    )
  end

  defp collect(page, provider) do
    with {:ok, %{version: version, items: live}}
         when is_integer(version) and version > 0 and is_list(live) <-
           Core.peers(provider),
         {:ok, %{version: configured_version, fields: %{"peers" => peers}}} <-
           Configuration.read(:peers, provider),
         :ok <- same_version(version, configured_version),
         {:ok, views} <- views(peers, live) do
      Pagination.page(views, version, page)
    else
      false -> {:error, :invalid_request}
      {:error, _} = failure -> failure
      _ -> {:error, :invalid_response}
    end
  end

  defp views(peers, live) do
    with {:ok, index} <- live_index(live),
         true <- map_size(index) == length(peers) do
      Enum.reduce_while(peers, {:ok, [], index}, fn peer, {:ok, acc, remaining} ->
        with true <- is_map(peer) and Enum.all?(@required_fields, &Map.has_key?(peer, &1)),
             {state, rest} when is_map(state) <- Map.pop(remaining, peer["id"]) do
          {:cont, {:ok, [Map.put(state, :configured, Map.take(peer, @peer_fields)) | acc], rest}}
        else
          _ -> {:halt, {:error, :invalid_response}}
        end
      end)
      |> case do
        {:ok, items, _} -> {:ok, Enum.reverse(items)}
        failure -> failure
      end
    else
      _ -> {:error, :invalid_response}
    end
  end

  defp live_index(live) do
    Enum.reduce_while(live, {:ok, %{}}, fn
      %{configured: %{id: id}, administrative_state: admin, state: state} = item, {:ok, index}
      when is_binary(id) and admin in [:enabled, :disabled] and
             state in [:connected, :disconnected, :connecting, :closing] ->
        with false <- Map.has_key?(index, id),
             {:ok, view} <- negotiated(item, %{administrative_state: admin, state: state}) do
          {:cont, {:ok, Map.put(index, id, view)}}
        else
          _ -> {:halt, {:error, :invalid_response}}
        end

      _, _ ->
        {:halt, {:error, :invalid_response}}
    end)
  end

  # Only the three fixed Application-Id lists from the CER/CEA exchange of a
  # connected peer are projected; any other capability field is never exposed.
  defp negotiated(%{negotiated_applications: applications}, %{state: :connected} = view) do
    with %{local: local, remote: remote, common: common} when map_size(applications) == 3 <-
           applications,
         {:ok, local} <- application_ids(local),
         {:ok, remote} <- application_ids(remote),
         {:ok, common} <- application_ids(common) do
      {:ok,
       Map.put(view, :negotiated_applications, %{local: local, remote: remote, common: common})}
    else
      _ -> {:error, :invalid_response}
    end
  end

  defp negotiated(%{negotiated_applications: _}, _), do: {:error, :invalid_response}
  defp negotiated(_, view), do: {:ok, view}

  defp application_ids(ids) when is_list(ids) do
    Enum.reduce_while(ids, {:ok, []}, fn id, {:ok, acc} ->
      case application_id(id) do
        {:ok, id} -> {:cont, {:ok, [id | acc]}}
        :error -> {:halt, {:error, :invalid_response}}
      end
    end)
    |> case do
      {:ok, ids} -> {:ok, Enum.reverse(ids)}
      failure -> failure
    end
  end

  defp application_ids(_), do: {:error, :invalid_response}

  defp application_id(<<"relay">>), do: {:ok, 0xFFFFFFFF}
  defp application_id(<<"cx">>), do: {:ok, 16_777_216}
  defp application_id(<<"sh">>), do: {:ok, 16_777_217}
  defp application_id(<<"s6a">>), do: {:ok, 16_777_251}
  defp application_id(<<"s13">>), do: {:ok, 16_777_252}
  defp application_id(<<"slg">>), do: {:ok, 16_777_255}

  defp application_id(id)
       when is_integer(id) and id >= 0 and id <= 0xFFFFFFFF,
       do: {:ok, id}

  defp application_id(_), do: :error

  defp same_version(version, version), do: :ok
  defp same_version(_, _), do: {:error, :configuration_changed}

  defp target(conn, id) do
    with :ok <- no_query(conn.query_string),
         {:ok, peer_id} <- Input.peer_identifier(id) do
      {:ok, peer_id}
    else
      _ -> {:error, :invalid_request}
    end
  end

  defp no_query(""), do: :ok
  defp no_query(_), do: {:error, :invalid_request}
end
