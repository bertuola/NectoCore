defmodule OpenDSC.Management.Resources.ScreeningRoles do
  @moduledoc """
  Versioned screening roles identified by realm and Application-Id.

  ## Configuration

  Uses trusted router options and endpoint limits; reads no environment.
  """

  alias OpenDSC.Management.{Auth, Core, Input, Pagination, Router}
  alias OpenDSC.Management.Resources.Configuration

  @doc "Read a bounded version-bound screening role page."
  def list(conn, options \\ []) do
    provider = Keyword.get(options, :provider, Core.Erlang)

    page =
      Pagination.parameters(conn.query_string, Map.get(conn.private, :management_settings, []))

    Router.request(
      conn,
      "listScreeningRoles",
      fn _, _, _ ->
        with {:ok, page} <- page,
             {:ok, result} <-
               Core.management_screening_items(
                 :roles,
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

  @doc "Read one role using a case-insensitive realm and registered name or numeric Application-Id."
  def show(conn, realm, application, options \\ []) do
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "getScreeningRole",
      fn _, _, _ ->
        with :ok <- no_query(conn),
             {:ok, realm} <- Input.peer_identifier(realm),
             {:ok, application} <- Input.peer_identifier(application) do
          Core.management_role(realm, application, provider)
        end
      end,
      fn {:ok, %{version: version, role: role}}, _ -> {:versioned, version, role} end,
      options
    )
  end

  @doc "Append a screening role through native validation and audit."
  def add(conn, options \\ []),
    do: mutate(conn, "addScreeningRole", :add_role, nil, nil, options, :json)

  @doc "Merge-patch the role of an existing realm/Application-Id pair."
  def update(conn, realm, application, options \\ []),
    do:
      mutate(conn, "updateScreeningRole", :update_role, realm, application, options, :merge_patch)

  @doc "Remove a role by realm and Application-Id."
  def remove(conn, realm, application, options \\ []),
    do: mutate(conn, "removeScreeningRole", :remove_role, realm, application, options, :none)

  defp mutate(conn, name, action, realm, application, options, body) do
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      name,
      fn _, version, value ->
        request =
          with :ok <- no_query(conn),
               {:ok, command} <- command(action, realm, application, value) do
            {:update, version, {:audit, action, command}}
          else
            _ -> :invalid_request
          end

        Auth.configuration_command_from_conn(conn, request, provider)
      end,
      if(action == :add_role, do: &created/2, else: &Configuration.change/2),
      options
      |> Keyword.put(:body, body)
      |> Keyword.put(:native_command, true)
      |> Keyword.put(:status, if(action == :add_role, do: 201, else: 200))
    )
  end

  defp command(:add_role, nil, nil, role), do: {:ok, {:add_role, role}}

  defp command(:update_role, realm, application, fields) when is_map(fields) do
    with {:ok, realm} <- Input.peer_identifier(realm),
         {:ok, application} <- Input.peer_identifier(application) do
      {:ok, {:patch_role, realm, application, fields}}
    end
  end

  defp command(:remove_role, realm, application, nil) do
    with {:ok, realm} <- Input.peer_identifier(realm),
         {:ok, application} <- Input.peer_identifier(application) do
      {:ok, {:remove_role, realm, application}}
    end
  end

  defp command(_, _, _, _), do: {:error, :invalid_request}

  defp created({:ok, %{role_realm: realm, role_application_id: application} = result}, audit_id)
       when is_binary(realm) and is_integer(application) do
    location =
      "/v1/policies/screening/roles/" <>
        URI.encode(realm, &(URI.char_unreserved?(&1) and &1 != ?.)) <>
        "/" <> Integer.to_string(application)

    {:created, location, Configuration.change({:ok, result}, audit_id)}
  end

  defp no_query(%{query_string: ""}), do: :ok
  defp no_query(_), do: {:error, :invalid_request}
end
