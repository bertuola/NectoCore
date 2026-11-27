defmodule OpenDSC.Management.Resources.CollectionItems do
  @moduledoc """
  Fixed partner and backend item operations over versioned configuration.

  ## Configuration

  Uses trusted router options and endpoint limits; reads no environment.
  """

  alias OpenDSC.Management.{Auth, Core, Input, Pagination, Router}
  alias OpenDSC.Management.Resources.Configuration

  @resources %{
    partners: %{
      list: "listScreeningPartners",
      get: "getScreeningPartner",
      add: {"addScreeningPartner", :add_partner},
      update: {"updateScreeningPartner", :update_partner},
      remove: {"removeScreeningPartner", :remove_partner}
    },
    backends: %{
      list: "getBackendBindings",
      get: "getBackendBinding",
      add: {"addBackendBinding", :add_backend},
      update: {"updateBackendBinding", :update_backend},
      patch: {"patchBackendBinding", :patch_backend},
      remove: {"removeBackendBinding", :remove_backend}
    }
  }

  @doc "Read a bounded partner or backend page with its exact configuration version."
  def list(conn, collection, options \\ []) do
    settings = Map.fetch!(@resources, collection)

    page =
      Pagination.parameters(conn.query_string, Map.get(conn.private, :management_settings, []))

    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      settings.list,
      fn _, _, _ ->
        with {:ok, page} <- page,
             {:ok, result} <-
               read_page(collection, page, provider) do
          Pagination.native_page(result, page.limit)
        end
      end,
      fn {:ok, page}, _ -> page end,
      options
    )
  end

  defp read_page(:partners, page, provider),
    do:
      Core.management_screening_items(
        :partners,
        page.limit,
        Pagination.native_cursor(page.cursor),
        provider
      )

  defp read_page(:backends, page, provider),
    do: Core.management_backends(page.limit, Pagination.native_cursor(page.cursor), provider)

  @doc "Read one identified configured item without exposing private state."
  def show(conn, collection, id, options \\ []) do
    settings = Map.fetch!(@resources, collection)
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      settings.get,
      fn _, _, _ ->
        with :ok <- no_query(conn),
             {:ok, id} <- identifier(collection, id),
             {:ok, %{version: version, item: item}} <-
               read_item(collection, id, provider) do
          {:ok, %{version: version, item: item}}
        end
      end,
      fn {:ok, %{version: version, item: item}}, _ -> {:versioned, version, item} end,
      options
    )
  end

  defp read_item(collection, id, provider) do
    result =
      case collection do
        :partners -> Core.management_partner(id, provider)
        :backends -> Core.management_backend(id, provider)
      end

    with {:ok, %{version: version, item: item}} <- result,
         true <- is_integer(version) and version > 0 and is_map(item) and item["id"] == id do
      {:ok, %{version: version, item: item}}
    else
      false -> {:error, :invalid_response}
      {:error, _} = failure -> failure
      _ -> {:error, :invalid_response}
    end
  end

  @doc "Append one configured item through an audited manager command."
  def add(conn, collection, options \\ []) do
    provider = Keyword.get(options, :provider, Core.Erlang)
    {operation, action} = Map.fetch!(@resources, collection).add

    Router.request(
      conn,
      operation,
      fn _, version, item ->
        with :ok <- no_query(conn),
             {:ok, id} <- identifier(collection, item["id"]) do
          path =
            case collection do
              :partners -> "/v1/policies/screening/partners/"
              :backends -> "/v1/backend-bindings/"
            end

          location =
            path <>
              URI.encode(id, &(URI.char_unreserved?(&1) and &1 != ?.))

          conn
          |> Auth.configuration_command_from_conn(
            {:update, version, {:audit, action, {:add_item, collection, item}}},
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

  @doc "Merge-patch a partner or replace a backend without changing its identity or position."
  def update(conn, collection, id, options \\ [])

  def update(conn, :partners, id, options),
    do: mutate(conn, :partners, :update, id, options, :merge_patch)

  def update(conn, collection, id, options),
    do: mutate(conn, collection, :update, id, options, :json)

  @doc "Merge-patch backend runtime settings through native atomic validation."
  def patch(conn, :backends, id, options \\ []),
    do: mutate(conn, :backends, :patch, id, options, :merge_patch)

  @doc "Remove one configured item through native validation and auditing."
  def remove(conn, collection, id, options \\ []),
    do: mutate(conn, collection, :remove, id, options, :none)

  defp mutate(conn, collection, operation, id, options, body) do
    {name, action} = @resources |> Map.fetch!(collection) |> Map.fetch!(operation)
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      name,
      fn _, version, value ->
        request =
          with :ok <- no_query(conn),
               {:ok, command} <- command(operation, collection, id, value) do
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

  defp command(:update, :partners, id, item) do
    with {:ok, id} <- identifier(:partners, id), do: {:ok, {:patch_item, :partners, id, item}}
  end

  defp command(:update, collection, id, item) do
    with {:ok, id} <- identifier(collection, id), do: {:ok, {:update_item, collection, id, item}}
  end

  defp command(:patch, :backends, id, item) do
    with {:ok, id} <- identifier(:backends, id), do: {:ok, {:patch_item, :backends, id, item}}
  end

  defp command(:remove, collection, id, nil) do
    with {:ok, id} <- identifier(collection, id), do: {:ok, {:remove_item, collection, id}}
  end

  defp identifier(:partners, id), do: Input.peer_identifier(id)
  defp identifier(:backends, id), do: Input.identifier(id)
  defp no_query(%{query_string: ""}), do: :ok
  defp no_query(_), do: {:error, :invalid_request}
end
