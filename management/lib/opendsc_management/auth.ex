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
    with [value] <- for({"authorization", value} <- headers, do: value),
         true <- is_binary(value) and byte_size(value) <= 4096,
         [token] <- Regex.run(@bearer, value, capture: :all_but_first) do
      token |> Core.authenticate(provider) |> identity()
    else
      _ -> {:error, :unauthenticated}
    end
  end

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
