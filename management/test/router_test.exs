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
    response =
      conn(:get, "/v1/peers")
      |> put_req_header("authorization", "Bearer " <> String.duplicate("t", 43))
      |> Endpoint.call(Endpoint.init(scheme: "http", auth: "none"))

    assert response.status == 400
    assert JSON.decode!(response.resp_body)["code"] == "invalid_input"
    refute Map.has_key?(response.private, :management_provider)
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
