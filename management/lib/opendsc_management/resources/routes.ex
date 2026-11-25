defmodule OpenDSC.Management.Resources.Routes do
  @moduledoc """
  Routing-table REST adapter over the single F10 configuration authority.

  ## Configuration

  Uses trusted router options and endpoint bounds; reads no environment.
  """
  alias OpenDSC.Management.{Auth, Core, Input, Router}
  alias OpenDSC.Management.Configuration, as: Config
  alias OpenDSC.Management.Resources.Configuration

  @doc "Read routing fields with the exact source version in a strong ETag."
  def show(conn, options \\ []), do: Configuration.show(conn, "getRoutes", :routes, options)

  @doc "Replace routing fields with native version, validation and compensation semantics."
  def replace(conn, options \\ []),
    do: Configuration.replace(conn, "replaceRoutes", :routes, options)

  @doc "Clear all routes and remove the default route."
  def clear(conn, options \\ []),
    do:
      Configuration.clear(
        conn,
        "clearRoutes",
        :clear_routes,
        {:remove_default_route, %{"routes" => []}},
        options
      )

  @doc "Read one route by its stable identifier and return the source version as an ETag."
  def show_one(conn, id, options \\ []) do
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "getRoute",
      fn _, _, _ ->
        with :ok <- no_query(conn),
             {:ok, id} <- Input.peer_identifier(id),
             {:ok, %{version: version, fields: %{"routes" => routes}}} <-
               Config.read(:routes, provider) do
          case Enum.find(routes, &(&1["id"] == id)) do
            nil -> {:error, :not_found}
            route -> {:ok, %{version: version, route: route}}
          end
        end
      end,
      fn {:ok, %{version: version, route: route}}, _ -> {:versioned, version, route} end,
      options
    )
  end

  @doc "Append one identified route through the native audited configuration command."
  def add(conn, options \\ []),
    do: mutate(conn, "addRoute", :add_route, nil, options, :json)

  @doc "Replace one identified route without changing its position."
  def update(conn, id, options \\ []),
    do: mutate(conn, "updateRoute", :update_route, id, options, :json)

  @doc "Remove one identified route through native validation and audit."
  def remove(conn, id, options \\ []),
    do: mutate(conn, "removeRoute", :remove_route, id, options, :none)

  @doc "Assign stable IDs to legacy routes in one audited configuration version."
  def migrate_ids(conn, options \\ []),
    do: mutate(conn, "migrateRouteIds", :migrate_route_ids, nil, options, :none)

  defp mutate(conn, operation, action, id, options, body) do
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      operation,
      fn _, version, value ->
        request =
          with :ok <- no_query(conn),
               {:ok, command} <- command(action, id, value) do
            {:update, version, {:audit, action, command}}
          else
            _ -> :invalid_request
          end

        Auth.configuration_command_from_conn(conn, request, provider)
      end,
      &Configuration.change/2,
      options |> Keyword.put(:body, body) |> Keyword.put(:native_command, true)
    )
  end

  defp command(:add_route, nil, route), do: {:ok, {:add_route, route}}
  defp command(:migrate_route_ids, nil, nil), do: {:ok, :migrate_route_ids}

  defp command(:update_route, id, route) do
    with {:ok, id} <- Input.peer_identifier(id), do: {:ok, {:update_route, id, route}}
  end

  defp command(:remove_route, id, nil) do
    with {:ok, id} <- Input.peer_identifier(id), do: {:ok, {:remove_route, id}}
  end

  defp no_query(%{query_string: ""}), do: :ok
  defp no_query(_), do: {:error, :invalid_request}
end
