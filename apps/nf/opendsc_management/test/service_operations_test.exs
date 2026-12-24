defmodule OpenDSC.Management.ServiceOperationsTest do
  use OpenDSC.Management.TestServices, async: false
  use ExUnitProperties

  test "version pages select the sole active native version and omit private metadata" do
    reply = request(:get, "/v1/configuration/versions?limit=1")
    assert reply.status == 200
    page = JSON.decode!(reply.resp_body)
    assert page["items"] == [%{"version" => 5, "active" => true, "persisted" => false}]
    assert page["active_version"] == 5
    refute reply.resp_body =~ "private-hash"
    refute reply.resp_body =~ "last_known_good"
    cursor = URI.encode_query(cursor: page["next_cursor"], limit: 1)
    next = request(:get, "/v1/configuration/versions?" <> cursor)

    assert JSON.decode!(next.resp_body)["items"] == [
             %{"version" => 2, "active" => false, "persisted" => true}
           ]

    set(:versions, {:ok, %{versions: [%{version: 6, active: true}]}})
    assert request(:get, "/v1/configuration/versions?" <> cursor).status == 412
  end

  test "version views retain the requested export and redact credential authority" do
    reply = request(:get, "/v1/configuration/versions/2")
    assert reply.status == 200

    assert JSON.decode!(reply.resp_body) == %{
             "version" => 2,
             "configuration" => %{"schema_version" => 1, "peers" => [], "routes" => []}
           }

    refute reply.resp_body =~ "private-digest"
    assert_received {:provider, {:export, 2}}
    refute_received {:provider, :versions}

    set({:export, 2}, {:error, :unavailable_version})
    assert request(:get, "/v1/configuration/versions/2").status == 404
  end

  test "rollback passes the verified current actor directly to F10 and preserves persistence" do
    actor = %{user_id: "operator", token_id: "operator-token", role: :operator}

    set(
      {:rollback, 5, 2, actor},
      {:ok, %{outcome: :applied, version: 6, persisted: false, private: "secret"}}
    )

    reply =
      request(:post, "/v1/configuration/rollback", :operator, body: %{version: 2}, version: 5)

    assert reply.status == 200
    result = JSON.decode!(reply.resp_body)
    assert result["version"] == 6
    assert result["persisted"] == false
    refute reply.resp_body =~ "secret"
    assert_received {:provider, {:rollback, 5, 2, ^actor}}

    assert_received {:journal, "audit.intent",
                     %{operation: "rollbackConfiguration", actor_id: "operator"}}

    assert_received {:journal, "audit.outcome", %{result: :success, version: 6}}
  end

  test "malformed native history and exports fail explicitly instead of returning partial views" do
    for versions <- [
          [],
          [nil],
          [%{version: 2, active: false}],
          [%{version: 2, active: true}, %{version: 3, active: true}],
          [%{version: 2, active: true}, %{version: 2, active: false}],
          [%{version: 2, active: true, persisted: "private"}]
        ] do
      set(:versions, {:ok, %{versions: versions}})
      reply = request(:get, "/v1/configuration/versions")
      assert reply.status == 500
      refute reply.resp_body =~ "private"
    end

    for document <- [
          %{"schema_version" => false, "peers" => []},
          %{"schema_version" => 1, "peers" => %{}}
        ] do
      set({:export, 2}, {:ok, JSON.encode!(document)})
      assert request(:get, "/v1/configuration/versions/2").status == 500
    end
  end

  test "active alarm pages project only current native state and stable public identifiers" do
    alarm = alarm_record()
    id = alarm_id(alarm.key)
    set(:active_alarms, [alarm])

    reply = request(:get, "/v1/alarms/active?limit=1")
    assert reply.status == 200

    assert JSON.decode!(reply.resp_body) == %{
             "items" => [
               %{
                 "alarm_id" => id,
                 "alarm_type" => "peer_down",
                 "managed_object" => "peer:peer-1",
                 "severity" => "major",
                 "event_type" => "communicationsAlarm",
                 "probable_cause" => "peer_unavailable",
                 "specific_problem" => "Peer down",
                 "raised_at" => "1970-01-01T00:00:00.000100Z",
                 "changed_at" => "1970-01-01T00:00:00.000200Z",
                 "acknowledged" => false
               }
             ],
             "next_cursor" => nil
           }

    refute reply.resp_body =~ "details"
    assert_received {:provider, :active_alarms}
  end

  test "active alarm continuation pages use stable identifiers and preserve core failures" do
    first = alarm_record()
    second = alarm_record({:peer_down, {:peer, "peer-2"}})
    set(:active_alarms, [second, first])
    [first_id, second_id] = Enum.sort([alarm_id(first.key), alarm_id(second.key)])

    page = request(:get, "/v1/alarms/active?limit=1")
    assert JSON.decode!(page.resp_body)["items"] |> hd() |> Map.fetch!("alarm_id") == first_id
    assert JSON.decode!(page.resp_body)["next_cursor"] == first_id

    continuation =
      request(:get, "/v1/alarms/active?" <> URI.encode_query(limit: 1, cursor: first_id))

    assert JSON.decode!(continuation.resp_body)["items"] |> hd() |> Map.fetch!("alarm_id") ==
             second_id

    assert JSON.decode!(continuation.resp_body)["next_cursor"] == nil

    set(:active_alarms, {:error, :unavailable})
    assert request(:get, "/v1/alarms/active").status == 503
  end

  test "alarm history preserves transitions and exposes native gaps without acknowledgement claims" do
    key = {:peer_down, {:peer, "peer-1"}}

    record = %{
      transition: :cleared,
      transition_id: <<1::128>>,
      alarm: alarm_record(key) |> Map.put(:cleared_at, 300)
    }

    native_cursor = <<1, 1::128, 2::64, 3::256, 4::256>>

    set(
      {:alarm_history, %{from: 100, until: 400, limit: 1}},
      {:ok,
       %{
         items: [record],
         next_cursor: native_cursor,
         history_incomplete: true,
         gaps: [%{from_sequence: 4, until_sequence: 6}],
         gaps_truncated: false
       }}
    )

    reply = request(:get, "/v1/alarms/history?from=100&until=400&limit=1")
    assert reply.status == 200
    page = JSON.decode!(reply.resp_body)
    assert page["history_incomplete"]
    assert page["gaps"] == [%{"from_sequence" => 4, "until_sequence" => 6}]
    assert page["items"] |> hd() |> Map.fetch!("transition") == "cleared"
    refute reply.resp_body =~ "acknowledged"
    assert page["next_cursor"] == Base.url_encode64(native_cursor, padding: false)

    set({:alarm_history, %{from: 100, until: 400, limit: 50}}, {:error, :history_evicted})
    assert request(:get, "/v1/alarms/history?from=100&until=400").status == 409

    assert request(
             :get,
             "/v1/alarms/history?from=100&until=400&cursor=" <>
               URI.encode_www_form("not-a-cursor")
           ).status == 400
  end

  test "alarm history defaults to the latest page and accepts RFC3339 or implicit upper bounds" do
    empty = %{
      items: [],
      next_cursor: nil,
      history_incomplete: false,
      gaps: [],
      gaps_truncated: false
    }

    for {suffix, query} <- [
          {"", %{limit: 50}},
          {"?limit=7", %{limit: 7}},
          {"?from=100", %{from: 100, limit: 50}},
          {"?" <>
             URI.encode_query(
               from: "1970-01-01T01:00:00.000100+01:00",
               until: "1970-01-01T00:00:00.000400Z"
             ), %{from: 100, until: 400, limit: 50}},
          {"?from=1970-01-01T00:00:00.000100Z&until=400", %{from: 100, until: 400, limit: 50}}
        ] do
      set({:alarm_history, query}, {:ok, empty})
      reply = request(:get, "/v1/alarms/history" <> suffix)
      assert reply.status == 200
      assert JSON.decode!(reply.resp_body)["items"] == []
      assert_received {:provider, {:alarm_history, ^query}}
    end

    cursor = <<2, 1::128, 2::64, 400::64, 3::256, 4::256>>
    set({:alarm_history, %{from: 100, limit: 1}}, {:ok, %{empty | next_cursor: cursor}})
    first = request(:get, "/v1/alarms/history?from=100&limit=1")
    assert first.status == 200
    encoded = JSON.decode!(first.resp_body)["next_cursor"]
    assert encoded == Base.url_encode64(cursor, padding: false)
    query = %{from: 100, limit: 1, cursor: cursor}
    set({:alarm_history, query}, {:ok, empty})
    assert request(:get, "/v1/alarms/history?from=100&limit=1&cursor=" <> encoded).status == 200
    assert_received {:provider, {:alarm_history, ^query}}
  end

  test "alarm history rejects duplicate, malformed, incomplete and reversed bounds before core access" do
    for query <- [
          "until=200",
          "from=",
          "from=100&until=200&from=150",
          "from=100&until=200&unexpected=true",
          "from=-1&until=200",
          "from=200&until=100",
          "from=01&until=200",
          "from=100&until=200&limit=101",
          "from=2026-02-30T00:00:00Z",
          "from=2026-11-27T09:00:00",
          "from=2026-11-27T09:00:00.1234567Z",
          "from=1969-12-31T23:59:59Z",
          "from=2026-11-27T10:00:00Z&until=2026-11-27T09:00:00Z"
        ] do
      assert request(:get, "/v1/alarms/history?" <> query).status == 400
    end

    refute_received {:provider, {:alarm_history, _}}
  end

  property "malformed RFC3339 alarm bounds are rejected before native access" do
    check all(month <- integer(13..99), precision <- integer(7..20), max_runs: 30) do
      for value <- [
            "2026-#{month}-01T00:00:00Z",
            "2026-01-01T00:00:00." <> String.duplicate("1", precision) <> "Z",
            "2026-01-01T00:00:00+#{month + 24}:00"
          ] do
        query = URI.encode_query(from: value)
        assert request(:get, "/v1/alarms/history?" <> query).status == 400
      end

      refute_received {:provider, {:alarm_history, _}}
    end
  end

  test "acknowledgement uses the verified operator identity and current alarm key" do
    alarm = alarm_record()
    key = alarm.key
    id = alarm_id(alarm.key)
    actor = %{user_id: "operator", token_id: "operator-token", role: :operator}
    set(:active_alarms, [alarm])
    set({:acknowledge_alarm, key, "operator"}, :ok)

    reply = request(:post, "/v1/alarms/" <> id <> "/acknowledge", :operator)
    assert reply.status == 200
    assert JSON.decode!(reply.resp_body)["outcome"] == "completed"
    assert_received {:provider, {:acknowledge_alarm, ^key, "operator"}}

    assert_received {:journal, "audit.intent",
                     %{operation: "acknowledgeAlarm", actor_id: "operator"}}

    assert_received {:journal, "audit.outcome", %{result: :success}}

    assert request(:post, "/v1/alarms/" <> id <> "/acknowledge", :operator).status == 200
    assert_received {:provider, {:acknowledge_alarm, ^key, "operator"}}
    assert request(:post, "/v1/alarms/" <> id <> "/acknowledge", :viewer).status == 403
    refute_received {:provider, {:acknowledge_alarm, _, _}}
    assert actor.role == :operator

    set(:active_alarms, [])
    assert request(:post, "/v1/alarms/" <> id <> "/acknowledge", :operator).status == 404
    refute_received {:provider, {:acknowledge_alarm, _, _}}
  end

  defp alarm_record(key \\ {:peer_down, {:peer, "peer-1"}}) do
    %{
      key: key,
      severity: :major,
      event_type: :communicationsAlarm,
      probable_cause: :peer_unavailable,
      specific_problem: "Peer down",
      details: %{reason: :watchdog_timeout},
      first_raised: 100,
      last_changed: 200,
      cleared_at: nil,
      acknowledged: false
    }
  end

  defp alarm_id(key) do
    key
    |> :erlang.term_to_binary([:deterministic])
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.url_encode64(padding: false)
  end

  test "rollback denies viewers and malformed preconditions or bodies before the core" do
    assert request(:post, "/v1/configuration/rollback", :viewer, body: %{version: 2}, version: 5).status ==
             403

    assert request(:post, "/v1/configuration/rollback", :operator, body: %{version: 2}).status ==
             428

    for fields <- [%{version: 0}, %{version: "2"}, %{version: 2, actor: "admin"}, %{}] do
      assert request(:post, "/v1/configuration/rollback", :operator, body: fields, version: 5).status ==
               400
    end

    refute_received {:provider, {:rollback, _, _, _}}
  end

  test "rollback preserves authoritative denial, stale, retention, cold and uncertain results" do
    actor = %{user_id: "operator", token_id: "operator-token", role: :operator}

    for {result, status, code} <- [
          {{:error, :authorization_denied}, 403, "authorization_denied"},
          {{:error, {:version_conflict, 6}}, 412, "stale_configuration_version"},
          {{:error, :unavailable_version}, 404, "not_found"},
          {{:error,
            %{
              outcome: :rejected,
              version: 5,
              phase: :preparing,
              reasons: [%{field: :backends, reason: :cold_backend_change}]
            }}, 409, "restart_required"},
          {{:error, %{outcome: :restoration_failed, version: 5}}, 504, "operation_uncertain"}
        ] do
      set({:rollback, 5, 2, actor}, result)

      reply =
        request(:post, "/v1/configuration/rollback", :operator, body: %{version: 2}, version: 5)

      assert reply.status == status
      assert JSON.decode!(reply.resp_body)["code"] == code
      assert is_binary(JSON.decode!(reply.resp_body)["operation_id"])
    end
  end

  property "malformed path versions and continuations cannot reach native configuration state" do
    check all(bytes <- binary(max_length: 128), max_runs: 100) do
      id = URI.encode("invalid-" <> Base.url_encode64(bytes, padding: false))
      assert request(:get, "/v1/configuration/versions/" <> id).status == 400
      assert request(:get, "/v1/configuration/versions?cursor=" <> id).status == 400
    end

    refute_received {:provider, :versions}
    refute_received {:provider, {:export, _}}
  end
end
