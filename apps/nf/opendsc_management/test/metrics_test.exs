defmodule OpenDSC.Management.MetricsTest do
  use OpenDSC.Management.TestServices, async: false

  import Plug.Conn

  @snapshot {:ok,
             %{
               version: 7,
               peer_states: [%{peer_id: "peer-a", state: :connected}],
               alarm_counts: %{critical: 1, major: 0, minor: 0, warning: 0},
               configured_peer_ids: ["peer-a"],
               application_aliases: ["s6a"],
               command_names: ["ulr"]
             }}

  test "metrics scrape is viewer-authenticated HTTPS Prometheus exposition" do
    set(:metrics_snapshot, @snapshot)

    for role <- [nil, :operator, :administrator] do
      response = request(:get, "/v1/metrics", role)

      assert response.status in [401, 403],
             "role #{inspect(role)} got #{response.status}: #{response.resp_body}"

      refute_received {:provider, :metrics_snapshot}
    end

    response = request(:get, "/v1/metrics")
    assert response.status == 200

    assert get_resp_header(response, "content-type") == [
             "text/plain; version=0.0.4; charset=utf-8"
           ]

    assert response.resp_body =~ "# HELP opendsc_configuration_version"
    assert response.resp_body =~ "# TYPE opendsc_configuration_version gauge"
    assert response.resp_body =~ "opendsc_configuration_version 7"
    assert response.resp_body =~ "peer_id=\"peer-a\""
    assert_received {:provider, :metrics_snapshot}
  end

  test "scrape suppresses traffic series whose peer label retired from the current snapshot" do
    :telemetry.execute(
      [:opendsc, :diameter, :request],
      %{count: 1},
      %{peer_id: "retired-peer", application: "s6a", command: "ulr"}
    )

    :telemetry.execute(
      [:opendsc, :diameter, :request],
      %{count: 1},
      %{peer_id: "peer-a", application: "s6a", command: "ulr"}
    )

    set(:metrics_snapshot, @snapshot)
    response = request(:get, "/v1/metrics")

    assert response.status == 200
    assert response.resp_body =~ "peer_id=\"peer-a\""
    refute response.resp_body =~ "retired-peer"

    assert response.resp_body =~
             ~r/opendsc_diameter_requests_total\{[^}]*peer_id="peer-a"[^}]*\} 1/
  end

  test "metrics scrape fails explicitly for unavailable configuration, peer, and alarm snapshots" do
    for source <- [:configuration, :peers, :alarms] do
      set(:metrics_snapshot, {:error, {:snapshot_unavailable, source}})
      response = request(:get, "/v1/metrics")
      assert response.status == 503
      assert JSON.decode!(response.resp_body)["code"] == "core_unavailable"
      assert response.resp_body =~ "Service unavailable"
    end
  end

  test "scrape suppresses retired commands while their peer and application remain active" do
    for command <- ["air", "ulr", "unknown"] do
      :telemetry.execute(
        [:opendsc, :diameter, :request],
        %{count: 1},
        %{peer_id: "peer-a", application: "s6a", command: command}
      )
    end

    set(:metrics_snapshot, @snapshot)
    response = request(:get, "/v1/metrics")
    assert response.status == 200
    assert response.resp_body =~ ~s(command="ulr")
    assert response.resp_body =~ ~s(command="unknown")
    refute response.resp_body =~ ~s(command="air")
  end
end
