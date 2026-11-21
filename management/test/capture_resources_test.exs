defmodule OpenDSC.Management.CaptureResourcesTest.LiveProvider do
  alias OpenDSC.Management.TestServices.Provider

  def authenticate(token), do: Provider.authenticate(token)
  def emit_event(name, fields), do: :opendsc_log.emit(name, fields)

  def execute_audit(context, effect, timeout),
    do: :opendsc_audit.execute(context, effect, timeout)

  def start_capture(peer_id, owner_id, mode, duration_ms),
    do: :opendsc_capture.start_capture(peer_id, owner_id, mode, duration_ms)

  def capture_info(capture_id), do: :opendsc_capture.capture_info(capture_id)

  def stop_capture(capture_id, owner_id, administrator?),
    do: :opendsc_capture.stop_capture(capture_id, owner_id, administrator?)
end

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

  test "administrator starts a bounded unmasked capture through audited admission" do
    capture = %{
      capture_id: "0123456789abcdef0123456789abcdef",
      expires_at_ms: 1_800_000_000_000,
      masking_mode: :unmasked_subscriber_ids
    }

    set(
      {:start_capture, "peer-a", "admin", :unmasked_subscriber_ids, 1000},
      {:ok, capture}
    )

    response =
      request(:post, "/v1/captures", :administrator,
        body: %{
          peer_id: "peer-a",
          masking_mode: "unmasked_subscriber_ids",
          duration_ms: 1000
        }
      )

    assert response.status == 201
    assert JSON.decode!(response.resp_body)["masking_mode"] == "unmasked_subscriber_ids"

    assert_receive {:provider,
                    {:start_capture, "peer-a", "admin", :unmasked_subscriber_ids, 1000}}

    assert_receive {:journal, "audit.intent", %{operation: "startCapture", result: :pending}}
    assert_receive {:journal, "audit.outcome", %{operation: "startCapture", result: :success}}
  end

  test "management admission starts and stops the live capture provider" do
    {:ok, started_apps} = :application.ensure_all_started(:diameter)

    directory =
      Path.join(
        System.tmp_dir!(),
        "opendsc-management-capture-#{System.unique_integer([:positive])}"
      )

    :ok = File.mkdir(directory)
    :ok = File.chmod(directory, 0o700)

    {:ok, capture_pid} =
      :opendsc_capture.test_start_link(%{
        directory: String.to_charlist(directory),
        quota: 100_000,
        retention_ms: 10_000,
        peers: [%{id: "peer-a", enabled: true, transport: :tcp}]
      })

    Process.unlink(capture_pid)

    try do
      denied =
        request(:post, "/v1/captures", :operator,
          body: %{
            peer_id: "peer-a",
            masking_mode: "unmasked_subscriber_ids",
            duration_ms: 1000
          },
          provider: OpenDSC.Management.CaptureResourcesTest.LiveProvider
        )

      assert denied.status == 403
      assert {:ok, :none} == :opendsc_capture.status()

      response =
        request(:post, "/v1/captures", :administrator,
          body: %{
            peer_id: "peer-a",
            masking_mode: "unmasked_subscriber_ids",
            duration_ms: 1000
          },
          provider: OpenDSC.Management.CaptureResourcesTest.LiveProvider
        )

      assert response.status == 201
      capture_id = JSON.decode!(response.resp_body)["capture_id"]

      assert {:ok, %{masking_mode: :unmasked_subscriber_ids}} =
               :opendsc_capture.capture_info(capture_id)

      assert_receive {:journal, "audit.intent", %{operation: "startCapture", result: :pending}}
      assert_receive {:journal, "audit.outcome", %{operation: "startCapture", result: :success}}

      message = [
        :PNR
        | %{
            :"Session-Id" => "synthetic-capture-session",
            :"Vendor-Specific-Application-Id" => %{
              :"Vendor-Id" => 10415,
              :"Auth-Application-Id" => [16_777_217]
            },
            :"Auth-Session-State" => 1,
            :"Origin-Host" => "hss.example.net",
            :"Origin-Realm" => "example.net",
            :"Destination-Host" => "as.example.net",
            :"Destination-Realm" => "example.net",
            :"User-Identity" => %{:"Public-Identity" => ["sip:synthetic-capture@example.net"]},
            :"User-Data" => "synthetic-sh-profile"
          }
      ]

      packet = :diameter_codec.encode(:opendsc_sh_r19, message)
      wire = elem(packet, 4)
      assert :ok == :opendsc_capture.record("peer-a", :opendsc_sh_r19, wire, :ingress)

      stopped =
        request(:delete, "/v1/captures/" <> capture_id, :administrator,
          provider: OpenDSC.Management.CaptureResourcesTest.LiveProvider
        )

      assert stopped.status == 200
      {:ok, captured} = File.read(Path.join(directory, "capture-#{capture_id}.pcapng"))
      assert :binary.match(captured, "sip:synthetic-capture@example.net") != :nomatch
      assert :binary.match(captured, "synthetic-sh-profile") == :nomatch
    after
      if Process.alive?(capture_pid), do: GenServer.stop(capture_pid)
      File.rm_rf!(directory)
      Enum.each(Enum.reverse(started_apps), &:application.stop/1)
    end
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
