defmodule OpenDSC.Management.ServiceQueriesTest do
  use OpenDSC.Management.TestServices, async: false
  use ExUnitProperties

  @event %{
    event_id: "event-1",
    operation_id: "operation-1",
    timestamp: "2026-11-18T04:10:20.000Z",
    actor_id: "operator",
    role: "operator",
    operation: "rollbackConfiguration",
    configuration_version: 5,
    stage: "outcome",
    result: "success",
    token: "private-token"
  }
  @backup_id String.duplicate("a", 32)
  @backup %{
    backup_id: @backup_id,
    created_at: "2026-11-18T04:10:20Z",
    configuration_version: 5,
    verified: true
  }

  test "health preserves distinct native starting/ready/stopping states without peer queries" do
    for {phase, readiness, reasons} <- [
          {:starting, :not_ready, [:startup_in_progress]},
          {:starting, :not_ready, [:doic_not_ready]},
          {:ready, :ready, []},
          {:stopping, :not_ready, [:shutting_down]},
          {:stopped, :not_ready, [:startup_failed]}
        ],
        path <- ["/v1/health/live", "/v1/health/ready"] do
      state = %{liveness: :alive, readiness: readiness, phase: phase, reasons: reasons}
      set(:status, {:ok, Map.put(state, :private, "private-status")})
      reply = request(:get, path)
      assert reply.status == 200
      assert JSON.decode!(reply.resp_body) == JSON.decode!(JSON.encode!(state))
      refute reply.resp_body =~ "private-status"
    end
  end

  test "health is authenticated and unavailable or malformed status is not fabricated as alive" do
    for path <- ["/v1/health/live", "/v1/health/ready"] do
      assert request(:get, path, nil).status == 401
      set(:status, {:error, :not_started})
      assert request(:get, path).status == 503
      set(:status, {:ok, %{liveness: :alive}})
      assert request(:get, path).status == 500
      assert request(:get, path <> "?unexpected=1").status == 400
    end
  end

  test "audit reads are administrator-only, bounded, projected and audited without recursion" do
    options = %{limit: 2, cursor: "s=abc;i=123", timeout: 5000}
    set({:audit, options}, {:ok, %{items: [@event], next_cursor: :null, private: "private-page"}})
    path = "/v1/audit?" <> URI.encode_query(limit: 2, cursor: options.cursor)

    for role <- [:viewer, :operator] do
      assert request(:get, path, role).status == 403
      refute_received {:provider, {:audit, _}}
    end

    reply = request(:get, path, :administrator)
    assert reply.status == 200

    assert JSON.decode!(reply.resp_body)["items"] == [
             JSON.decode!(JSON.encode!(Map.delete(@event, :token)))
           ]

    assert JSON.decode!(reply.resp_body)["next_cursor"] == nil
    refute reply.resp_body =~ "private-"
    assert_received {:provider, {:audit, ^options}}
    assert_received {:journal, "audit.intent", %{operation: "listAuditHistory"}}

    assert_received {:journal, "audit.outcome",
                     %{operation: "listAuditHistory", result: :success}}

    refute_received {:provider, {:audit, _}}
  end

  test "backup list and metadata are viewer-readable, bounded and strictly projected" do
    next_id = String.duplicate("b", 32)
    options = %{limit: 1, cursor: nil}
    set({:backups, options}, {:ok, %{items: [@backup], next_cursor: @backup_id}})
    reply = request(:get, "/v1/backups?limit=1")
    assert reply.status == 200
    page = JSON.decode!(reply.resp_body)
    assert page["items"] == [JSON.decode!(JSON.encode!(@backup))]
    assert page["next_cursor"] == @backup_id
    assert_received {:provider, {:backups, ^options}}

    set(
      {:backups, %{limit: 1, cursor: @backup_id}},
      {:ok, %{items: [%{@backup | backup_id: next_id}], next_cursor: nil}}
    )

    continuation =
      request(:get, "/v1/backups?" <> URI.encode_query(limit: 1, cursor: @backup_id))

    assert continuation.status == 200

    assert JSON.decode!(continuation.resp_body)["items"] |> hd() |> Map.fetch!("backup_id") ==
             next_id

    set({:backup_metadata, @backup_id}, {:ok, Map.put(@backup, :private_path, "/private/path")})
    metadata = request(:get, "/v1/backups/" <> @backup_id)
    assert metadata.status == 200
    assert JSON.decode!(metadata.resp_body) == JSON.decode!(JSON.encode!(@backup))
    refute metadata.resp_body =~ "private_path"
    assert_received {:provider, {:backup_metadata, @backup_id}}

    set({:backup_metadata, @backup_id}, {:error, :not_found})
    assert request(:get, "/v1/backups/" <> @backup_id).status == 404
    assert request(:get, "/v1/backups/%2E%2E%2Fsecret").status == 400
  end

  test "backup mutations require administrator, version preconditions and audited F11 outcomes" do
    backup = %{
      path: "/private/path",
      backup_id: @backup_id,
      generation: 5,
      created_at: "2026-11-18T04:10:20Z"
    }

    set(:create_backup, {:ok, backup})

    for role <- [:viewer, :operator] do
      assert request(:post, "/v1/backups", role).status == 403
      refute_received {:provider, :create_backup}
    end

    set(:create_backup, {:error, :unavailable})
    failed_create = request(:post, "/v1/backups", :administrator)
    assert failed_create.status == 503
    assert_received {:provider, :create_backup}
    assert_received {:journal, "audit.outcome", %{operation: "createBackup", result: :failed}}

    set(:create_backup, {:ok, backup})
    created = request(:post, "/v1/backups", :administrator)
    assert created.status == 201
    created_body = JSON.decode!(created.resp_body)
    assert created_body["backup"] == JSON.decode!(JSON.encode!(@backup))
    refute created.resp_body =~ "private/path"
    assert_received {:provider, :create_backup}
    assert_received {:journal, "audit.intent", %{operation: "createBackup"}}
    assert_received {:journal, "audit.outcome", %{operation: "createBackup", result: :success}}

    for role <- [:viewer, :operator] do
      assert request(:post, "/v1/backups/" <> @backup_id <> "/restore", role, version: 5).status ==
               403

      refute_received {:provider, {:restore_backup, _, _}}
    end

    assert request(:post, "/v1/backups/" <> @backup_id <> "/restore", :administrator).status ==
             428

    refute_received {:provider, {:restore_backup, _, _}}
    set({:restore_backup, @backup_id, 5}, {:ok, %{backup_id: @backup_id}})

    restored =
      request(:post, "/v1/backups/" <> @backup_id <> "/restore", :administrator, version: 5)

    assert restored.status == 200
    result = JSON.decode!(restored.resp_body)
    assert result["backup_id"] == @backup_id
    assert result["outcome"] == "completed"
    assert result["restart_required"]
    assert is_binary(result["operation_id"])
    assert_received {:provider, {:restore_backup, @backup_id, 5}}
    assert_received {:journal, "audit.intent", %{operation: "restoreBackup", version: 5}}
    assert_received {:journal, "audit.outcome", %{operation: "restoreBackup", result: :success}}

    set({:restore_backup, @backup_id, 5}, {:error, :node_running})

    incompatible =
      request(:post, "/v1/backups/" <> @backup_id <> "/restore", :administrator, version: 5)

    assert incompatible.status == 409
    assert JSON.decode!(incompatible.resp_body)["code"] == "incompatible_state"
  end

  test "audit provider failure and failed admission never appear as an empty successful page" do
    set({:audit, %{limit: 50, timeout: 5000}}, {:error, :audit_failure})
    reply = request(:get, "/v1/audit", :administrator)
    assert reply.status == 503
    assert JSON.decode!(reply.resp_body)["code"] == "audit_unavailable"
    assert_received {:provider, {:audit, _}}
    stop_supervised!(:opendsc_audit)
    assert request(:get, "/v1/audit", :administrator).status == 503
    refute_received {:provider, {:audit, _}}
  end

  test "audit query budget honors cold settings and native failure does not expose diagnostics" do
    options = %{limit: 1, timeout: 7500}
    set({:audit, options}, {:ok, %{items: [], next_cursor: :null}})
    reply = request(:get, "/v1/audit?limit=1", :administrator, settings: [core_timeout_ms: 7500])
    assert reply.status == 200
    assert_received {:provider, {:audit, ^options}}

    for event <- [
          %{@event | role: "private-role"},
          %{@event | result: "private-result"},
          %{@event | configuration_version: false},
          %{@event | event_id: String.duplicate("x", 129)}
        ] do
      set({:audit, %{limit: 50, timeout: 5000}}, {:ok, %{items: [event], next_cursor: :null}})
      reply = request(:get, "/v1/audit", :administrator)
      assert reply.status == 500
      refute reply.resp_body =~ "private-"
    end
  end

  property "malformed native audit timestamps fail without exposing their bytes" do
    check all(bytes <- binary(max_length: 128), max_runs: 100) do
      event = %{@event | timestamp: "invalid-" <> bytes}
      set({:audit, %{limit: 50, timeout: 5000}}, {:ok, %{items: [event], next_cursor: :null}})
      assert request(:get, "/v1/audit", :administrator).status == 500
    end
  end

  property "invalid audit page framing is rejected before the journal query" do
    check all(bytes <- binary(max_length: 128), max_runs: 100) do
      path = "/v1/audit?unexpected=" <> URI.encode_www_form(Base.url_encode64(bytes))
      assert request(:get, path, :administrator).status == 400
    end

    assert request(:get, "/v1/audit?limit=101", :administrator).status == 400
    assert request(:get, "/v1/audit?cursor=x&cursor=y", :administrator).status == 400
    refute_received {:provider, {:audit, _}}
  end
end
