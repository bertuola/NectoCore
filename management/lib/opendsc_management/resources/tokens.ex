defmodule OpenDSC.Management.Resources.Tokens do
  @moduledoc """
  Administrator-only, versioned and audited token REST operations.

  Issuance and rotation deliver the native secret once over the authenticated
  TLS response with no-store caching. Missing audit confirmation suppresses
  delivery, never substitutes a token or retries an uncertain mutation.

  ## Configuration

  Uses trusted router options and endpoint identifier/body/deadline limits.
  Reads no environment and exposes no local bootstrap provisioning route.
  """
  alias OpenDSC.Management.{Credentials, Router}
  alias OpenDSC.Management.Resources.Configuration

  @doc "Create a credential using the approved one-time administrator TLS channel."
  def create(conn, options \\ []) do
    query = conn.query_string
    config = Configuration.identifier_options(conn, options)

    Router.request(
      conn,
      "createToken",
      fn actor, version, fields ->
        with :ok <- no_query(query), do: Credentials.create(version, fields, actor, config)
      end,
      &Credentials.issued/2,
      options |> Keyword.put(:body, :json) |> Keyword.put(:status, 201)
    )
  end

  @doc "Rotate an owned native token; the old credential is revoked atomically."
  def rotate(conn, id, options \\ []),
    do:
      mutate(
        conn,
        id,
        "rotateToken",
        :rotate_token,
        &Credentials.issued/2,
        Keyword.put(options, :status, 201)
      )

  @doc "Revoke a token under native final-administrator and current-actor checks."
  def revoke(conn, id, options \\ []),
    do: mutate(conn, id, "revokeToken", :revoke_token, &Configuration.change/2, options)

  defp mutate(conn, id, operation, native, projection, options) do
    query = conn.query_string
    config = Configuration.identifier_options(conn, options)

    Router.request(
      conn,
      operation,
      fn actor, version, _ ->
        with :ok <- no_query(query), do: Credentials.token(native, version, id, actor, config)
      end,
      projection,
      options
    )
  end

  defp no_query(""), do: :ok
  defp no_query(_), do: {:error, :invalid_request}
end
