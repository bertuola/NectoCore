defmodule OpenDSC.Management.Resources.CollectionItems do
  @moduledoc """
  Fixed partner and backend item operations over versioned configuration.

  ## Configuration

  Uses trusted router options and endpoint limits; reads no environment.
  """

  alias OpenDSC.Management.{Auth, Core, Input, Pagination, Router}
  alias OpenDSC.Management.Configuration, as: Config
  alias OpenDSC.Management.Resources.Configuration

  @resources %{
    partners: %{
      resource: :screening,
      field: "partners",
      list: "listScreeningPartners",
      get: "getScreeningPartner",
      add: {"addScreeningPartner", :add_partner},
      update: {"updateScreeningPartner", :update_partner},
      remove: {"removeScreeningPartner", :remove_partner}
    },
    backends: %{
      resource: :backends,
      field: "backends",
      get: "getBackendBinding",
      add: {"addBackendBinding", :add_backend},
      update: {"updateBackendBinding", :update_backend},
      remove: {"removeBackendBinding", :remove_backend}
    }
  }

  @doc "Read a bounded partner page with its exact configuration version."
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
               Core.management_screening_items(
                 collection,
                 page.limit,
                 Pagination.native_cursor(page.cursor),
                 provider
               ) do
          Pagination.native_page(result, page.limit)
        end
      end,
      fn {:ok, page}, _ -> page end,
      options
    )
  end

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
               read_item(collection, id, settings, provider) do
          {:ok, %{version: version, item: item}}
        end
      end,
      fn {:ok, %{version: version, item: item}}, _ -> {:versioned, version, item} end,
      options
    )
  end

  defp read_item(:partners, id, _settings, provider) do
    with {:ok, %{version: version, item: item}} <- Core.management_partner(id, provider),
         true <- is_integer(version) and version > 0 and is_map(item) and item["id"] == id do
      {:ok, %{version: version, item: item}}
    else
      false -> {:error, :invalid_response}
      {:error, _} = failure -> failure
      _ -> {:error, :invalid_response}
    end
  end

  defp read_item(_collection, id, settings, provider) do
    with {:ok, %{version: version, fields: fields}} <- Config.read(settings.resource, provider),
         items when is_list(items) <- fields[settings.field] do
      case Enum.find(items, &(&1["id"] == id)) do
        nil -> {:error, :not_found}
        item -> {:ok, %{version: version, item: item}}
      end
    else
      {:error, _} = failure -> failure
      _ -> {:error, :invalid_response}
    end
  end

  @doc "Append one configured item through an audited manager command."
  def add(conn, collection, options \\ [])

  def add(conn, :partners, options) do
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "addScreeningPartner",
      fn _, version, item ->
        with :ok <- no_query(conn),
             {:ok, id} <- Input.peer_identifier(item["id"]) do
          location =
            "/v1/policies/screening/partners/" <>
              URI.encode(id, &(URI.char_unreserved?(&1) and &1 != ?.))

          conn
          |> Auth.configuration_command_from_conn(
            {:update, version, {:audit, :add_partner, {:add_item, :partners, item}}},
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

  def add(conn, collection, options), do: mutate(conn, collection, :add, nil, options, :json)

  @doc "Merge-patch a partner or replace a backend without changing its identity or position."
  def update(conn, collection, id, options \\ [])

  def update(conn, :partners, id, options),
    do: mutate(conn, :partners, :update, id, options, :merge_patch)

  def update(conn, collection, id, options),
    do: mutate(conn, collection, :update, id, options, :json)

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

  defp command(:add, collection, nil, item), do: {:ok, {:add_item, collection, item}}

  defp command(:update, :partners, id, item) do
    with {:ok, id} <- identifier(:partners, id), do: {:ok, {:patch_item, :partners, id, item}}
  end

  defp command(:update, collection, id, item) do
    with {:ok, id} <- identifier(collection, id), do: {:ok, {:update_item, collection, id, item}}
  end

  defp command(:remove, collection, id, nil) do
    with {:ok, id} <- identifier(collection, id), do: {:ok, {:remove_item, collection, id}}
  end

  defp identifier(:partners, id), do: Input.peer_identifier(id)
  defp identifier(:backends, id), do: Input.identifier(id)
  defp no_query(%{query_string: ""}), do: :ok
  defp no_query(_), do: {:error, :invalid_request}
end
