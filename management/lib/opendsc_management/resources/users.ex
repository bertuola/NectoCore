defmodule OpenDSC.Management.Resources.Users do
  @moduledoc """
  Administrator-only user views and manager-atomic role assignments.

  Both reads and changes use synchronized audit admission. Public views contain
  only user identity, role and enabled state, never token records or digests.
  F10 enforces the final enabled administrator and immediate role changes.

  ## Configuration

  Uses trusted router options and endpoint identifier/page/deadline limits.
  No environment, private storage or local bootstrap operations are accessed.
  """
  alias OpenDSC.Management.{Auth, Core, Credentials, Input, Pagination, Router}
  alias OpenDSC.Management.Resources.Configuration

  @doc "Read bounded, version-bound credential-free native users after administrator audit admission."
  def list(conn, options \\ []) do
    page =
      Pagination.parameters(conn.query_string, Map.get(conn.private, :management_settings, []))

    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "listManagementUsers",
      fn _, _, _ ->
        with {:ok, page} <- page,
             {:ok, %{version: version, users: users}}
             when is_integer(version) and version > 0 and is_list(users) <-
               Core.management_users(provider),
             {:ok, items} <- views(users) do
          Pagination.page(items, version, page)
        else
          {:error, _} = failure -> failure
          _ -> {:error, :invalid_response}
        end
      end,
      fn {:ok, page}, _ -> page end,
      options
    )
  end

  @doc "Change only the role field through F10; request fields cannot supply actor authority."
  def set_role(conn, id, options \\ []) do
    query = conn.query_string
    config = Configuration.identifier_options(conn, options)

    Router.request(
      conn,
      "changeUserRole",
      fn _actor, version, fields ->
        if query == "",
          do: Credentials.set_role_command(version, id, fields, conn, config),
          else: Auth.configuration_command_from_conn(conn, :invalid_request, config[:provider])
      end,
      &Configuration.change/2,
      options
      |> Keyword.put(:body, :json)
      |> Keyword.put(:native_command, true)
    )
  end

  defp views(users) do
    Enum.reduce_while(users, {:ok, []}, fn
      %{user_id: id, role: role, enabled: enabled} = user, {:ok, acc}
      when role in [:viewer, :operator, :administrator] and is_boolean(enabled) ->
        if Input.identifier(id) == {:ok, id},
          do: {:cont, {:ok, [Map.take(user, [:user_id, :role, :enabled]) | acc]}},
          else: {:halt, {:error, :invalid_response}}

      _, _ ->
        {:halt, {:error, :invalid_response}}
    end)
    |> case do
      {:ok, items} -> {:ok, Enum.reverse(items)}
      failure -> failure
    end
  end
end
