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
  Item creation defaults to disabled and rejects enabled state. Configuration edits and
  deletion require stored disabled state; administrative state changes use
  the dedicated status operation. F10 checks these atomically with the version.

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

  @doc "List peer configuration and live status at a consistent configuration version."
  def status(conn, options \\ []) do
    settings = Map.get(conn.private, :management_settings, [])
    page = Pagination.parameters(conn.query_string, settings)
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "listPeerStatuses",
      fn _, _, _ ->
        with {:ok, page} <- page,
             {:ok, version, views} <- collect_views(provider) do
          Pagination.page(views, version, page)
        end
      end,
      fn {:ok, page}, _ -> page end,
      options
    )
  end

  @doc "List a bounded page of peer configurations at one source version."
  def configuration(conn, options \\ []) do
    settings = Map.get(conn.private, :management_settings, [])
    page = Pagination.parameters(conn.query_string, settings)
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "getPeerConfigurations",
      fn _, _, _ ->
        with {:ok, page} <- page,
             {:ok, %{version: version, fields: fields}} <- Configuration.read(:peers, provider),
             {:ok, %{"peers" => peers}} <- Configuration.public_fields(fields) do
          Pagination.page(peers, version, page)
        end
      end,
      fn {:ok, page}, _ -> page end,
      options
    )
  end

  @doc "Read one peer from the same version-consistent public view as the collection."
  def status_one(conn, id, options \\ []) do
    target = target(conn, id)
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "getPeerStatus",
      fn _, _, _ ->
        with {:ok, id} <- target,
             {:ok, version, views} <- collect_views(provider) do
          case Enum.find(views, &(&1.configured["id"] == id)) do
            nil -> {:error, :not_found}
            view -> {:ok, %{version: version, view: Map.delete(view, :configured)}}
          end
        end
      end,
      fn {:ok, %{view: view}}, _ -> view end,
      options
    )
  end

  @doc "Read one peer configuration as a complete, reusable replacement body."
  def configuration_one(conn, id, options \\ []) do
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "getPeerConfiguration",
      fn _, _, _ ->
        with {:ok, id} <- target(conn, id),
             {:ok, %{version: version, fields: %{"peers" => peers}}} <-
               Configuration.read(:peers, provider) do
          case Enum.find(peers, &(&1["id"] == id)) do
            nil ->
              {:error, :not_found}

            item ->
              with {:ok, item} <- Configuration.public_peer(item),
                   do: {:ok, %{version: version, item: item}}
          end
        end
      end,
      fn {:ok, %{version: version, item: item}}, _ -> {:versioned, version, item} end,
      options
    )
  end

  @doc "Create one peer with its client-supplied identity and return its location."
  def create(conn, options \\ []) do
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "createPeerConfiguration",
      fn _, version, peer ->
        with :ok <- no_query(conn.query_string),
             {:ok, id} <- Input.peer_identifier(peer["id"]),
             {:ok, peer} <-
               peer
               |> Map.put_new("administrative_state", "disabled")
               |> Configuration.native_peer() do
          conn
          |> Auth.configuration_command_from_conn(
            {:update, version, {:audit, :create_peer_configuration, {:create_peer, id, peer}}},
            provider
          )
          |> created_result(id)
        else
          _ -> Auth.configuration_command_from_conn(conn, :invalid_request, provider)
        end
      end,
      fn {:ok, %{peer_id: id} = change}, audit_id ->
        location = "/v1/peers/" <> URI.encode(id, &(URI.char_unreserved?(&1) and &1 != ?.))

        {:created, location,
         HTTPConfiguration.change({:ok, Map.delete(change, :peer_id)}, audit_id)}
      end,
      options
      |> Keyword.put(:body, :json)
      |> Keyword.put(:native_command, true)
      |> Keyword.put(:status, 201)
    )
  end

  defp created_result({:audited, {:ok, result}, audit_id}, id),
    do: {:audited, {:ok, Map.put(result, :peer_id, id)}, audit_id}

  defp created_result({:ok, result}, id), do: {:ok, Map.put(result, :peer_id, id)}
  defp created_result(result, _id), do: result

  @doc "Change only a peer's administrative state through the audited native authority."
  def set_status(conn, id, options \\ []) do
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "setPeerAdministrativeState",
      fn _, version, fields ->
        request =
          with {:ok, id} <- target(conn, id),
               %{"administrative_state" => state} when state in ["enabled", "disabled"] <- fields,
               true <- map_size(fields) == 1 do
            {:update, version, {:set_peer_enabled, id, state == "enabled"}}
          else
            _ -> :invalid_request
          end

        Auth.configuration_command_from_conn(conn, request, provider)
      end,
      &HTTPConfiguration.change/2,
      options |> Keyword.put(:body, :merge_patch) |> Keyword.put(:native_command, true)
    )
  end

  @doc "Merge-patch one existing peer configuration with an immutable identity."
  def patch_one(conn, id, options \\ []),
    do: mutate_one(conn, id, :patch, options)

  defp mutate_one(conn, id, mode, options) do
    :patch = mode

    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "patchPeerConfiguration",
      fn _, version, peer ->
        request =
          with {:ok, id} <- target(conn, id),
               false <- Map.has_key?(peer, "administrative_state"),
               {:ok, peer} <- Configuration.native_peer(peer) do
            {:update, version, {:audit, :patch_peer_configuration, {:patch_peer, id, peer}}}
          else
            _ -> :invalid_request
          end

        Auth.configuration_command_from_conn(conn, request, provider)
      end,
      &HTTPConfiguration.change/2,
      options |> Keyword.put(:body, :merge_patch) |> Keyword.put(:native_command, true)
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

  defp collect_views(provider) do
    with {:ok, %{version: version, items: live}}
         when is_integer(version) and version > 0 and is_list(live) <-
           Core.peers(provider),
         {:ok, %{version: configured_version, fields: %{"peers" => peers}}} <-
           Configuration.read(:peers, provider),
         :ok <- same_version(version, configured_version),
         {:ok, views} <- views(peers, live) do
      {:ok, version, views}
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
        with {:ok, peer} <- Configuration.public_peer(peer),
             true <- Enum.all?(@required_fields, &Map.has_key?(peer, &1)),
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

  @application_names %{
    0xFFFFFFFF => "relay",
    16_777_216 => "cx",
    16_777_217 => "sh",
    16_777_251 => "s6a",
    16_777_252 => "s13",
    16_777_255 => "slg",
    16_777_291 => "slh",
    16_777_312 => "s6c",
    16_777_313 => "sgd"
  }
  @known_application_names Map.values(@application_names)

  defp application_id(name) when name in @known_application_names,
    do: {:ok, name}

  defp application_id(id)
       when is_integer(id) and id >= 0 and id <= 0xFFFFFFFF,
       do: {:ok, Map.get(@application_names, id, id)}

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
