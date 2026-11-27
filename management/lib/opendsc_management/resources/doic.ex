defmodule OpenDSC.Management.Resources.Doic do
  @moduledoc """
  Audited DOIC sequence-ledger provisioning boundary.

  The authority and service-gate integration is not yet available. Valid
  requests fail explicitly without touching a ledger or enabling Diameter.
  """

  alias OpenDSC.Management.Router

  @doc "Validate a fixed provisioning mode after authorization and audit admission."
  def provision(conn, options \\ []) do
    Router.request(
      conn,
      "provisionDoicSequenceLedger",
      fn _, _, body ->
        case {conn.query_string, body} do
          {"", %{"mode" => mode} = request}
          when map_size(request) == 1 and mode in ["fresh", "recover"] ->
            {:error, :unsupported}

          _ ->
            {:error, :invalid_request}
        end
      end,
      fn _, _ -> raise "DOIC provisioning is unavailable" end,
      Keyword.put(options, :body, :json)
    )
  end
end
