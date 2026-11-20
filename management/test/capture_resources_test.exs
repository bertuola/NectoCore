defmodule OpenDSC.Management.CaptureResourcesTest do
  use OpenDSC.Management.TestServices, async: false

  test "masked start derives owner from authentication and defaults to a finite duration" do
    capture = %{
      capture_id: "0123456789abcdef0123456789abcdef",
      expires_at_ms: 1_800_000_000_000,
      masking_mode: :masked
    }

    set(
      {:start_capture, "peer-a", "operator", :masked, :undefined},
      {:ok, capture}
    )

    response =
      request(:post, "/v1/captures", :operator,
        body: %{peer_id: "peer-a", masking_mode: "masked"}
      )

    assert response.status == 201
    assert JSON.decode!(response.resp_body)["capture_id"] == capture.capture_id
    assert_receive {:provider, {:start_capture, "peer-a", "operator", :masked, :undefined}}
    assert_receive {:journal, "audit.intent", %{operation: "startCapture"}}
    assert_receive {:journal, "audit.outcome", %{operation: "startCapture", result: :success}}
  end

  test "unmasked capture requires an administrator and audit admission before provider start" do
    body = %{
      peer_id: "peer-a",
      masking_mode: "unmasked_subscriber_ids",
      duration_ms: 1000
    }

    denied = request(:post, "/v1/captures", :operator, body: body)
    assert denied.status == 403
    refute_receive {:provider, {:start_capture, _, _, _, _}}

    assert_receive {:journal, "audit.intent", %{operation: "startCapture"}}
    assert_receive {:journal, "audit.outcome", %{operation: "startCapture", result: :denied}}

    :ok = GenServer.stop(:opendsc_audit)
    unavailable = request(:post, "/v1/captures", :administrator, body: body)
    assert unavailable.status == 503
    refute_receive {:provider, {:start_capture, _, _, _, _}}
  end

  test "capture duration and extra request fields are rejected before the provider runs" do
    assert request(:post, "/v1/captures", :operator,
             body: %{peer_id: "peer-a", masking_mode: "masked", duration_ms: 0}
           ).status == 400

    assert request(:post, "/v1/captures", :administrator,
             body: %{
               peer_id: "peer-a",
               masking_mode: "unmasked_subscriber_ids",
               duration_ms: 300_001
             }
           ).status == 400

    assert request(:post, "/v1/captures", :operator,
             body: %{peer_id: "peer-a", masking_mode: "masked", owner_id: "admin"}
           ).status == 400

    refute_receive {:provider, {:start_capture, _, _, _, _}}
  end

  test "active capture conflicts and invalid quota remain explicit provider failures" do
    set({:start_capture, "peer-a", "operator", :masked, 60_000}, {:error, :conflict})

    conflict =
      request(:post, "/v1/captures", :operator,
        body: %{peer_id: "peer-a", masking_mode: "masked", duration_ms: 60_000}
      )

    assert conflict.status == 409
    assert_receive {:provider, {:start_capture, "peer-a", "operator", :masked, 60_000}}

    set({:start_capture, "peer-a", "operator", :masked, :undefined}, {:error, :unavailable})

    unavailable =
      request(:post, "/v1/captures", :operator,
        body: %{peer_id: "peer-a", masking_mode: "masked"}
      )

    assert unavailable.status == 503
    assert_receive {:provider, {:start_capture, "peer-a", "operator", :masked, :undefined}}
  end

  test "stop authorization uses provider owner and masking state, not request fields" do
    capture_id = "0123456789abcdef0123456789abcdef"

    set(
      {:capture_info, capture_id},
      {:ok,
       %{
         capture_id: capture_id,
         owner_id: "operator",
         peer_id: "peer-a",
         masking_mode: :masked
       }}
    )

    set(
      {:stop_capture, capture_id, "operator", false},
      {:ok,
       %{
         capture_id: capture_id,
         peer_id: "peer-a",
         state: :stopped,
         bytes_written: 1024
       }}
    )

    response = request(:delete, "/v1/captures/" <> capture_id, :operator)
    assert response.status == 200
    assert_receive {:provider, {:capture_info, ^capture_id}}
    assert_receive {:provider, {:stop_capture, ^capture_id, "operator", false}}

    set(
      {:capture_info, capture_id},
      {:ok,
       %{
         capture_id: capture_id,
         owner_id: "operator",
         peer_id: "peer-a",
         masking_mode: :unmasked_subscriber_ids
       }}
    )

    denied = request(:delete, "/v1/captures/" <> capture_id, :operator)
    assert denied.status == 403
    refute_receive {:provider, {:stop_capture, ^capture_id, _, _}}
  end

  test "administrator can stop another owner's capture using provider metadata" do
    capture_id = "0123456789abcdef0123456789abcdef"

    set(
      {:capture_info, capture_id},
      {:ok,
       %{
         capture_id: capture_id,
         owner_id: "operator",
         peer_id: "peer-a",
         masking_mode: :unmasked_subscriber_ids
       }}
    )

    set(
      {:stop_capture, capture_id, "admin", true},
      {:ok,
       %{
         capture_id: capture_id,
         peer_id: "peer-a",
         state: :stopped,
         bytes_written: 1024
       }}
    )

    response = request(:delete, "/v1/captures/" <> capture_id, :administrator)
    assert response.status == 200
    assert_receive {:provider, {:stop_capture, ^capture_id, "admin", true}}
  end
end
