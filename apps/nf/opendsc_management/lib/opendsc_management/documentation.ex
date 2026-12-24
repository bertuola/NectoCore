defmodule OpenDSC.Management.Documentation do
  @moduledoc """
  Serves public, read-only Swagger UI, ReDoc and OpenAPI documentation routes.

  Swagger UI and ReDoc assets are loaded from pinned CDN releases; the API
  document is served locally and contains no credentials.

  ReDoc provides responsive three-panel navigation and native light/dark
  controls. Its telemetry is disabled.

  ## Configuration

  These documents are static and contain no credentials or runtime state. API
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

  @redoc_html """
  <!doctype html>
  <html lang="en">
    <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <title>OpenDSC Management API Reference</title>
      <style>
        body { margin: 0; }
        :root {
          --font-family-base: system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
        }
        :root:has(.redoc.light) {
          color-scheme: light;
          --color-primary-base: #0057b8;
        }
        :root:has(.redoc.dark) {
          color-scheme: dark;
          --color-primary-base: #7ab8ff;
        }
      </style>
    </head>
    <body>
      <redoc spec-url="/openapi.json" layout="three-panel" disable-telemetry="true"></redoc>
      <script type="module" src="https://cdn.jsdelivr.net/npm/redoc@3.2.0/bundles/redoc.standalone.js" integrity="sha384-soePwl0x1c2YjeKh+y64SAmVdaWUku+jlcELfXN/40dlTLEP+0/c3Bn+NrkOjL19" crossorigin="anonymous"></script>
    </body>
  </html>
  """

  @doc "Serve the interactive Swagger UI."
  def swagger(conn), do: respond(conn, "text/html", @swagger_html)

  @doc "Serve the read-only ReDoc API reference."
  def redoc(conn), do: respond(conn, "text/html", @redoc_html)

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
