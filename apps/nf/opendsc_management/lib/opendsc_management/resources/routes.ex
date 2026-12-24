defmodule OpenDSC.Management.Resources.Routes do
  @moduledoc """
  Routing-table REST adapter over the single F10 configuration authority.

  ## Configuration

  Uses trusted router options and endpoint bounds; reads no environment.
  """
  alias OpenDSC.Management.{Auth, Core, Input, Pagination, Router}
  alias OpenDSC.Management.Resources.Configuration

  @doc "Read a bounded, version-consistent page of routes and the default route."
  def show(conn, options \\ []) do
    settings = Map.get(conn.private, :management_settings, [])
    page = Pagination.parameters(conn.query_string, settings)
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "getRoutes",
      fn _, _, _ ->
        with {:ok, page} <- page,
             cursor <- Pagination.native_cursor(page.cursor),
             {:ok, result} <- Core.management_routes(page.limit, cursor, provider) do
          route_page(result, page.limit)
        end
      end,
      fn {:ok, page}, _ -> page end,
      options
    )
  end

  @doc "Read one route by its stable identifier and return the source version as an ETag."
  def show_one(conn, id, options \\ []) do
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "getRoute",
      fn _, _, _ ->
        with :ok <- no_query(conn),
             {:ok, id} <- Input.peer_identifier(id),
             {:ok, %{version: version, route: route}} <-
               Core.management_route(id, provider),
             true <- is_integer(version) and version > 0 and is_map(route) and route["id"] == id do
          {:ok, %{version: version, route: route}}
        else
          false -> {:error, :invalid_response}
          {:error, _} = error -> error
          _ -> {:error, :invalid_response}
        end
      end,
      fn {:ok, %{version: version, route: route}}, _ -> {:versioned, version, route} end,
      options
    )
  end

  @doc "Append one identified route through the native audited configuration command."
  def add(conn, options \\ []) do
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "addRoute",
      fn _, version, route ->
        with :ok <- no_query(conn),
             {:ok, id} <- Input.peer_identifier(route["id"]) do
          location = "/v1/routes/" <> URI.encode(id, &(URI.char_unreserved?(&1) and &1 != ?.))

          conn
          |> Auth.configuration_command_from_conn(
            {:update, version, {:audit, :add_route, {:add_route, route}}},
            provider
          )
          |> Configuration.created_result(location)
        else
          _ -> Auth.configuration_command_from_conn(conn, :invalid_request, provider)
        end
      end,
      &Configuration.created/2,
      options
      |> Keyword.put(:body, :json)
      |> Keyword.put(:native_command, true)
      |> Keyword.put(:status, 201)
    )
  end

  @doc "Replace one identified route without changing its position."
  def update(conn, id, options \\ []),
    do: mutate(conn, "updateRoute", :update_route, id, options, :json)

  @doc "Remove one identified route through native validation and audit."
  def remove(conn, id, options \\ []),
    do: mutate(conn, "removeRoute", :remove_route, id, options, :none)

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

  defp command(:update_route, id, route) do
    with {:ok, id} <- Input.peer_identifier(id), do: {:ok, {:update_route, id, route}}
  end

  defp command(:remove_route, id, nil) do
    with {:ok, id} <- Input.peer_identifier(id), do: {:ok, {:remove_route, id}}
  end

  defp no_query(%{query_string: ""}), do: :ok
  defp no_query(_), do: {:error, :invalid_request}

  defp route_page(%{version: version, items: items, next_offset: next, fields: fields}, limit)
       when is_integer(version) and version > 0 and is_list(items) and length(items) <= limit and
              is_map(fields) do
    if Enum.all?(items, &is_map/1) and
         (is_nil(next) or next == :undefined or (is_integer(next) and next > 0)) and
         Map.keys(fields) -- ["default_route"] == [] and
         (not Map.has_key?(fields, "default_route") or is_map(fields["default_route"])) do
      cursor = if is_integer(next), do: Pagination.cursor(version, next), else: nil
      {:ok, Map.merge(fields, %{version: version, items: items, next_cursor: cursor})}
    else
      {:error, :invalid_response}
    end
  end

  defp route_page(_, _), do: {:error, :invalid_response}
end
