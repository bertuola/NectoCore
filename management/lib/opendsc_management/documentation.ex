defmodule OpenDSC.Management.Documentation do
  @moduledoc """
  Serves public, read-only Swagger UI and OpenAPI documentation routes.

  Swagger UI assets are loaded from a pinned CDN release; the API document is
  served locally and contains no credentials.

  ## Configuration

  Both documents are static and contain no credentials or runtime state. API
  authorization still applies to every operation described by the UI.
  """

  @openapi_path Path.expand("../../openapi.json", __DIR__)
  @external_resource @openapi_path
  @openapi_json File.read!(@openapi_path)

  @swagger_html """
  <!doctype html>
  <html lang="en">
    <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <title>OpenDSC Management API</title>
      <link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/swagger-ui-dist@5.18.2/swagger-ui.css">
    </head>
    <body>
      <div id="swagger-ui"></div>
      <script src="https://cdn.jsdelivr.net/npm/swagger-ui-dist@5.18.2/swagger-ui-bundle.js"></script>
      <script>
        window.addEventListener("load", () => {
          window.ui = SwaggerUIBundle({
            url: "/openapi.json",
            dom_id: "#swagger-ui",
            deepLinking: true,
            presets: [SwaggerUIBundle.presets.apis],
            layout: "BaseLayout"
          });
        });
      </script>
    </body>
  </html>
  """

  @doc "Serve the interactive Swagger UI."
  def swagger(conn), do: respond(conn, "text/html", @swagger_html)

  @doc "Serve the canonical OpenAPI JSON."
  def openapi(conn), do: respond(conn, "application/json", @openapi_json)

  defp respond(conn, content_type, body) do
    conn
    |> Plug.Conn.put_resp_content_type(content_type)
    |> Plug.Conn.put_resp_header("cache-control", "no-store")
    |> Plug.Conn.put_resp_header("x-content-type-options", "nosniff")
    |> Plug.Conn.put_resp_header("referrer-policy", "no-referrer")
    |> Plug.Conn.send_resp(200, body)
    |> Plug.Conn.halt()
  end
end
