defmodule OpenDSC.Management.Resources.ScreeningRoles do
  @moduledoc """
  Versioned screening roles identified by realm and Application-Id.

  ## Configuration

  Uses trusted router options and endpoint limits; reads no environment.
  """

  alias OpenDSC.Management.{Auth, Core, Input, Router}
  alias OpenDSC.Management.Resources.Configuration

  @doc "Read the screening role collection."
  def list(conn, options \\ []),
    do: Configuration.show(conn, "listScreeningRoles", :roles, options)

  @doc "Replace all screening roles without changing partners."
  def replace(conn, options \\ []),
    do: Configuration.replace(conn, "replaceScreeningRoles", :roles, options)

  @doc "Clear all screening roles; native screening defaults then apply."
  def clear(conn, options \\ []),
    do:
      Configuration.clear(
        conn,
        "clearScreeningRoles",
        :clear_roles,
        {:replace, %{"roles" => []}},
        options
      )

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

  @doc "Replace the role value of an existing realm/Application-Id pair."
  def update(conn, realm, application, options \\ []),
    do: mutate(conn, "updateScreeningRole", :update_role, realm, application, options, :json)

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
      &Configuration.change/2,
      options |> Keyword.put(:body, body) |> Keyword.put(:native_command, true)
    )
  end

  defp command(:add_role, nil, nil, role), do: {:ok, {:add_role, role}}

  defp command(:update_role, realm, application, %{"role" => role} = body)
       when map_size(body) == 1 and is_binary(role) do
    with {:ok, realm} <- Input.peer_identifier(realm),
         {:ok, application} <- Input.peer_identifier(application) do
      {:ok, {:update_role, realm, application, role}}
    end
  end

  defp command(:remove_role, realm, application, nil) do
    with {:ok, realm} <- Input.peer_identifier(realm),
         {:ok, application} <- Input.peer_identifier(application) do
      {:ok, {:remove_role, realm, application}}
    end
  end

  defp command(_, _, _, _), do: {:error, :invalid_request}
  defp no_query(%{query_string: ""}), do: :ok
  defp no_query(_), do: {:error, :invalid_request}
end
