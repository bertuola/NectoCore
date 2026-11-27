defmodule OpenDSC.Management.Resources.Policies do
  @moduledoc """
  F14 topology-hiding policy configuration.

  Policy writes use the shared audited F10 configuration manager; this adapter
  implements no topology-hiding algorithms.

  ## Configuration

  Uses trusted router options and endpoint bounds; reads no environment.
  """
  alias OpenDSC.Management.{Auth, Core, Input, Pagination, Router}
  alias OpenDSC.Management.Resources.Configuration

  @doc "Read global topology settings without exporting unrelated configuration."
  def show_topology(conn, options \\ []),
    do: read(conn, "getTopologyHidingPolicies", :settings, options)

  @doc "Merge-patch global retention and resolution-alarm settings."
  def patch_topology(conn, options \\ []),
    do:
      mutate(
        conn,
        "patchTopologyHidingSettings",
        :patch_topology_hiding_settings,
        :patch_topology_settings,
        nil,
        options,
        :merge_patch
      )

  @doc "Read a bounded, version-bound page of topology peer policies."
  def list_peers(conn, options \\ []) do
    provider = Keyword.get(options, :provider, Core.Erlang)

    page =
      Pagination.parameters(conn.query_string, Map.get(conn.private, :management_settings, []))

    Router.request(
      conn,
      "listTopologyHidingPeers",
      fn _, _, _ ->
        with {:ok, page} <- page,
             {:ok, result} <-
               Core.management_topology(
                 {:peers, page.limit, Pagination.native_cursor(page.cursor)},
                 provider
               ) do
          Pagination.native_page(result, page.limit)
        end
      end,
      fn {:ok, page}, _ -> page end,
      options
    )
  end

  @doc "Read one configured peer policy with its global configuration version."
  def show_peer(conn, id, options \\ []),
    do: read(conn, "getTopologyHidingPeer", {:peer, id}, options)

  @doc "Create a topology policy for an existing configured peer."
  def add_peer(conn, options \\ []),
    do:
      mutate(
        conn,
        "addTopologyHidingPeer",
        :add_topology_hiding_peer,
        :add_topology_peer,
        nil,
        options,
        :json
      )

  @doc "Merge-patch one topology policy without changing its peer identity."
  def patch_peer(conn, id, options \\ []),
    do:
      mutate(
        conn,
        "patchTopologyHidingPeer",
        :patch_topology_hiding_peer,
        :patch_topology_peer,
        id,
        options,
        :merge_patch
      )

  @doc "Delete only the peer policy, not retained mappings, keys or audit history."
  def remove_peer(conn, id, options \\ []),
    do:
      mutate(
        conn,
        "removeTopologyHidingPeer",
        :remove_topology_hiding_peer,
        :remove_topology_peer,
        id,
        options,
        :none
      )

  defp read(conn, operation, query, options) do
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      operation,
      fn _, _, _ ->
        with :ok <- no_query(conn),
             :ok <- identity(query) do
          Core.management_topology(query, provider)
        end
      end,
      fn {:ok, %{version: version, item: item}}, _ -> {:versioned, version, item} end,
      options
    )
  end

  defp mutate(conn, name, action, command, id, options, body) do
    provider = Keyword.get(options, :provider, Core.Erlang)
    creating = command == :add_topology_peer

    Router.request(
      conn,
      name,
      fn _, version, value ->
        request =
          with :ok <- no_query(conn),
               :ok <- identity(if(is_nil(id), do: :settings, else: {:peer, id})),
               {:ok, mutation} <- command(command, id, value) do
            {:update, version, {:audit, action, mutation}}
          else
            _ -> :invalid_request
          end

        Auth.configuration_command_from_conn(conn, request, provider)
      end,
      if(creating, do: &created/2, else: &Configuration.change/2),
      options
      |> Keyword.put(:body, body)
      |> Keyword.put(:native_command, true)
      |> Keyword.put(:status, if(creating, do: 201, else: 200))
    )
  end

  defp command(action, nil, value)
       when action in [:patch_topology_settings, :add_topology_peer] and is_map(value),
       do: {:ok, {action, value}}

  defp command(:patch_topology_peer, id, value) when is_map(value),
    do: {:ok, {:patch_topology_peer, id, value}}

  defp command(:remove_topology_peer, id, nil), do: {:ok, {:remove_topology_peer, id}}
  defp command(_, _, _), do: {:error, :invalid_request}

  defp created({:ok, %{topology_peer_id: id} = result}, audit_id) when is_binary(id) do
    location =
      "/v1/policies/topology-hiding/peers/" <>
        URI.encode(id, &(URI.char_unreserved?(&1) and &1 != ?.))

    {:created, location, Configuration.change({:ok, result}, audit_id)}
  end

  defp identity(:settings), do: :ok

  defp identity({:peer, id}) do
    with {:ok, _} <- Input.peer_identifier(id), do: :ok
  end

  defp no_query(%{query_string: ""}), do: :ok
  defp no_query(_), do: {:error, :invalid_request}
end
