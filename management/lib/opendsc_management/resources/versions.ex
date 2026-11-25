defmodule OpenDSC.Management.Resources.Versions do
  @moduledoc """
  Credential-free retained version views and manager-authorized rollback.

  Rollback passes the current authenticated actor and precondition to F10 in
  one call. Only F10 decides whether effective credential changes are permitted
  and whether a change is applied, compensated, persisted or cold.

  ## Configuration

  Uses trusted router options and endpoint page/deadline limits. Reads no
  environment or private configuration storage. Version continuations bind to
  the active native version and are not authority grants.
  """
  alias OpenDSC.Management.{Auth, Core, Input, Pagination, Router}
  alias OpenDSC.Management.Configuration, as: Config
  alias OpenDSC.Management.Resources.Configuration

  @fields ~w(schema_version peers routes default_route partners roles backends sctp_parameter_sets)

  @doc "List bounded native version summaries without hashes or recovery internals."
  def list(conn, options \\ []) do
    page =
      Pagination.parameters(conn.query_string, Map.get(conn.private, :management_settings, []))

    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "listConfigurationVersions",
      fn _, _, _ ->
        with {:ok, page} <- page,
             {:ok, %{version: version, items: items}} <- Config.history(provider),
             {:ok, page} <- Pagination.page(items, version, page) do
          {:ok, page |> Map.delete(:version) |> Map.put(:active_version, version)}
        end
      end,
      fn {:ok, page}, _ -> page end,
      options
    )
  end

  @doc "View precisely the requested retained export, excluding all credential authority."
  def show(conn, id, options \\ []) do
    query = conn.query_string
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "getConfigurationVersion",
      fn _, _, _ ->
        with true <- query == "",
             {:ok, version} <- Input.configuration_version(id),
             {:ok, document} <- Config.document(version, provider),
             {:ok, configuration} <- configuration(document),
             {:ok, configuration} <- Config.public_fields(configuration) do
          {:ok, %{version: version, configuration: configuration}}
        else
          false -> {:error, :invalid_request}
          {:error, _} = failure -> failure
        end
      end,
      fn {:ok, view}, _ -> view end,
      options
    )
  end

  @doc "Submit a selected retained version as a new F10 change with atomic actor authorization."
  def rollback(conn, options \\ []) do
    query = conn.query_string
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "rollbackConfiguration",
      fn _actor, expected, fields ->
        with true <- query == "",
             %{"version" => target} when map_size(fields) == 1 <- fields,
             true <-
               is_integer(target) and target > 0 and byte_size(Integer.to_string(target)) <= 126 do
          Auth.configuration_command_from_conn(
            conn,
            {:rollback, expected, target},
            provider
          )
        else
          _ -> Auth.configuration_command_from_conn(conn, :invalid_request, provider)
        end
      end,
      &Configuration.change/2,
      options
      |> Keyword.put(:body, :json)
      |> Keyword.put(:native_command, true)
    )
  end

  defp configuration(%{"schema_version" => schema, "peers" => peers} = document)
       when is_integer(schema) and schema > 0 and is_list(peers),
       do: {:ok, Map.take(document, @fields)}

  defp configuration(_), do: {:error, :invalid_response}
end
