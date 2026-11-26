defmodule OpenDSC.Management.ProblemTest do
  use ExUnit.Case, async: false
  use ExUnitProperties

  import ExUnit.CaptureLog

  alias OpenDSC.Management.Problem

  @codes Path.expand("../openapi.json", __DIR__)
         |> File.read!()
         |> JSON.decode!()
         |> get_in(["components", "schemas", "Problem", "properties", "code", "enum"])

  test "maps protocol failures to safe RFC 9457 bodies and halts dispatch" do
    for {reason, status} <- [
          invalid_request: 400,
          invalid_json: 400,
          json_too_deep: 400,
          unauthenticated: 401,
          forbidden: 403,
          not_found: 404,
          request_timeout: 408,
          conflict: 409,
          stale_version: 412,
          request_too_large: 413,
          unsupported_media_type: 415,
          invalid_candidate: 422,
          precondition_required: 428,
          response_too_large: 502,
          unavailable: 503,
          unsupported: 503,
          audit_failure: 503,
          audit_timeout: 503,
          core_timeout: 504,
          uncertain: 504,
          internal_error: 500,
          management_foundation_not_ready: 503
        ] do
      response =
        Plug.Test.conn(:post, "/secret-path?token=do-not-reflect") |> Problem.respond(reason)

      body = JSON.decode!(response.resp_body)

      assert response.status == status
      assert response.halted
      assert body["status"] == status
      assert body["code"] in @codes
      assert String.starts_with?(body["type"], "urn:opendsc:problem:")
      assert is_binary(body["title"]) and body["title"] != ""
      assert is_binary(body["detail"]) and body["detail"] != ""

      if reason in [:core_timeout, :uncertain] do
        assert body["outcome"] == "uncertain"
      else
        refute Map.has_key?(body, "outcome")
      end

      refute response.resp_body =~ "do-not-reflect"
      assert Plug.Conn.get_resp_header(response, "cache-control") == ["no-store"]

      assert Plug.Conn.get_resp_header(response, "content-type") ==
               ["application/problem+json; charset=utf-8"]

      if status == 401 do
        assert Plug.Conn.get_resp_header(response, "www-authenticate") == [
                 ~s(Bearer realm="opendsc")
               ]
      else
        assert Plug.Conn.get_resp_header(response, "www-authenticate") == []
      end
    end
  end

  test "unexpected failures produce visible bounded shared-format logs, not leaked exceptions" do
    secret = "synthetic-bearer-and-payload"

    log =
      capture_log([formatter: {:opendsc_json_formatter, %{}}], fn ->
        response =
          Plug.Test.conn(:get, "/")
          |> Problem.respond({:unexpected_core_exception, %{payload: secret}})

        assert response.status == 500
        refute response.resp_body =~ secret
      end)

    refute log =~ secret
    event = JSON.decode!(String.trim(log))
    assert event["event"] == "management.request"
    assert event["details"]["result"] == "failed"
    assert event["reason"]["category"] == "core_failure"
  end

  test "maps documented core mutation outcomes without exposing validation payloads" do
    for {failure, status, code, outcome} <- [
          {{:version_conflict, 5}, 412, "stale_configuration_version", "not_applied"},
          {%{
             outcome: :rejected,
             version: 5,
             phase: :validating,
             reasons: [%{field: :peers, reason: :invalid_field, value: "private-payload"}]
           }, 422, "invalid_input", "not_applied"},
          {%{
             outcome: :rejected,
             version: 5,
             phase: :preparing,
             reasons: [%{field: :backends, reason: :cold_backend_change}]
           }, 409, "restart_required", "not_applied"},
          {%{outcome: :rolled_back, version: 5, phase: :warm, reason: :transport_start_failed},
           409, "operation_failed", "not_applied"},
          {%{outcome: :restoration_failed, version: 5}, 504, "operation_uncertain", "uncertain"}
        ] do
      response =
        Plug.Test.conn(:put, "/v1/routes")
        |> Problem.from_core({:audited, {:error, failure}, "audit-operation"})

      body = JSON.decode!(response.resp_body)
      assert response.status == status
      assert body["code"] == code
      assert body["operation_id"] == "audit-operation"
      assert body["outcome"] == outcome
      assert body["current_version"] == 5
      refute response.resp_body =~ "private-payload"

      if is_map(failure) and Map.has_key?(failure, :reasons) do
        [reason] = failure.reasons

        assert body["reasons"] == [
                 %{
                   "field" => Atom.to_string(reason.field),
                   "reason" => Atom.to_string(reason.reason)
                 }
               ]
      end

      if code == "restart_required", do: assert(body["restart_required"] == true)
    end
  end

  test "retains native uncertainty correlation and maps explicit unavailable outcomes" do
    response =
      Plug.Test.conn(:post, "/")
      |> Problem.from_core({:error, %{reason: :uncertain, operation_id: "uncertain-operation"}})

    assert response.status == 504
    assert JSON.decode!(response.resp_body)["operation_id"] == "uncertain-operation"
    assert JSON.decode!(response.resp_body)["outcome"] == "uncertain"

    for {reason, status, code} <- [
          {:not_ready, 503, "core_unavailable"},
          {:unavailable, 503, "core_unavailable"},
          {:unavailable_version, 404, "not_found"},
          {:authorization_denied, 403, "authorization_denied"},
          {:audit_capacity, 503, "audit_unavailable"},
          {:audit_timeout, 503, "audit_unavailable"}
        ] do
      response = Plug.Test.conn(:get, "/") |> Problem.from_core({:error, reason})
      assert response.status == status
      assert JSON.decode!(response.resp_body)["code"] == code
    end
  end

  test "invalid core correlation is a visible server error rather than reflected metadata" do
    log =
      capture_log([formatter: {:opendsc_json_formatter, %{}}], fn ->
        response =
          Plug.Test.conn(:post, "/")
          |> Problem.from_core(
            {:error, %{reason: :uncertain, operation_id: "private-payload\nunsafe"}}
          )

        assert response.status == 500
        refute response.resp_body =~ "private-payload"
      end)

    refute log =~ "private-payload"
    assert JSON.decode!(String.trim(log))["event"] == "management.request"
  end

  test "invalid validation metadata is explicit and cannot disclose strings or arbitrary fields" do
    log =
      capture_log([formatter: {:opendsc_json_formatter, %{}}], fn ->
        for reason <- [
              %{field: "private-reason-marker", reason: :invalid_field},
              %{field: :peers, reason: "private-reason-marker"},
              %{field: :peers, reason: :invalid_field, index: -1},
              %{field: :"private-reason-marker\n", reason: :invalid_field},
              :private
            ] do
          response = rejected([reason])
          assert response.status == 500
          body = JSON.decode!(response.resp_body)
          assert body["outcome"] == "not_applied"
          assert body["operation_id"] == "rejected-operation"
          refute response.resp_body =~ "private-reason-marker"
        end
      end)

    refute log =~ "private-reason-marker"
    assert log =~ "core_failure"
  end

  test "validation reasons preserve indexes and cannot produce partial oversized diagnostics" do
    reason = %{field: :peers, reason: :invalid_field, index: 0, payload: "private-reason-marker"}
    response = rejected([reason])
    assert response.status == 422

    assert JSON.decode!(response.resp_body)["reasons"] == [
             %{"field" => "peers", "reason" => "invalid_field", "index" => 0}
           ]

    log =
      capture_log([formatter: {:opendsc_json_formatter, %{}}], fn ->
        response = rejected(List.duplicate(reason, 25_000))
        assert response.status == 502
        body = JSON.decode!(response.resp_body)
        assert body["outcome"] == "not_applied"
        assert body["operation_id"] == "rejected-operation"
        refute Map.has_key?(body, "reasons")
        refute response.resp_body =~ "private-reason-marker"
      end)

    refute log =~ "private-reason-marker"
  end

  test "global conflict projects only valid enabled peer IDs and never truncates them" do
    response = global_rejection(["a", "b"], "private-payload")
    assert response.status == 409
    assert JSON.decode!(response.resp_body)["enabled_peers"] == ["a", "b"]
    refute response.resp_body =~ "private-payload"

    capture_log(fn ->
      invalid = global_rejection(["a", 123], "private-payload")
      assert invalid.status == 500
      refute invalid.resp_body =~ "private-payload"

      oversized = global_rejection([String.duplicate("x", 1_100_000)], "private-payload")
      assert oversized.status == 502
      refute Map.has_key?(JSON.decode!(oversized.resp_body), "enabled_peers")
    end)
  end

  defp global_rejection(peers, payload) do
    Plug.Test.conn(:put, "/v1/configuration/global")
    |> Problem.from_core(
      {:error,
       %{
         outcome: :rejected,
         version: 5,
         phase: :preparing,
         reasons: [
           %{field: :global, reason: :peers_not_disabled, enabled_peers: peers, payload: payload}
         ]
       }}
    )
  end

  property "arbitrary binary reason values cannot masquerade as core-owned diagnostic labels" do
    check all(bytes <- binary(max_length: 128), max_runs: 200) do
      log =
        capture_log([formatter: {:opendsc_json_formatter, %{}}], fn ->
          response = rejected([%{field: :peers, reason: "private-reason-marker" <> bytes}])
          assert response.status == 500
          refute response.resp_body =~ "private-reason-marker"
        end)

      refute log =~ "private-reason-marker"
    end
  end

  test "oversized error metadata cannot erase uncertainty or audit correlation" do
    log =
      capture_log([formatter: {:opendsc_json_formatter, %{}}], fn ->
        response =
          Plug.Test.conn(:post, "/")
          |> Problem.from_core(
            {:audited,
             {:error, %{outcome: :restoration_failed, version: :erlang.bsl(1, 4_000_000)}},
             "uncertain-operation"}
          )

        assert response.status == 504
        assert byte_size(response.resp_body) < 1024
        body = JSON.decode!(response.resp_body)
        assert body["outcome"] == "uncertain"
        assert body["operation_id"] == "uncertain-operation"
        refute Map.has_key?(body, "current_version")
      end)

    assert JSON.decode!(String.trim(log))["reason"]["category"] == "core_failure"
  end

  defp rejected(reasons) do
    Plug.Test.conn(:put, "/v1/routes")
    |> Problem.from_core(
      {:audited,
       {:error, %{outcome: :rejected, version: 5, phase: :validating, reasons: reasons}},
       "rejected-operation"}
    )
  end
end
