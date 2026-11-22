defmodule OpenDSC.Management.Credentials do
  @moduledoc """
  Thin credential mutation adapter over manager-owned F10 authority.

  The manager generates secrets, stores digests, preserves token ownership,
  protects the final enabled administrator and atomically checks the actor.
  This module never generates, persists, exports or logs credentials.

  ## Configuration

  Trusted options are `provider` and `identifier_max_bytes` (1..128).
  Callers must use the authenticated, audited HTTPS router boundary.
  """
  alias OpenDSC.Management.{Auth, Core, Input}
  @roles %{"viewer" => :viewer, "operator" => :operator, "administrator" => :administrator}

  @doc "Issue one native token to a bounded user under the exact requested role."
  def create(version, fields, actor, options \\ []) do
    config = options!(options)

    with %{"user_id" => user, "role" => role} when map_size(fields) == 2 <- fields,
         {:ok, id} <- identifier(user, config[:identifier_max_bytes]),
         {:ok, role} <- Map.fetch(@roles, role) do
      Core.update_configuration(version, {:create_token, id, role}, actor, config[:provider])
    else
      _ -> {:error, :invalid_request}
    end
  end

  @doc "Issue one native token through the typed audited command rather than a generic audit callback."
  def create_command(version, fields, conn, options \\ []) do
    config = options!(options)

    with %{"user_id" => user, "role" => role} when map_size(fields) == 2 <- fields,
         {:ok, id} <- identifier(user, config[:identifier_max_bytes]),
         {:ok, role} <- Map.fetch(@roles, role) do
      Auth.configuration_command_from_conn(
        conn,
        {:update, version, {:create_token, id, role}},
        config[:provider]
      )
    else
      _ -> Auth.configuration_command_from_conn(conn, :invalid_request, config[:provider])
    end
  end

  @doc "Rotate or revoke a bounded token identifier without reimplementing native ownership rules."
  def token(operation, version, id, actor, options \\ [])
      when operation in [:rotate_token, :revoke_token] do
    config = options!(options)

    with {:ok, id} <- Input.identifier(id) do
      Core.update_configuration(version, {operation, id}, actor, config[:provider])
    end
  end

  @doc "Rotate or revoke a token using the typed native audited command."
  def token_command(operation, version, id, conn, options \\ [])
      when operation in [:rotate_token, :revoke_token] do
    config = options!(options)

    case Input.identifier(id) do
      {:ok, id} ->
        Auth.configuration_command_from_conn(
          conn,
          {:update, version, {operation, id}},
          config[:provider]
        )

      _ ->
        Auth.configuration_command_from_conn(conn, :invalid_request, config[:provider])
    end
  end

  @doc "Assign an exact role through native final-administrator and current-authority checks."
  def set_role(version, user, fields, actor, options \\ []) do
    config = options!(options)

    with %{"role" => role} when map_size(fields) == 1 <- fields,
         {:ok, id} <- identifier(user, config[:identifier_max_bytes]),
         {:ok, role} <- Map.fetch(@roles, role) do
      Core.update_configuration(version, {:set_role, id, role}, actor, config[:provider])
    else
      _ -> {:error, :invalid_request}
    end
  end

  @doc "Change one user role through the typed native audited command."
  def set_role_command(version, user, fields, conn, options \\ []) do
    config = options!(options)

    with %{"role" => role} when map_size(fields) == 1 <- fields,
         {:ok, id} <- identifier(user, config[:identifier_max_bytes]),
         {:ok, role} <- Map.fetch(@roles, role) do
      Auth.configuration_command_from_conn(
        conn,
        {:update, version, {:set_role, id, role}},
        config[:provider]
      )
    else
      _ -> Auth.configuration_command_from_conn(conn, :invalid_request, config[:provider])
    end
  end

  @doc "Project approved one-time issuance only; never expose arbitrary provider fields."
  def issued(
        {:ok,
         %{
           outcome: :applied,
           version: version,
           persisted: persisted,
           token: token,
           token_id: token_id,
           user_id: user_id
         } = result},
        id
      )
      when is_integer(version) and version > 0 and is_boolean(persisted) and
             is_binary(token) and is_binary(token_id) and is_binary(user_id) do
    unless Regex.match?(~r/\A[A-Za-z0-9_-]{43}\z/, token) and
             Input.identifier(token_id) == {:ok, token_id} and
             Input.identifier(user_id) == {:ok, user_id},
           do: raise(ArgumentError, "invalid issued credential response")

    result
    |> Map.take([:outcome, :version, :persisted, :token, :token_id, :user_id])
    |> Map.put(:operation_id, id)
  end

  defp identifier(value, maximum) do
    with {:ok, id} <- Input.identifier(value),
         true <- byte_size(id) <= maximum do
      {:ok, id}
    else
      _ -> {:error, :invalid_request}
    end
  end

  defp options!(options) do
    config = Keyword.validate!(options, provider: Core.Erlang, identifier_max_bytes: 128)

    unless is_integer(config[:identifier_max_bytes]) and config[:identifier_max_bytes] in 1..128,
      do: raise(ArgumentError, "invalid credential identifier limit")

    config
  end
end
