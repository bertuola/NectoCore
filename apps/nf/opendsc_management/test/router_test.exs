defmodule OpenDSC.Management.RouterTest do
  use ExUnit.Case, async: true

  import Plug.Conn
  import Plug.Test

  alias OpenDSC.Management.{Endpoint, Router}

  test "unavailable foundation cannot expose even a health result or perform a mutation" do
    for {method, path} <- [
          {:get, "/v1/health/live"},
          {:get, "/v1/peers"},
          {:post, "/v1/peers/configuration"},
          {:get, "/not-an-operation"}
        ] do
      response = conn(method, path) |> Router.call(Router.init([]))
      assert response.status == 503

      assert ["application/problem+json; charset=utf-8"] =
               get_resp_header(response, "content-type")

      assert %{
               "type" => "urn:opendsc:problem:management-foundation-not-ready",
               "status" => 503,
               "code" => "management_foundation_not_ready"
             } = JSON.decode!(response.resp_body)
    end
  end

  test "trusted controllers send bounded projected JSON without enabling any route" do
    response =
      conn(:get, "/")
      |> Router.respond(%{version: 5, persisted: false}, status: 201)

    assert response.status == 201
    assert response.halted
    assert get_resp_header(response, "cache-control") == ["no-store"]
    assert get_resp_header(response, "content-type") == ["application/json; charset=utf-8"]
    assert JSON.decode!(response.resp_body) == %{"version" => 5, "persisted" => false}
  end

  test "plain HTTP rejects bearer credentials before route dispatch" do
    for path <- ["/v1/peers", "/docs", "/redoc", "/openapi.json"] do
      response =
        conn(:get, path)
        |> put_req_header("authorization", "Bearer " <> String.duplicate("t", 43))
        |> Endpoint.call(Endpoint.init(scheme: "http", auth: "none"))

      assert response.status == 400
      assert JSON.decode!(response.resp_body)["code"] == "invalid_input"
      refute Map.has_key?(response.private, :management_provider)
    end
  end

  test "ReDoc serves the local OpenAPI contract as public read-only documentation" do
    for {scheme, auth} <- [{"http", "none"}, {"https", "token"}] do
      response =
        conn(:get, "#{scheme}://localhost/redoc")
        |> Endpoint.call(Endpoint.init(scheme: scheme, auth: auth))

      assert response.status == 200
      assert get_resp_header(response, "content-type") == ["text/html; charset=utf-8"]
      assert get_resp_header(response, "cache-control") == ["no-store"]
      assert get_resp_header(response, "x-content-type-options") == ["nosniff"]
      assert get_resp_header(response, "referrer-policy") == ["no-referrer"]
      assert response.resp_body =~ ~s(spec-url="/openapi.json")
      assert response.resp_body =~ ~s(layout="three-panel")
      assert response.resp_body =~ ~s(disable-telemetry="true")
      assert response.resp_body =~ ~s(<script type="module")
      assert response.resp_body =~ "redoc@3.2.0/bundles/redoc.standalone.js"
    end
  end

  test "Swagger UI and the OpenAPI document are served as static read-only pages" do
    router = Router.init([])

    ui =
      conn(:get, "/docs")
      |> put_private(:management_settings, scheme: "http", auth: "none")
      |> Router.call(router)

    assert ui.status == 200
    assert get_resp_header(ui, "content-type") == ["text/html; charset=utf-8"]
    assert ui.resp_body =~ "swagger-ui-dist@5.18.2"
    assert ui.resp_body =~ ~s(url: "/openapi.json")
    assert get_resp_header(ui, "x-content-type-options") == ["nosniff"]

    spec =
      conn(:get, "/openapi.json")
      |> put_private(:management_settings, scheme: "http", auth: "none")
      |> Router.call(router)

    assert spec.status == 200
    assert get_resp_header(spec, "content-type") == ["application/json; charset=utf-8"]
    assert JSON.decode!(spec.resp_body)["info"]["title"] == "OpenDSC Management API"
  end

  test "oversized projected results are explicit problems, never partial successes" do
    response =
      conn(:get, "/")
      |> Router.respond(%{data: String.duplicate("x", 100)}, response_max_bytes: 32)

    assert response.status == 502
    assert response.halted
    assert JSON.decode!(response.resp_body)["code"] == "result_too_large"
    refute response.resp_body =~ String.duplicate("x", 100)
  end
end
