defmodule OpenDSC.Management.Auth do
  @moduledoc """
  Per-request bearer verification through the F10 credential authority.

  Accepts Plug-normalized request headers, never logs credential material, and
  never caches users, roles or revocations. Authorization headers are bounded
  to 4096 bytes; generated opaque tokens have exactly 43 Base64URL characters.
  Returned identities contain only user ID, token ID and current role.
  Bearer framing follows RFC 6750 section 2.1; scheme matching follows
  RFC 9110 section 11.1.

  This helper does not expose a route or bypass the TLS/audit startup gate.
  """

  alias OpenDSC.Management.{Core, Input}

  @bearer ~r/\Abearer +([A-Za-z0-9_-]{43})\z/i
  @roles [:viewer, :operator, :administrator]

  @doc "Verify one bearer credential, distinguishing invalid credentials from unavailable authority."
  def authenticate(headers, provider \\ Core.Erlang) do
    with {:ok, token} <- bearer_token(headers) do
      token |> Core.authenticate(provider) |> identity()
    else
      _ -> {:error, :unauthenticated}
    end
  end

  @doc "Extract a bounded bearer token from trusted normalized headers for the native typed command boundary."
  def bearer_token(headers) do
    with [value] <- for({"authorization", value} <- headers, do: value),
         true <- is_binary(value) and byte_size(value) <= 4096,
         [token] <- Regex.run(@bearer, value, capture: :all_but_first) do
      {:ok, token}
    else
      _ -> {:error, :unauthenticated}
    end
  end

  @doc "Format the socket-observed client IP for native audit attribution."
  def source({a, b, c, d}) when a in 0..255 and b in 0..255 and c in 0..255 and d in 0..255,
    do: {:ok, :inet.ntoa({a, b, c, d}) |> List.to_string()}

  def source({a, b, c, d, e, f, g, h})
      when a in 0..65535 and b in 0..65535 and c in 0..65535 and d in 0..65535 and
             e in 0..65535 and f in 0..65535 and g in 0..65535 and h in 0..65535,
      do: {:ok, :inet.ntoa({a, b, c, d, e, f, g, h}) |> List.to_string()}

  def source(_), do: {:error, :invalid_request}

  @doc "Execute a typed native configuration command with the original bearer and socket peer address."
  def configuration_command(headers, remote_ip, request, provider \\ Core.Erlang) do
    with {:ok, token} <- bearer_token(headers),
         {:ok, source} <- source(remote_ip) do
      Core.configuration_command(token, request, source, provider)
    end
  end

  @doc "Execute a typed command from the current connection without accepting credential or source metadata from JSON."
  def configuration_command_from_conn(conn, request, provider)
      when is_map(conn) and is_list(conn.req_headers) do
    configuration_command(conn.req_headers, conn.remote_ip, request, provider)
  end

  def configuration_command_from_conn(_, _, _), do: {:error, :invalid_request}

  defp identity({:ok, %{user_id: user, token_id: token, role: role}})
       when role in @roles do
    with {:ok, ^user} <- Input.identifier(user),
         {:ok, ^token} <- Input.identifier(token) do
      {:ok, %{user_id: user, token_id: token, role: role}}
    else
      _ -> {:error, :unavailable}
    end
  end

  defp identity({:error, :authentication_failed}), do: {:error, :unauthenticated}
  defp identity(_), do: {:error, :unavailable}
end
