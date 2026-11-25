defmodule OpenDSC.Management.Resources.CollectionItems do
  @moduledoc """
  Fixed partner and backend item operations over versioned configuration.

  ## Configuration

  Uses trusted router options and endpoint limits; reads no environment.
  """

  alias OpenDSC.Management.{Auth, Core, Input, Router}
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

  @doc "Read the partner collection with its exact configuration version."
  def list(conn, collection, options \\ []) do
    settings = Map.fetch!(@resources, collection)
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      settings.list,
      fn _, _, _ ->
        with :ok <- no_query(conn),
             {:ok, %{version: version, fields: fields}} <-
               Config.read(settings.resource, provider),
             items when is_list(items) <- fields[settings.field] do
          {:ok, %{version: version, fields: %{settings.field => items}}}
        else
          nil -> {:error, :invalid_response}
          {:error, _} = failure -> failure
          _ -> {:error, :invalid_response}
        end
      end,
      fn {:ok, %{version: version, fields: fields}}, _ -> {:versioned, version, fields} end,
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
             {:ok, %{version: version, fields: fields}} <-
               Config.read(settings.resource, provider),
             items when is_list(items) <- fields[settings.field] do
          case Enum.find(items, &(&1["id"] == id)) do
            nil -> {:error, :not_found}
            item -> {:ok, %{version: version, item: item}}
          end
        else
          {:error, _} = failure -> failure
          _ -> {:error, :invalid_response}
        end
      end,
      fn {:ok, %{version: version, item: item}}, _ -> {:versioned, version, item} end,
      options
    )
  end

  @doc "Append one configured item through an audited manager command."
  def add(conn, collection, options \\ []),
    do: mutate(conn, collection, :add, nil, options, :json)

  @doc "Replace one configured item without changing its ID or collection position."
  def update(conn, collection, id, options \\ []),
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
