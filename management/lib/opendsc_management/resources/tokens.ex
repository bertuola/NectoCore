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
  alias OpenDSC.Management.{Auth, Credentials, Router}
  alias OpenDSC.Management.Resources.Configuration

  @doc "Create a credential using the approved one-time administrator TLS channel."
  def create(conn, options \\ []) do
    query = conn.query_string
    config = Configuration.identifier_options(conn, options)

    Router.request(
      conn,
      "createToken",
      fn _actor, version, fields ->
        case no_query(query) do
          :ok -> Credentials.create_command(version, fields, conn, config)
          _ -> Auth.configuration_command_from_conn(conn, :invalid_request, config[:provider])
        end
      end,
      &Credentials.issued/2,
      options
      |> Keyword.put(:body, :json)
      |> Keyword.put(:status, 201)
      |> Keyword.put(:native_command, true)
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
      fn _actor, version, _ ->
        case no_query(query) do
          :ok -> Credentials.token_command(native, version, id, conn, config)
          _ -> Auth.configuration_command_from_conn(conn, :invalid_request, config[:provider])
        end
      end,
      projection,
      Keyword.put(options, :native_command, true)
    )
  end

  defp no_query(""), do: :ok
  defp no_query(_), do: {:error, :invalid_request}
end
