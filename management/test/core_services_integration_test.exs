defmodule OpenDSC.Management.CoreServicesIntegrationTest do
  use ExUnit.Case, async: false
  import Plug.Conn
  import Plug.Test
  import OpenDSC.Management.TestCertificates, only: [certificate: 5]

  alias OpenDSC.Management.{CLI, Core, Router}

  @moduletag timeout: 180_000
  @curve {:namedCurve, {1, 2, 840, 10_045, 3, 1, 7}}

  test "management can load both catalogue owners and generated dictionaries" do
    assert {:module, :opendsc_app} = Code.ensure_loaded(:opendsc_app)
    assert {:module, :opendsc_diameter_events} = Code.ensure_loaded(:opendsc_diameter_events)
    assert {:module, :opendsc_s6a_r19} = Code.ensure_loaded(:opendsc_s6a_r19)
    assert Application.load(:opendsc) in [:ok, {:error, {:already_loaded, :opendsc}}]

    assert Application.load(:opendsc_diameter) in [
             :ok,
             {:error, {:already_loaded, :opendsc_diameter}}
           ]
  end

  test "management runtime loads platform logging and uses the registered catalogue" do
    assert {:module, :necto_log_catalogue} = Code.ensure_loaded(:necto_log_catalogue)
    path = :necto_log_catalogue |> :code.which() |> List.to_string() |> Path.expand()
    assert String.starts_with?(path, Path.expand(Mix.Project.build_path()) <> "/lib/necto_core/")
    assert %{event: "node.ready", service: :opendsc} = :opendsc_log.event("node.ready", %{})
    assert :ok = Core.Erlang.emit_event("node.ready", %{})
  end

  defmodule PeerTransport do
    use GenServer

    def start_link(observer),
      do: GenServer.start_link(__MODULE__, observer, name: :opendsc_service)

    def init(observer), do: {:ok, observer}

    def handle_call({:add_peer, %{id: id}, _, _, _}, _, observer) do
      send(observer, {:peer_added, id})
      {:reply, {:ok, make_ref()}, observer}
    end

    def handle_call({:remove_peer, id, _}, _, observer) do
      send(observer, {:peer_removed, id})
      {:reply, {:ok, []}, observer}
    end

    def handle_call(:peer_connections, _, observer), do: {:reply, {:ok, %{}}, observer}
  end

  setup context do
    directory =
      Path.join(
        System.tmp_dir!(),
        "f15-core-" <> Base.encode16(:crypto.strong_rand_bytes(16), case: :lower)
      )

    File.mkdir!(directory)
    File.chmod!(directory, 0o700)
    on_exit(fn -> File.rm_rf!(directory) end)

    release = Path.join(directory, "release")
    File.mkdir!(release)

    {:ok, _} = Application.ensure_all_started(:ssl)
    {:ok, _} = Application.ensure_all_started(:bandit)
    {:ok, _} = Application.ensure_all_started(:sasl)

    alarm_config = %{alarm_history_limit: 100, alarm_peers: [<<"peer-1">>], alarm_realms: []}

    alarm_config =
      if context[:durable_alarm_history] do
        Map.merge(alarm_config, %{
          alarm_history_disk_limit: 100,
          alarm_history_path: String.to_charlist(Path.join(directory, "alarm-history")),
          alarm_history_release_root: String.to_charlist(release)
        })
      else
        alarm_config
      end

    alarm_store =
      start_supervised!(%{
        id: :opendsc_alarm_store,
        start: {:opendsc_alarm_store, :start_link, [alarm_config]},
        restart: :temporary
      })

    :ok =
      :gen_event.add_handler(
        :alarm_handler,
        :opendsc_alarm_handler,
        {:mirror, alarm_store}
      )

    start_supervised!(%{
      id: :opendsc_alarm,
      start: {:opendsc_alarm, :start_link, []},
      restart: :temporary
    })

    root = :public_key.pkix_test_root_cert(~c"OpenDSC core integration CA", key: @curve)
    today = Date.utc_today()
    files = certificate(directory, "management", root, Date.add(today, -1), Date.add(today, 30))
    ca_file = Path.join(directory, "ca.pem")
    File.write!(ca_file, :public_key.pem_encode([{:Certificate, root.cert, :not_encrypted}]))
    on_exit(fn -> File.rm(ca_file) end)

    state = Path.join(directory, "state")
    backup_directory = Path.join(directory, "backups")
    capture_directory = Path.join(directory, "captures")
    File.mkdir!(state)
    File.mkdir!(backup_directory)
    File.mkdir!(capture_directory)
    File.chmod!(state, 0o700)
    File.chmod!(backup_directory, 0o700)
    File.chmod!(capture_directory, 0o700)

    primary = Path.join(directory, "diameter.json")
    bootstrap_file = Path.join(directory, "sys.config")
    key_file = Path.join(directory, "backup.key")
    File.write!(bootstrap_file, <<"managed integration bootstrap">>)
    File.chmod!(bootstrap_file, 0o600)
    File.write!(key_file, :crypto.strong_rand_bytes(32))
    File.chmod!(key_file, 0o600)

    admin_token = Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
    operator_token = Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)

    seeded_user = fn user_id, role, token ->
      %{
        user_id: user_id,
        role: role,
        enabled: true,
        tokens: [
          %{
            token_id: user_id <> "-seed",
            token_digest: Base.encode16(:crypto.hash(:sha256, token), case: :lower),
            created_at: 1
          }
        ]
      }
    end

    document = %{
      schema_version: 1,
      peers: [],
      routes: [],
      backends: [],
      partners: [],
      roles: [],
      management_users: [
        seeded_user.("admin", "administrator", admin_token),
        seeded_user.("operator", "operator", operator_token)
      ],
      sctp_parameter_sets: %{}
    }

    File.write!(primary, JSON.encode!(document))
    File.chmod!(primary, 0o600)

    {:ok, bootstrap} =
      :opendsc_config.bootstrap(%{
        origin_host: "opendsc.example.net",
        origin_realm: "example.net",
        diameter_file: String.to_charlist(primary),
        config_state_dir: String.to_charlist(state),
        backup_directory: String.to_charlist(backup_directory),
        backup_key_file: String.to_charlist(key_file),
        backup_bootstrap_file: String.to_charlist(bootstrap_file),
        capture_directory: String.to_charlist(capture_directory),
        capture_storage_quota_bytes: 1_048_576
      })

    {:ok, store} =
      :opendsc_config_store.prepare(%{
        diameter_file: String.to_charlist(primary),
        config_state_dir: String.to_charlist(state),
        release_root: String.to_charlist(release)
      })

    start_supervised!(%{
      id: :opendsc_config,
      start: {:opendsc_config, :start_link, [%{bootstrap: bootstrap, store: store}]},
      restart: :temporary
    })

    :ok = :opendsc_config.commit_boot()
    {:ok, _} = :opendsc_config.confirm_start()
    {:ok, admin} = :opendsc_config.authenticate(admin_token)
    {:ok, %{role: :operator}} = :opendsc_config.authenticate(operator_token)

    observer = self()
    failed_audit_outcome = context[:failed_audit_outcome]

    start_supervised!(%{
      id: :opendsc_audit,
      restart: :temporary,
      start:
        {:opendsc_audit, :start_link,
         [
           %{
             write: fn name, fields, _ ->
               observed = Map.put(fields, :observed_at_us, System.monotonic_time(:microsecond))
               send(observer, {:audit_write, name, observed})

               if name == "audit.outcome" and fields.operation == failed_audit_outcome do
                 {:error, :audit_failure}
               else
                 :ok
               end
             end,
             recover: fn _ -> {:ok, []} end,
             sequence: OpenDSC.Management.TestServices.audit_sequence()
           }
         ]}
    })

    on_exit(fn ->
      if Process.whereis(:opendsc_config) do
        :gen_server.stop(:opendsc_config)
      end

      if Process.whereis(:opendsc_alarm) do
        for %{key: {type, object}} <- :opendsc_alarm.active() do
          :ok = :opendsc_alarm.clear(type, object)
        end

        assert :opendsc_alarm.active() == []
        :gen_server.stop(:opendsc_alarm)
      end

      if :opendsc_alarm_handler in :gen_event.which_handlers(:alarm_handler) do
        :gen_event.delete_handler(:alarm_handler, :opendsc_alarm_handler, [])
      end
    end)

    options =
      Keyword.merge(files,
        scheme: :https,
        plug: {Router, provider: Core.Erlang},
        ip: {127, 0, 0, 1},
        port: 0,
        startup_log: false
      )

    listener = start_supervised!({Bandit, options})
    {:ok, {_, port}} = ThousandIsland.listener_info(listener)

    {:ok,
     %{
       admin: admin,
       admin_token: admin_token,
       operator_token: operator_token,
       current_version: 1,
       base_url: "https://localhost:#{port}",
       ca_file: ca_file,
       backup_directory: backup_directory,
       directory: directory
     }}
  end

  test "protected seed authenticates both roles without runtime provisioning", %{
    admin: admin,
    admin_token: admin_token,
    operator_token: operator_token,
    current_version: version
  } do
    assert %{user_id: "admin", role: :administrator} = admin

    assert {:ok, %{user_id: "operator", role: :operator}} =
             :opendsc_config.authenticate(operator_token)

    assert {:ok, %{version: ^version, provisioned: true}} =
             :opendsc_config.management_status()

    refute inspect(:opendsc_config.management_status()) =~ admin_token
  end

  test "configuration REST mutation uses one core audit transaction", %{
    admin_token: admin_token,
    current_version: version
  } do
    response = rest(:patch, "/v1/configuration", %{"routes" => []}, admin_token, version)
    assert response.status == 200

    assert %{"version" => updated, "operation_id" => operation_id} =
             JSON.decode!(response.resp_body)

    assert updated > version

    assert_received {:audit_write, "audit.intent",
                     %{
                       operation_id: ^operation_id,
                       operation: "patchConfiguration",
                       actor_id: "admin",
                       actor_role: :administrator,
                       version: ^version,
                       target: target,
                       source: source,
                       sequence: intent_sequence
                     } = intent}

    assert target not in [nil, :null]
    assert source not in [nil, :null]
    assert is_integer(intent_sequence) and intent_sequence > 0

    assert_received {:audit_write, "audit.outcome",
                     %{
                       operation_id: ^operation_id,
                       operation: "patchConfiguration",
                       version: ^updated,
                       result: :success,
                       sequence: outcome_sequence
                     } = outcome}

    assert outcome_sequence == intent_sequence + 1
    refute inspect({intent, outcome}) =~ admin_token
    refute_received {:audit_write, "audit.intent", %{operation: "patchConfiguration"}}
    refute_received {:audit_write, "audit.outcome", %{operation: "patchConfiguration"}}
  end

  test "configuration REST mutation fails closed when audit is unavailable", %{
    admin_token: admin_token,
    current_version: version,
    directory: directory
  } do
    {:ok, before_snapshot} = :opendsc_config.snapshot()
    primary = Path.join(directory, "diameter.json")
    before_primary = File.read!(primary)
    :ok = GenServer.stop(:opendsc_audit)

    response = rest(:patch, "/v1/configuration", %{"routes" => []}, admin_token, version)

    assert response.status == 503
    assert JSON.decode!(response.resp_body)["code"] == "audit_unavailable"
    assert {:ok, ^before_snapshot} = :opendsc_config.snapshot()
    assert File.read!(primary) == before_primary
  end

  test "F10 rollback and the HTTPS CLI observe the same versioned core state", %{
    admin_token: admin_token,
    current_version: version,
    base_url: base_url,
    ca_file: ca_file
  } do
    changed = rest(:patch, "/v1/configuration", %{"routes" => []}, admin_token, version)
    assert changed.status == 200
    changed_version = JSON.decode!(changed.resp_body)["version"]
    assert changed_version > version

    {0, rollback} =
      cli_json(
        cli(
          [~w(config rollback #{version})],
          admin_token,
          base_url,
          ca_file,
          expected_version: changed_version
        )
      )

    assert rollback["version"] > changed_version
    assert rollback["persisted"] == true

    rest_rollback =
      rest(
        :post,
        "/v1/configuration/rollback",
        %{"version" => version},
        admin_token,
        rollback["version"]
      )

    assert rest_rollback.status == 200
    rest_rollback_result = JSON.decode!(rest_rollback.resp_body)
    assert rest_rollback_result["version"] > rollback["version"]
    assert rest_rollback_result["persisted"] == true
    assert_received {:audit_write, "audit.intent", %{operation: "rollbackConfiguration"}}
    assert_received {:audit_write, "audit.outcome", %{result: :success}}

    {0, versions} =
      cli_json(cli([~w(config versions)], admin_token, base_url, ca_file))

    assert versions["active_version"] == rest_rollback_result["version"]
    assert Enum.any?(versions["items"], & &1["active"])
  end

  for interface <- [:native, :rest, :cli] do
    @tag rollback_interface: interface
    test "#{interface} enforces and persists credential-role rollback from the same F10 state",
         %{
           rollback_interface: interface,
           admin_token: admin_token,
           operator_token: operator_token,
           current_version: initial
         } = context do
      assert {:ok, %{version: target, token: subject_token}} =
               audited_update(
                 admin_token,
                 initial,
                 {:create_token, "rollback-subject", :operator}
               )

      assert {:ok, %{version: current}} =
               audited_update(admin_token, target, {:set_role, "rollback-subject", :viewer})

      assert {:ok, %{role: :viewer}} = :opendsc_config.authenticate(subject_token)
      assert {:ok, %{generation: ^current} = before_rollback} = :opendsc_config.backup_snapshot()

      assert {:stale, ^current, stale_id} =
               rollback(interface, admin_token, target, target, context)

      assert {:ok, ^before_rollback} = :opendsc_config.backup_snapshot()

      if interface != :native do
        assert_versioned_audit(
          "rollbackConfiguration",
          stale_id,
          "admin",
          :administrator,
          target,
          current,
          :failed
        )
      end

      for {role, id, token} <- [
            {:viewer, "rollback-subject", subject_token},
            {:operator, "operator", operator_token}
          ] do
        assert {:denied, operation_id} = rollback(interface, token, current, target, context)
        assert {:ok, ^before_rollback} = :opendsc_config.backup_snapshot()
        assert {:ok, %{role: :viewer}} = :opendsc_config.authenticate(subject_token)

        if interface != :native do
          assert_versioned_audit(
            "rollbackConfiguration",
            operation_id,
            id,
            role,
            current,
            current,
            :denied
          )
        end
      end

      assert {:applied, version, operation_id} =
               rollback(interface, admin_token, current, target, context)

      assert version == current + 1
      assert {:ok, %{role: :operator}} = :opendsc_config.authenticate(subject_token)
      assert {:ok, %{generation: ^version, primary: primary}} = :opendsc_config.backup_snapshot()

      assert %{"role" => "operator"} =
               primary
               |> JSON.decode!()
               |> Map.fetch!("management_users")
               |> Enum.find(&(&1["user_id"] == "rollback-subject"))

      if interface != :native do
        assert_versioned_audit(
          "rollbackConfiguration",
          operation_id,
          "admin",
          :administrator,
          current,
          version,
          :success
        )
      end
    end
  end

  for interface <- [:native, :rest, :cli] do
    @tag route_interface: interface
    test "#{interface} enforces and persists route replacement from the same F10 state",
         %{route_interface: interface, admin_token: admin_token, current_version: initial} =
           context do
      assert {:ok, %{token: viewer_token, version: viewer_version}} =
               audited_update(admin_token, initial, {:create_token, "route-viewer", :viewer})

      start_supervised!(%{id: :opendsc_registry, start: {:opendsc_registry, :start_link, []}})
      start_supervised!({PeerTransport, self()})

      peer = %{
        "id" => "route-peer",
        "diameter_host" => "route-peer.example.net",
        "diameter_realm" => "example.net",
        "direction" => "outbound",
        "address" => "127.0.0.2",
        "local_address" => "127.0.0.1",
        "local_port" => 0,
        "port" => 3868
      }

      assert {:ok, %{version: version}} =
               audited_update(
                 admin_token,
                 viewer_version,
                 {:replace, %{"peers" => [peer]}}
               )

      fields = %{"routes" => [%{"realm" => "home.example.net", "peer_id" => "route-peer"}]}
      assert {:ok, %{generation: ^version} = before_change} = :opendsc_config.backup_snapshot()

      for {role, actor, token} <- [
            {:viewer, "route-viewer", viewer_token},
            {:operator, "operator", context.operator_token}
          ] do
        assert {:denied, id} = replace_routes(interface, token, version, fields, context)
        assert {:ok, ^before_change} = :opendsc_config.backup_snapshot()

        if interface != :native do
          assert_versioned_audit("patchConfiguration", id, actor, role, version, version, :denied)
        end
      end

      assert {:applied, changed_version, id} =
               replace_routes(interface, context.admin_token, version, fields, context)

      assert changed_version == version + 1

      assert {:ok, %{generation: ^changed_version, primary: primary}} =
               :opendsc_config.backup_snapshot()

      assert [%{"realm" => "home.example.net"}] = JSON.decode!(primary)["routes"]

      if interface != :native do
        assert_versioned_audit(
          "patchConfiguration",
          id,
          "admin",
          :administrator,
          version,
          changed_version,
          :success
        )
      end

      assert {:ok, exported} = :opendsc_config.export(changed_version)
      response = rest(:get, "/v1/routes", viewer_token)
      assert response.status == 200
      assert get_resp_header(response, "etag") == []
      body = JSON.decode!(response.resp_body)
      assert body["version"] == changed_version
      assert body["items"] == JSON.decode!(exported)["routes"]

      assert {0, ^body} =
               cli_json(cli(~w(routes show), viewer_token, context.base_url, context.ca_file))

      assert {:ok, changed_snapshot} = :opendsc_config.backup_snapshot()
      assert {:denied, id} = rollback(interface, viewer_token, changed_version, version, context)
      assert {:ok, ^changed_snapshot} = :opendsc_config.backup_snapshot()

      if interface != :native do
        assert_versioned_audit(
          "rollbackConfiguration",
          id,
          "route-viewer",
          :viewer,
          changed_version,
          changed_version,
          :denied
        )
      end

      assert {:applied, rolled_back, id} =
               rollback(interface, context.operator_token, changed_version, version, context)

      assert rolled_back == changed_version + 1

      assert {:ok, %{generation: ^rolled_back, primary: restored}} =
               :opendsc_config.backup_snapshot()

      assert JSON.decode!(restored)["routes"] == []

      if interface != :native do
        assert_versioned_audit(
          "rollbackConfiguration",
          id,
          "operator",
          :operator,
          changed_version,
          rolled_back,
          :success
        )
      end
    end
  end

  @tag durable_alarm_history: true
  test "available resource reads agree with native state for each permitted role", %{
    admin_token: admin_token,
    operator_token: operator_token,
    current_version: initial_version,
    base_url: base_url,
    ca_file: ca_file
  } do
    {:ok, %{token: viewer_token}} =
      audited_update(admin_token, initial_version, {:create_token, "read-viewer", :viewer})

    start_supervised!(%{id: :opendsc_lifecycle, start: {:opendsc_lifecycle, :start_link, []}})
    start_supervised!(%{id: :opendsc_registry, start: {:opendsc_registry, :start_link, []}})
    start_supervised!({PeerTransport, self()})

    :ok = :opendsc_lifecycle.mark_ready()
    assert {:ok, %{phase: :ready, liveness: :alive, readiness: :ready}} = :opendsc.status()
    assert {:ok, %{items: [], version: version}} = :opendsc.peers()
    assert {:ok, current} = :opendsc_config.export(version)
    current = JSON.decode!(current)
    assert {:ok, historical} = :opendsc_config.export(initial_version)
    historical = JSON.decode!(historical)
    assert {:ok, %{versions: versions}} = :opendsc_config.history()
    assert {:ok, %{users: users}} = :opendsc_config.management_users()
    assert [] = :opendsc_alarm.active()

    assert {:ok, %{items: []}} =
             await_alarm_history(%{from: 0, until: 9_223_372_036_854_775_807, limit: 10})

    viewer_reads = [
      {:get, "/v1/health/live", ~w(health live)},
      {:get, "/v1/health/ready", ~w(health ready)},
      {:get, "/v1/peers", ~w(peers list)},
      {:get, "/v1/routes", ~w(routes show)},
      {:get, "/v1/policies/screening/partners", ~w(partners list)},
      {:get, "/v1/policies/screening/roles", ~w(roles list)},
      {:get, "/v1/policies/topology-hiding", ~w(topology show)},
      {:get, "/v1/backend-bindings", ~w(backends show)},
      {:get, "/v1/configuration/versions", ~w(config versions)},
      {:get, "/v1/configuration/versions/#{initial_version}",
       ["config", "view", Integer.to_string(initial_version)]},
      {:get, "/v1/alarms/active", ~w(alarms active)},
      {:get, "/v1/alarms/history?from=0&until=9223372036854775807",
       ~w(alarms history --from 0 --until 9223372036854775807)},
      {:get, "/v1/backups", ~w(backup list)}
    ]

    administrator_only_reads = [
      {:get, "/v1/users", ~w(users list)},
      {:get, "/v1/keys", ~w(keys list)}
    ]

    backup_created = rest(:post, "/v1/backups", nil, admin_token)
    assert backup_created.status == 201
    backup_id = JSON.decode!(backup_created.resp_body)["backup"]["backup_id"]
    assert {:ok, %{items: [%{backup_id: ^backup_id}]}} = :opendsc_backup.list(%{})

    assert {:ok, %{configuration_version: ^version, verified: true}} =
             :opendsc_backup.metadata(backup_id)

    viewer_reads =
      viewer_reads ++ [{:get, "/v1/backups/#{backup_id}", ["backup", "view", backup_id]}]

    administrator_reads = viewer_reads ++ administrator_only_reads

    for {role, token, reads} <- [
          {:viewer, viewer_token, viewer_reads},
          {:operator, operator_token, viewer_reads},
          {:administrator, admin_token, administrator_reads}
        ],
        {method, path, command} <- reads do
      rest_response = rest(method, path, token)
      {cli_exit, cli_response} = cli_json(cli(command, token, base_url, ca_file))
      rest_body = JSON.decode!(rest_response.resp_body)

      if command == ~w(keys list) do
        assert rest_response.status == 503
        assert rest_body["code"] == "unsupported_capability"
        assert cli_exit == 1
        assert cli_response["status"] == 503
        assert cli_response["code"] == "unsupported_capability"
      else
        assert rest_response.status == 200,
               "#{role} #{Enum.join(command, " ")} returned #{inspect(rest_body)}"

        assert cli_exit == 0
        assert cli_response == rest_body, "#{role} #{command} response differs"

        case command do
          ["health", _] ->
            assert %{"phase" => "ready", "liveness" => "alive", "readiness" => "ready"} =
                     rest_body

          ~w(peers list) ->
            assert %{"items" => [], "version" => ^version} = rest_body

          ~w(routes show) ->
            assert rest_body["items"] == current["routes"]
            assert rest_body["version"] == version
            assert rest_body["next_cursor"] == nil
            assert rest_body["default_route"] == current["default_route"]

          ~w(partners list) ->
            assert rest_body["items"] == current["partners"]
            assert rest_body["version"] == version

          ~w(roles list) ->
            assert rest_body["items"] == current["roles"]
            assert rest_body["version"] == version

          ~w(topology show) ->
            assert rest_body == Map.drop(current["topology_hiding"], ["partners"])

          ~w(backends show) ->
            assert rest_body == %{
                     "version" => version,
                     "items" => current["backends"],
                     "next_cursor" => nil
                   }

          ~w(config versions) ->
            assert rest_body["active_version"] == version

            assert Enum.map(rest_body["items"], & &1["version"]) ==
                     Enum.map(versions, & &1.version)

          ["config", "view", _] ->
            assert rest_body["version"] == initial_version

            assert rest_body["configuration"] ==
                     Map.take(historical, ~w(schema_version peers routes default_route partners
                                            roles backends sctp_parameter_sets))

          ["alarms", _ | _] ->
            assert rest_body["items"] == []

          ~w(users list) ->
            assert rest_body["version"] == version

            assert Enum.map(rest_body["items"], &{&1["user_id"], &1["role"], &1["enabled"]}) ==
                     Enum.map(users, &{&1.user_id, Atom.to_string(&1.role), &1.enabled})

            for _ <- 1..2 do
              assert_versioned_audit(
                "listManagementUsers",
                :from_intent,
                "admin",
                :administrator,
                :null,
                version,
                :success
              )
            end

          ~w(backup list) ->
            assert [%{"backup_id" => ^backup_id}] = rest_body["items"]

          ["backup", "view", ^backup_id] ->
            assert %{
                     "backup_id" => ^backup_id,
                     "configuration_version" => ^version,
                     "verified" => true
                   } = rest_body
        end
      end
    end

    restricted_reads = [
      {"/v1/audit", ~w(audit history), "listAuditHistory"},
      {"/v1/users", ~w(users list), "listManagementUsers"},
      {"/v1/keys", ~w(keys list), "listKeyMetadata"}
    ]

    for {role, actor, token} <- [
          {:viewer, "read-viewer", viewer_token},
          {:operator, "operator", operator_token}
        ],
        {path, command, operation} <- restricted_reads do
      rest_response = rest(:get, path, token)
      {cli_exit, cli_response} = cli_json(cli(command, token, base_url, ca_file))

      assert rest_response.status == 403, "#{role} #{command} was not denied by REST"

      assert %{"code" => "authorization_denied", "operation_id" => rest_id} =
               JSON.decode!(rest_response.resp_body)

      assert cli_exit == 1, "#{role} #{command} CLI exit code differs"

      assert %{"status" => 403, "code" => "authorization_denied", "operation_id" => cli_id} =
               cli_response

      for id <- [rest_id, cli_id] do
        assert_versioned_audit(operation, id, actor, role, :null, :null, :denied)
      end
    end
  end

  test "peer mutation denials match across F10, REST and HTTPS CLI without changing state", %{
    admin_token: admin_token,
    operator_token: operator_token,
    current_version: initial_version,
    base_url: base_url,
    ca_file: ca_file
  } do
    {:ok, %{token: viewer_token, version: version}} =
      audited_update(admin_token, initial_version, {:create_token, "peer-viewer", :viewer})

    start_supervised!(%{id: :opendsc_registry, start: {:opendsc_registry, :start_link, []}})
    start_supervised!({PeerTransport, self()})

    peer = %{
      "id" => "denied-peer",
      "diameter_host" => "peer.example.net",
      "diameter_realm" => "example.net",
      "direction" => "outbound",
      "address" => "127.0.0.2",
      "local_address" => "127.0.0.1",
      "local_port" => 0,
      "port" => 3868,
      "enabled" => true
    }

    existing = %{peer | "enabled" => false}
    new_peer = %{peer | "id" => "denied-add", "diameter_host" => "denied-add.example.net"}

    assert {:ok, %{version: version}} =
             audited_update(admin_token, version, {:replace, %{"peers" => [existing]}})

    assert {:ok, %{generation: ^version, primary: primary} = snapshot} =
             :opendsc_config.backup_snapshot()

    configured_peers = JSON.decode!(primary)["peers"]
    assert [%{"id" => "denied-peer", "enabled" => false}] = configured_peers

    cases = [
      {:post, "/v1/peers", ~w(peers create), "createPeerConfiguration",
       new_peer |> Map.delete("enabled") |> Map.put("administrative_state", "enabled"),
       {:audit, :create_peer_configuration, {:create_peer, "denied-add", new_peer}}},
      {:delete, "/v1/peers/denied-peer", ~w(peers remove denied-peer), "removePeer", nil,
       {:replace, %{"peers" => []}}},
      {:patch, "/v1/peers/denied-peer/status", ~w(peers enable denied-peer),
       "setPeerAdministrativeState", %{"administrative_state" => "enabled"},
       {:set_peer_enabled, "denied-peer", true}}
    ]

    for {role, token, actor_id} <- [
          {:viewer, viewer_token, "peer-viewer"},
          {:operator, operator_token, "operator"}
        ],
        {method, path, command, operation, body, native_operation} <- cases do
      assert {:error, :authorization_denied} =
               audited_update(token, version, native_operation)

      assert {:ok, ^snapshot} = :opendsc_config.backup_snapshot()

      rest_response = rest(method, path, body, token, version)

      assert rest_response.status == 403
      assert JSON.decode!(rest_response.resp_body)["code"] == "authorization_denied"
      assert {:ok, ^snapshot} = :opendsc_config.backup_snapshot()

      input =
        if operation == "createPeerConfiguration" do
          {:ok, input} = StringIO.open(JSON.encode!(body))
          input
        else
          :stdio
        end

      cli_result =
        try do
          cli_json(
            cli([command], token, base_url, ca_file,
              expected_version: version,
              input: input
            )
          )
        after
          if operation == "createPeerConfiguration", do: StringIO.close(input)
        end

      assert {1, %{"code" => "authorization_denied", "status" => 403}} = cli_result
      assert {:ok, ^snapshot} = :opendsc_config.backup_snapshot()

      for _ <- 1..2 do
        assert_received {:audit_write, "audit.intent",
                         %{
                           operation: ^operation,
                           actor_id: ^actor_id,
                           actor_role: ^role,
                           version: ^version,
                           operation_id: operation_id
                         }}

        assert_received {:audit_write, "audit.outcome",
                         %{operation_id: ^operation_id, result: :denied}}
      end
    end

    refute_received {:peer_added, _}
    refute_received {:peer_removed, _}
  end

  test "real F10 peer mutations can be chained across REST and HTTPS CLI", %{
    admin_token: admin_token,
    current_version: initial_version,
    base_url: base_url,
    ca_file: ca_file
  } do
    {:ok, %{token: viewer_token}} =
      audited_update(admin_token, initial_version, {:create_token, "peer-reader", :viewer})

    {:ok, %{versions: versions}} = :opendsc_config.history()
    initial_version = Enum.find(versions, & &1.active).version

    start_supervised!(%{
      id: :opendsc_registry,
      start: {:opendsc_registry, :start_link, []},
      restart: :temporary
    })

    start_supervised!({PeerTransport, self()})

    rest_peer = %{
      "id" => "rest-peer-#{System.unique_integer([:positive])}",
      "diameter_host" => "peer.example.net",
      "diameter_realm" => "example.net",
      "direction" => "outbound",
      "address" => "127.0.0.2",
      "local_address" => "127.0.0.1",
      "local_port" => 0,
      "port" => 3868,
      "administrative_state" => "disabled"
    }

    rest_peer_id = rest_peer["id"]

    rest_add =
      rest(
        :post,
        "/v1/peers",
        rest_peer,
        admin_token,
        initial_version
      )

    assert rest_add.status == 201
    rest_add_result = JSON.decode!(rest_add.resp_body)
    assert rest_add_result["outcome"] == "applied"
    assert rest_add_result["persisted"]
    created_version = rest_add_result["version"]
    refute_received {:peer_added, ^rest_peer_id}
    assert_received {:audit_write, "audit.intent", %{operation: "createPeerConfiguration"}}

    assert_received {:audit_write, "audit.outcome",
                     %{result: :success, version: ^created_version}}

    activated =
      rest(
        :patch,
        "/v1/peers/#{rest_peer_id}/status",
        %{"administrative_state" => "enabled"},
        admin_token,
        created_version
      )

    assert activated.status == 200
    assert_received {:peer_added, ^rest_peer_id}
    rest_version = JSON.decode!(activated.resp_body)["version"]

    assert {:ok, rest_bytes} = :opendsc_config.export(rest_version)
    assert [%{"id" => id}] = JSON.decode!(rest_bytes)["peers"]
    assert id == rest_peer_id

    rest_peers = rest(:get, "/v1/peers", viewer_token)
    assert rest_peers.status == 200

    assert [
             %{
               "id" => ^rest_peer_id,
               "administrative_state" => "enabled"
             }
           ] = JSON.decode!(rest_peers.resp_body)["items"]

    {0, cli_peers} = cli_json(cli([~w(peers list)], viewer_token, base_url, ca_file))
    assert cli_peers == JSON.decode!(rest_peers.resp_body)

    {0, cli_disabled} =
      cli_json(
        cli(
          [~w(peers disable #{rest_peer_id})],
          admin_token,
          base_url,
          ca_file,
          expected_version: rest_version
        )
      )

    assert cli_disabled["outcome"] == "applied"
    assert cli_disabled["persisted"]
    cli_disabled_version = cli_disabled["version"]
    assert_received {:peer_removed, ^rest_peer_id}
    assert_received {:audit_write, "audit.intent", %{operation: "setPeerAdministrativeState"}}

    assert_received {:audit_write, "audit.outcome",
                     %{result: :success, version: ^cli_disabled_version}}

    assert {:ok, disabled_bytes} = :opendsc_config.export(cli_disabled_version)
    assert [%{"enabled" => false}] = JSON.decode!(disabled_bytes)["peers"]

    disabled_rest = rest(:get, "/v1/peers", viewer_token)
    assert disabled_rest.status == 200

    assert [
             %{
               "id" => ^rest_peer_id,
               "administrative_state" => "disabled"
             }
           ] = JSON.decode!(disabled_rest.resp_body)["items"]

    {0, disabled_cli} = cli_json(cli([~w(peers list)], viewer_token, base_url, ca_file))
    assert disabled_cli == JSON.decode!(disabled_rest.resp_body)

    rest_enable =
      rest(
        :patch,
        "/v1/peers/#{rest_peer_id}/status",
        %{"administrative_state" => "enabled"},
        admin_token,
        cli_disabled_version
      )

    assert rest_enable.status == 200
    rest_enable_result = JSON.decode!(rest_enable.resp_body)
    assert rest_enable_result["outcome"] == "applied"
    assert rest_enable_result["persisted"]
    rest_enabled_version = rest_enable_result["version"]
    assert_received {:peer_added, ^rest_peer_id}
    assert_received {:audit_write, "audit.intent", %{operation: "setPeerAdministrativeState"}}

    assert_received {:audit_write, "audit.outcome",
                     %{result: :success, version: ^rest_enabled_version}}

    enabled_rest = rest(:get, "/v1/peers", viewer_token)
    assert enabled_rest.status == 200

    assert [
             %{
               "id" => ^rest_peer_id,
               "administrative_state" => "enabled"
             }
           ] = JSON.decode!(enabled_rest.resp_body)["items"]

    {0, enabled_cli} = cli_json(cli([~w(peers list)], viewer_token, base_url, ca_file))
    assert enabled_cli == JSON.decode!(enabled_rest.resp_body)

    disabled_before_remove =
      rest(
        :patch,
        "/v1/peers/#{rest_peer_id}/status",
        %{"administrative_state" => "disabled"},
        admin_token,
        rest_enabled_version
      )

    assert disabled_before_remove.status == 200
    rest_disabled_version = JSON.decode!(disabled_before_remove.resp_body)["version"]

    {0, cli_remove} =
      cli_json(
        cli(
          [~w(peers remove #{rest_peer_id})],
          admin_token,
          base_url,
          ca_file,
          expected_version: rest_disabled_version
        )
      )

    assert cli_remove["outcome"] == "applied"
    assert cli_remove["persisted"]
    cli_remove_version = cli_remove["version"]
    assert_received {:peer_removed, ^rest_peer_id}
    assert_received {:audit_write, "audit.intent", %{operation: "removePeer"}}

    assert_received {:audit_write, "audit.outcome",
                     %{result: :success, version: ^cli_remove_version}}

    cli_peer = %{rest_peer | "id" => "cli-peer-#{System.unique_integer([:positive])}"}
    cli_peer_id = cli_peer["id"]
    {:ok, cli_input} = StringIO.open(JSON.encode!(cli_peer))

    cli_add =
      try do
        cli_json(
          cli(
            [~w(peers create)],
            admin_token,
            base_url,
            ca_file,
            expected_version: cli_remove_version,
            input: cli_input
          )
        )
      after
        StringIO.close(cli_input)
      end

    assert {0, cli_add_result} = cli_add
    assert cli_add_result["outcome"] == "applied"
    assert cli_add_result["persisted"]
    cli_created_version = cli_add_result["version"]
    refute_received {:peer_added, ^cli_peer_id}
    assert_received {:audit_write, "audit.intent", %{operation: "createPeerConfiguration"}}

    assert_received {:audit_write, "audit.outcome",
                     %{result: :success, version: ^cli_created_version}}

    {0, cli_activated} =
      cli_json(
        cli([~w(peers enable #{cli_peer_id})], admin_token, base_url, ca_file,
          expected_version: cli_created_version
        )
      )

    cli_add_version = cli_activated["version"]
    assert_received {:peer_added, ^cli_peer_id}

    rest_disable =
      rest(
        :patch,
        "/v1/peers/#{cli_peer_id}/status",
        %{"administrative_state" => "disabled"},
        admin_token,
        cli_add_version
      )

    assert rest_disable.status == 200
    rest_disabled = JSON.decode!(rest_disable.resp_body)

    assert Map.take(rest_disabled, ~w(outcome persisted)) ==
             Map.take(cli_disabled, ~w(outcome persisted))

    rest_disabled_version = rest_disabled["version"]
    assert_received {:peer_removed, ^cli_peer_id}
    assert_received {:audit_write, "audit.intent", %{operation: "setPeerAdministrativeState"}}

    assert_received {:audit_write, "audit.outcome",
                     %{result: :success, version: ^rest_disabled_version}}

    assert {:ok, disabled_bytes} = :opendsc_config.export(rest_disabled_version)
    assert [%{"id" => ^cli_peer_id, "enabled" => false}] = JSON.decode!(disabled_bytes)["peers"]

    {0, cli_enabled} =
      cli_json(
        cli(
          [~w(peers enable #{cli_peer_id})],
          admin_token,
          base_url,
          ca_file,
          expected_version: rest_disabled_version
        )
      )

    assert Map.take(cli_enabled, ~w(outcome persisted)) ==
             Map.take(rest_enable_result, ~w(outcome persisted))

    cli_enabled_version = cli_enabled["version"]
    assert_received {:peer_added, ^cli_peer_id}
    assert_received {:audit_write, "audit.intent", %{operation: "setPeerAdministrativeState"}}

    assert_received {:audit_write, "audit.outcome",
                     %{result: :success, version: ^cli_enabled_version}}

    assert {:ok, enabled_bytes} = :opendsc_config.export(cli_enabled_version)
    assert [%{"id" => ^cli_peer_id, "enabled" => true}] = JSON.decode!(enabled_bytes)["peers"]

    {0, cli_disabled_before_remove} =
      cli_json(
        cli([~w(peers disable #{cli_peer_id})], admin_token, base_url, ca_file,
          expected_version: cli_enabled_version
        )
      )

    rest_remove =
      rest(
        :delete,
        "/v1/peers/#{cli_peer_id}",
        nil,
        admin_token,
        cli_disabled_before_remove["version"]
      )

    assert rest_remove.status == 200
    rest_remove_result = JSON.decode!(rest_remove.resp_body)
    assert rest_remove_result["outcome"] == "applied"
    assert rest_remove_result["persisted"]
    assert_received {:peer_removed, ^cli_peer_id}
    assert_received {:audit_write, "audit.intent", %{operation: "removePeer"}}
    assert_received {:audit_write, "audit.outcome", %{result: :success}}

    {:ok, final_bytes} = :opendsc_config.export(rest_remove_result["version"])
    assert JSON.decode!(final_bytes)["peers"] == []
  end

  for interface <- [:native, :rest, :cli] do
    @tag peer_interface: interface
    test "#{interface} persists the peer lifecycle from the same F10 state",
         %{peer_interface: interface, current_version: initial} = context do
      start_supervised!(%{id: :opendsc_registry, start: {:opendsc_registry, :start_link, []}})
      start_supervised!({PeerTransport, self()})

      assert {:ok, %{token: viewer, version: version}} =
               audited_update(
                 context.admin_token,
                 initial,
                 {:create_token, "peer-viewer", :viewer}
               )

      peer_id = "reset-peer"

      peer = %{
        "id" => peer_id,
        "diameter_host" => "reset-peer.example.net",
        "diameter_realm" => "example.net",
        "direction" => "outbound",
        "address" => "127.0.0.2",
        "local_address" => "127.0.0.1",
        "local_port" => 0,
        "port" => 3868,
        "enabled" => false
      }

      state_path = "/v1/peers/#{peer_id}/status"
      public_peer = peer |> Map.delete("enabled") |> Map.put("administrative_state", "disabled")

      steps = [
        {"createPeerConfiguration",
         {:audit, :create_peer_configuration, {:create_peer, peer_id, peer}},
         {:post, "/v1/peers", public_peer}, ~w(peers create), public_peer, :none, false},
        {"setPeerAdministrativeState", {:set_peer_enabled, peer_id, true},
         {:patch, state_path, %{"administrative_state" => "enabled"}},
         ~w(peers enable #{peer_id}), nil, :peer_added, true},
        {"setPeerAdministrativeState", {:set_peer_enabled, peer_id, false},
         {:patch, state_path, %{"administrative_state" => "disabled"}},
         ~w(peers disable #{peer_id}), nil, :peer_removed, false},
        {"removePeer", {:audit, :remove_peer, {:remove_peer, peer_id}},
         {:delete, "/v1/peers/#{peer_id}", nil}, ~w(peers remove #{peer_id}), nil, :peer_removed,
         nil}
      ]

      Enum.reduce(steps, version, fn {operation, native, request, command, input, event, enabled},
                                     previous ->
        assert {:applied, changed, id} =
                 apply_versioned_change(
                   interface,
                   previous,
                   native,
                   request,
                   command,
                   input,
                   context
                 )

        assert changed == previous + 1

        if event == :none do
          refute_received {:peer_added, ^peer_id}
        else
          assert_received {^event, ^peer_id}
        end

        assert {:ok, %{generation: ^changed, primary: primary}} =
                 :opendsc_config.backup_snapshot()

        if interface != :native do
          assert_versioned_audit(
            operation,
            id,
            "admin",
            :administrator,
            previous,
            changed,
            :success
          )
        end

        assert {:ok, %{version: ^changed, items: peers}} = :opendsc.peers()
        response = rest(:get, "/v1/peers", viewer)
        assert response.status == 200
        body = JSON.decode!(response.resp_body)
        assert body["version"] == changed

        assert {0, ^body} =
                 cli_json(cli(~w(peers list), viewer, context.base_url, context.ca_file))

        case enabled do
          nil ->
            assert JSON.decode!(primary)["peers"] == []
            assert peers == []
            assert body["items"] == []

          enabled ->
            assert [%{"id" => ^peer_id, "enabled" => ^enabled}] = JSON.decode!(primary)["peers"]
            state = if enabled, do: "enabled", else: "disabled"

            assert [%{"id" => ^peer_id, "administrative_state" => ^state}] =
                     body["items"]

            assert length(peers) == 1
        end

        changed
      end)
    end
  end

  defp apply_versioned_change(:native, version, operation, _, _, _, context) do
    native_versioned_result(audited_update(context.admin_token, version, operation))
  end

  defp apply_versioned_change(:rest, version, _, {method, path, body}, _, _, context) do
    response = rest(method, path, body, context.admin_token, version)
    versioned_response(response.status, JSON.decode!(response.resp_body))
  end

  defp apply_versioned_change(:cli, version, _, _, command, body, context) do
    input =
      if body do
        {:ok, input} = StringIO.open(JSON.encode!(body))
        input
      else
        :stdio
      end

    try do
      cli(command, context.admin_token, context.base_url, context.ca_file,
        expected_version: version,
        input: input
      )
      |> cli_versioned_response()
    after
      if body, do: StringIO.close(input)
    end
  end

  for interface <- [:native, :rest, :cli] do
    @tag credential_interface: interface
    test "#{interface} denies viewer and operator credential mutations from the same F10 state",
         %{credential_interface: interface, admin_token: admin_token, current_version: initial} =
           context do
      assert {:ok, %{version: version, token: viewer, token_id: viewer_id}} =
               audited_update(
                 admin_token,
                 initial,
                 {:create_token, "credential-viewer", :viewer}
               )

      assert {:ok, %{generation: ^version} = snapshot} = :opendsc_config.backup_snapshot()

      operations = [
        {"createToken", {:create_token, "denied-user", :viewer},
         {:post, "/v1/tokens", %{"user_id" => "denied-user", "role" => "viewer"}},
         ~w(tokens create denied-user viewer)},
        {"rotateToken", {:rotate_token, viewer_id},
         {:post, "/v1/tokens/#{viewer_id}/rotate", nil}, ~w(tokens rotate #{viewer_id})},
        {"changeUserRole", {:set_role, "credential-viewer", :administrator},
         {:put, "/v1/users/credential-viewer", %{"role" => "administrator"}},
         ~w(users set-role credential-viewer administrator)},
        {"revokeToken", {:revoke_token, viewer_id}, {:delete, "/v1/tokens/#{viewer_id}", nil},
         ~w(tokens revoke #{viewer_id})}
      ]

      for {role, user, token} <- [
            {:viewer, "credential-viewer", viewer},
            {:operator, "operator", context.operator_token}
          ],
          {operation, native, {method, path, body}, command} <- operations do
        outcome =
          case interface do
            :native ->
              native_versioned_result(audited_update(token, version, native))

            :rest ->
              response = rest(method, path, body, token, version)
              versioned_response(response.status, JSON.decode!(response.resp_body))

            :cli ->
              output = Path.join(context.directory, "#{role}-#{operation}.token")

              result =
                cli(command, token, context.base_url, context.ca_file,
                  expected_version: version,
                  token_output: if(operation in ["createToken", "rotateToken"], do: output)
                )
                |> cli_versioned_response()

              refute File.exists?(output)
              result
          end

        assert {:denied, id} = outcome
        assert {:ok, ^snapshot} = :opendsc_config.backup_snapshot()

        assert {:ok, %{role: :viewer, token_id: ^viewer_id}} =
                 :opendsc_config.authenticate(viewer)

        if interface != :native do
          assert_versioned_audit(operation, id, user, role, version, version, :denied)
        end
      end
    end
  end

  for interface <- [:native, :rest, :cli] do
    @tag credential_interface: interface
    test "#{interface} persists credential lifecycle from the same F10 state",
         %{credential_interface: interface, current_version: initial} = context do
      user = "credential-subject"

      assert %{version: created, token: old, token_id: old_id} =
               apply_credential_change(
                 interface,
                 initial,
                 "createToken",
                 {:create_token, user, :viewer},
                 {:post, "/v1/tokens", %{"user_id" => user, "role" => "viewer"}},
                 ~w(tokens create #{user} viewer),
                 context
               )

      assert {:ok, %{role: :viewer, user_id: ^user, token_id: ^old_id}} =
               :opendsc_config.authenticate(old)

      assert %{version: rotated, token: replacement, token_id: new_id} =
               apply_credential_change(
                 interface,
                 created,
                 "rotateToken",
                 {:rotate_token, old_id},
                 {:post, "/v1/tokens/#{old_id}/rotate", nil},
                 ~w(tokens rotate #{old_id}),
                 context
               )

      refute new_id == old_id
      assert {:error, :authentication_failed} = :opendsc_config.authenticate(old)

      assert {:ok, %{role: :viewer, token_id: ^new_id}} =
               :opendsc_config.authenticate(replacement)

      assert %{version: promoted} =
               apply_credential_change(
                 interface,
                 rotated,
                 "changeUserRole",
                 {:set_role, user, :operator},
                 {:put, "/v1/users/#{user}", %{"role" => "operator"}},
                 ~w(users set-role #{user} operator),
                 context
               )

      assert {:ok, %{role: :operator, user_id: ^user, token_id: ^new_id}} =
               :opendsc_config.authenticate(replacement)

      assert %{version: revoked} =
               apply_credential_change(
                 interface,
                 promoted,
                 "revokeToken",
                 {:revoke_token, new_id},
                 {:delete, "/v1/tokens/#{new_id}", nil},
                 ~w(tokens revoke #{new_id}),
                 context
               )

      assert {:error, :authentication_failed} = :opendsc_config.authenticate(replacement)
      assert {:ok, %{generation: ^revoked, primary: primary}} = :opendsc_config.backup_snapshot()

      assert %{"role" => "operator"} =
               Enum.find(JSON.decode!(primary)["management_users"], &(&1["user_id"] == user))
    end
  end

  defp apply_credential_change(interface, version, operation, native, request, command, context) do
    issues_token = operation in ["createToken", "rotateToken"]

    result =
      case interface do
        :native ->
          assert {:ok, %{outcome: :applied, persisted: true} = result} =
                   audited_update(context.admin_token, version, native)

          result

        :rest ->
          {method, path, body} = request
          response = rest(method, path, body, context.admin_token, version)
          assert response.status == if(issues_token, do: 201, else: 200)
          credential_response(JSON.decode!(response.resp_body))

        :cli ->
          output = if issues_token, do: Path.join(context.directory, "#{operation}.token")

          assert {0, body} =
                   cli_json(
                     cli(command, context.admin_token, context.base_url, context.ca_file,
                       expected_version: version,
                       token_output: output
                     )
                   )

          refute Map.has_key?(body, "token")
          response = credential_response(body)

          if issues_token do
            assert Bitwise.band(File.stat!(output).mode, 0o777) == 0o600
            %{response | token: String.trim_trailing(File.read!(output))}
          else
            response
          end
      end

    assert result.version == version + 1
    assert {:ok, %{generation: generation}} = :opendsc_config.backup_snapshot()
    assert generation == result.version

    if interface != :native do
      assert_versioned_audit(
        operation,
        result.operation_id,
        "admin",
        :administrator,
        version,
        generation,
        :success
      )
    end

    result
  end

  defp credential_response(
         %{
           "outcome" => "applied",
           "persisted" => true,
           "version" => version,
           "operation_id" => id
         } = body
       ) do
    %{version: version, operation_id: id, token: body["token"], token_id: body["token_id"]}
  end

  for interface <- [:native, :rest, :cli] do
    @tag credential_interface: interface, failed_audit_outcome: "createToken"
    test "#{interface} retains one F10 issuance when audit outcome sync fails",
         %{credential_interface: interface, current_version: initial} = context do
      user = "uncertain-issuance"
      active_version = initial + 1

      case interface do
        :native ->
          assert {:error, %{reason: :uncertain, operation_id: operation_id}} =
                   audited_update(
                     context.admin_token,
                     initial,
                     {:create_token, user, :viewer}
                   )

          assert_versioned_audit(
            "createToken",
            operation_id,
            "admin",
            :administrator,
            initial,
            active_version,
            :success
          )

        :rest ->
          response =
            rest(
              :post,
              "/v1/tokens",
              %{"user_id" => user, "role" => "viewer"},
              context.admin_token,
              initial
            )

          assert response.status == 504
          assert_uncertain_issuance(JSON.decode!(response.resp_body), initial, active_version)

        :cli ->
          output = Path.join(context.directory, "uncertain.token")

          assert {3, problem} =
                   cli_json(
                     cli(
                       ~w(tokens create #{user} viewer),
                       context.admin_token,
                       context.base_url,
                       context.ca_file,
                       expected_version: initial,
                       token_output: output
                     )
                   )

          assert_uncertain_issuance(problem, initial, active_version)
          refute File.exists?(output)
      end

      assert {:ok, %{generation: ^active_version, primary: primary}} =
               :opendsc_config.backup_snapshot()

      assert [%{"role" => "viewer"}] =
               Enum.filter(JSON.decode!(primary)["management_users"], &(&1["user_id"] == user))
    end
  end

  defp assert_uncertain_issuance(problem, initial, active_version) do
    assert %{
             "status" => 504,
             "code" => "operation_uncertain",
             "outcome" => "uncertain",
             "operation_id" => id
           } = problem

    refute Map.has_key?(problem, "token")
    refute Map.has_key?(problem, "token_id")

    assert_versioned_audit(
      "createToken",
      id,
      "admin",
      :administrator,
      initial,
      active_version,
      :success
    )
  end

  test "real F10 credential lifecycle has REST and HTTPS CLI parity", %{
    admin_token: admin_token,
    current_version: initial_version,
    base_url: base_url,
    ca_file: ca_file,
    directory: directory
  } do
    rest_created =
      rest(
        :post,
        "/v1/tokens",
        %{"user_id" => "rest-viewer", "role" => "viewer"},
        admin_token,
        initial_version
      )

    assert rest_created.status == 201
    rest_credential = JSON.decode!(rest_created.resp_body)

    assert %{
             "token" => rest_secret,
             "token_id" => rest_token_id,
             "version" => rest_version,
             "persisted" => true,
             "outcome" => "applied"
           } = rest_credential

    assert {:ok, %{role: :viewer, user_id: "rest-viewer"}} =
             :opendsc_config.authenticate(rest_secret)

    assert_received {:audit_write, "audit.intent", %{operation: "createToken"}}
    assert_received {:audit_write, "audit.outcome", %{result: :success, version: ^rest_version}}

    denied_rest =
      rest(
        :post,
        "/v1/tokens",
        %{"user_id" => "denied-rest", "role" => "viewer"},
        rest_secret,
        rest_version
      )

    assert denied_rest.status == 403
    assert_received {:audit_write, "audit.intent", %{operation: "createToken", result: :pending}}
    assert_received {:audit_write, "audit.outcome", %{result: :denied}}
    {:ok, %{versions: after_rest_denial}} = :opendsc_config.history()
    assert Enum.find(after_rest_denial, & &1.active).version == rest_version

    cli_token_path = Path.join(directory, "cli-token")

    {0, cli_created} =
      cli_json(
        cli(
          [~w(tokens create cli-operator operator)],
          admin_token,
          base_url,
          ca_file,
          expected_version: rest_version,
          token_output: cli_token_path
        )
      )

    refute Map.has_key?(cli_created, "token")
    assert cli_created["user_id"] == "cli-operator"
    cli_token_id = cli_created["token_id"]
    cli_version = cli_created["version"]
    cli_secret = cli_token_path |> File.read!() |> String.trim_trailing()
    assert Bitwise.band(File.stat!(cli_token_path).mode, 0o777) == 0o600

    assert {:ok, %{role: :operator, user_id: "cli-operator"}} =
             :opendsc_config.authenticate(cli_secret)

    assert_received {:audit_write, "audit.intent", %{operation: "createToken"}}
    assert_received {:audit_write, "audit.outcome", %{result: :success, version: ^cli_version}}

    denied_cli_path = Path.join(directory, "denied-token")

    assert {1, %{"code" => "authorization_denied", "status" => 403}} =
             cli_json(
               cli(
                 [~w(tokens create denied-cli viewer)],
                 rest_secret,
                 base_url,
                 ca_file,
                 expected_version: cli_version,
                 token_output: denied_cli_path
               )
             )

    refute File.exists?(denied_cli_path)
    assert_received {:audit_write, "audit.intent", %{operation: "createToken", result: :pending}}
    assert_received {:audit_write, "audit.outcome", %{result: :denied}}
    {:ok, %{versions: after_cli_denial}} = :opendsc_config.history()
    assert Enum.find(after_cli_denial, & &1.active).version == cli_version

    rest_rotated =
      rest(
        :post,
        "/v1/tokens/" <> rest_token_id <> "/rotate",
        nil,
        admin_token,
        cli_version
      )

    assert rest_rotated.status == 201
    rest_replacement = JSON.decode!(rest_rotated.resp_body)
    rest_secret = rest_replacement["token"]
    rest_token_id = rest_replacement["token_id"]
    rest_rotate_version = rest_replacement["version"]

    assert :opendsc_config.authenticate(rest_credential["token"]) ==
             {:error, :authentication_failed}

    assert {:ok, %{role: :viewer, user_id: "rest-viewer"}} =
             :opendsc_config.authenticate(rest_secret)

    assert_received {:audit_write, "audit.intent", %{operation: "rotateToken"}}
    assert_received {:audit_write, "audit.outcome", %{result: :success}}

    rotated_cli_token_path = Path.join(directory, "cli-token-rotated")

    {0, cli_rotated} =
      cli_json(
        cli(
          [~w(tokens rotate #{cli_token_id})],
          admin_token,
          base_url,
          ca_file,
          expected_version: rest_rotate_version,
          token_output: rotated_cli_token_path
        )
      )

    refute Map.has_key?(cli_rotated, "token")
    cli_token_id = cli_rotated["token_id"]
    cli_rotate_version = cli_rotated["version"]
    cli_secret = rotated_cli_token_path |> File.read!() |> String.trim_trailing()
    assert Bitwise.band(File.stat!(rotated_cli_token_path).mode, 0o777) == 0o600

    assert :opendsc_config.authenticate(cli_token_path |> File.read!() |> String.trim_trailing()) ==
             {:error, :authentication_failed}

    assert {:ok, %{role: :operator, user_id: "cli-operator"}} =
             :opendsc_config.authenticate(cli_secret)

    assert_received {:audit_write, "audit.intent", %{operation: "rotateToken"}}
    assert_received {:audit_write, "audit.outcome", %{result: :success}}

    rest_role =
      rest(
        :put,
        "/v1/users/rest-viewer",
        %{"role" => "operator"},
        admin_token,
        cli_rotate_version
      )

    assert rest_role.status == 200
    rest_role_version = JSON.decode!(rest_role.resp_body)["version"]

    assert {:ok, %{role: :operator, user_id: "rest-viewer"}} =
             :opendsc_config.authenticate(rest_secret)

    assert_received {:audit_write, "audit.intent", %{operation: "changeUserRole"}}
    assert_received {:audit_write, "audit.outcome", %{result: :success}}

    {0, cli_role} =
      cli_json(
        cli(
          [~w(users set-role cli-operator viewer)],
          admin_token,
          base_url,
          ca_file,
          expected_version: rest_role_version
        )
      )

    cli_role_version = cli_role["version"]

    assert {:ok, %{role: :viewer, user_id: "cli-operator"}} =
             :opendsc_config.authenticate(cli_secret)

    assert_received {:audit_write, "audit.intent", %{operation: "changeUserRole"}}
    assert_received {:audit_write, "audit.outcome", %{result: :success}}

    rest_revoked =
      rest(
        :delete,
        "/v1/tokens/" <> rest_token_id,
        nil,
        admin_token,
        cli_role_version
      )

    assert rest_revoked.status == 200
    rest_revoke_version = JSON.decode!(rest_revoked.resp_body)["version"]
    assert :opendsc_config.authenticate(rest_secret) == {:error, :authentication_failed}
    assert_received {:audit_write, "audit.intent", %{operation: "revokeToken"}}
    assert_received {:audit_write, "audit.outcome", %{result: :success}}

    {0, _cli_revoked} =
      cli_json(
        cli(
          [~w(tokens revoke #{cli_token_id})],
          admin_token,
          base_url,
          ca_file,
          expected_version: rest_revoke_version
        )
      )

    assert :opendsc_config.authenticate(cli_secret) == {:error, :authentication_failed}
    assert_received {:audit_write, "audit.intent", %{operation: "revokeToken"}}
    assert_received {:audit_write, "audit.outcome", %{result: :success}}
  end

  @tag durable_alarm_history: true
  test "latest alarm pages and RFC3339 from-only continuation agree with durable native history",
       context do
    object = {:backend, "latest-history"}
    key = {:backend_failing, object}
    assert :ok = :opendsc_alarm.raise(:backend_failing, object, :major, %{})
    assert [%{key: ^key}] = :opendsc_alarm.active()
    assert :ok = :opendsc_alarm.ack(key, "admin")
    assert :ok = :opendsc_alarm.clear(:backend_failing, object)
    assert [] = :opendsc_alarm.active()

    assert {:ok, %{items: native}} = await_alarm_history(%{limit: 50})
    assert Enum.map(native, & &1.transition) == [:cleared, :acknowledged, :raised]
    reply = rest(:get, "/v1/alarms/history", context.admin_token)
    assert reply.status == 200
    body = JSON.decode!(reply.resp_body)
    assert Enum.map(body["items"], & &1["transition"]) == ["cleared", "acknowledged", "raised"]

    assert {0, ^body} =
             cli_json(
               cli(~w(alarms history), context.admin_token, context.base_url, context.ca_file)
             )

    first = rest(:get, "/v1/alarms/history?limit=2", context.admin_token)
    assert first.status == 200
    first = JSON.decode!(first.resp_body)
    assert Enum.map(first["items"], & &1["transition"]) == ["cleared", "acknowledged"]

    older =
      rest(
        :get,
        "/v1/alarms/history?" <> URI.encode_query(limit: 2, cursor: first["next_cursor"]),
        context.admin_token
      )

    assert older.status == 200
    assert Enum.map(JSON.decode!(older.resp_body)["items"], & &1["transition"]) == ["raised"]

    first =
      rest(:get, "/v1/alarms/history?from=1970-01-01T00:00:00Z&limit=1", context.admin_token)

    assert first.status == 200
    first = JSON.decode!(first.resp_body)
    assert Enum.map(first["items"], & &1["transition"]) == ["raised"]

    next =
      rest(
        :get,
        "/v1/alarms/history?" <>
          URI.encode_query(from: 0, limit: 1, cursor: first["next_cursor"]),
        context.admin_token
      )

    assert next.status == 200
    assert Enum.map(JSON.decode!(next.resp_body)["items"], & &1["transition"]) == ["acknowledged"]
  end

  for interface <- [:native, :rest, :cli],
      role <- [:viewer, :operator, :administrator],
      {interface, role} != {:native, :viewer} do
    @tag durable_alarm_history: true
    test "#{interface} alarm acknowledgement from equivalent state as #{role}", context do
      check_alarm_acknowledgement(unquote(interface), unquote(role), context)
    end
  end

  defp check_alarm_acknowledgement(interface, role, context) do
    %{current_version: initial_version} = context

    assert {:ok, %{token: viewer_token, version: version}} =
             audited_update(
               context.admin_token,
               initial_version,
               {:create_token, "alarm-viewer", :viewer}
             )

    {actor, token} =
      case role do
        :viewer -> {"alarm-viewer", viewer_token}
        :operator -> {"operator", context.operator_token}
        :administrator -> {"admin", context.admin_token}
      end

    object = {:backend, "f15-alarm-parity-#{System.unique_integer([:positive])}"}
    key = {:backend_failing, object}
    assert :ok = :opendsc_alarm.raise(:backend_failing, object, :major, %{})
    assert [%{key: ^key, acknowledged: false}] = :opendsc_alarm.active()

    response = rest(:get, "/v1/alarms/active", token)
    assert response.status == 200

    assert %{"items" => [%{"alarm_id" => id, "acknowledged" => false}]} =
             JSON.decode!(response.resp_body)

    {status, body} =
      case interface do
        :native ->
          # The trusted native API takes an operator identity, not a management role.
          assert :ok = :opendsc_alarm.ack(key, actor)
          {200, nil}

        :rest ->
          response = rest(:post, "/v1/alarms/#{id}/acknowledge", token)
          {response.status, JSON.decode!(response.resp_body)}

        :cli ->
          case cli_json(
                 cli(~w(alarms acknowledge -- #{id}), token, context.base_url, context.ca_file)
               ) do
            {0, body} -> {200, body}
            {1, %{"status" => status} = body} -> {status, body}
          end
      end

    if role == :viewer do
      assert {403, %{"code" => "authorization_denied"}} = {status, body}
      assert [%{key: ^key, acknowledged: false}] = :opendsc_alarm.active()
    else
      assert status == 200
      if interface != :native, do: assert(body["outcome"] == "completed")
      assert [%{key: ^key, acknowledged: true, operator: ^actor}] = :opendsc_alarm.active()
    end

    if interface != :native do
      assert %{"operation_id" => operation_id} = body
      result = if role == :viewer, do: :denied, else: :success

      assert_versioned_audit("acknowledgeAlarm", operation_id, actor, role, :null, :null, result)
    end

    expected = if role == :viewer, do: ["raised"], else: ["acknowledged", "raised"]
    query = %{from: 0, until: 9_223_372_036_854_775_807, limit: 10}
    assert {:ok, %{items: native_history}} = await_alarm_history(query)

    native_transitions =
      for %{alarm: %{key: ^key}, transition: transition} <- native_history,
          do: Atom.to_string(transition)

    assert Enum.sort(native_transitions) == expected

    history_path = "/v1/alarms/history?from=0&until=#{query.until}"
    history = rest(:get, history_path, token)
    assert history.status == 200
    history_body = JSON.decode!(history.resp_body)

    history_cli =
      cli(
        ~w(alarms history --from 0 --until #{query.until}),
        token,
        context.base_url,
        context.ca_file
      )

    assert {0, ^history_body} = cli_json(history_cli)

    transitions =
      for %{"alarm" => %{"alarm_id" => ^id}, "transition" => transition} <-
            history_body["items"],
          do: transition

    assert Enum.sort(transitions) == expected

    assert {:ok, %{versions: versions}} = :opendsc_config.history()
    assert Enum.find(versions, & &1.active).version == version
  end

  defp await_alarm_history(query, attempts \\ 100) do
    case :opendsc_alarm.history_query(query) do
      {:error, :history_unavailable} when attempts > 0 ->
        Process.sleep(10)
        await_alarm_history(query, attempts - 1)

      result ->
        result
    end
  end

  for interface <- [:native, :rest, :cli] do
    @tag screening_interface: interface
    test "#{interface} persists a nonempty screening change from the same F10 state",
         %{screening_interface: interface, current_version: initial} = context do
      start_supervised!(%{id: :opendsc_registry, start: {:opendsc_registry, :start_link, []}})
      start_supervised!({PeerTransport, self()})

      peer = %{
        "id" => "screening-peer",
        "diameter_host" => "screening-peer.example.net",
        "diameter_realm" => "example.net",
        "direction" => "outbound",
        "address" => "127.0.0.2",
        "local_address" => "127.0.0.1",
        "local_port" => 0,
        "port" => 3868
      }

      assert {:ok, %{version: version, persisted: true}} =
               audited_update(
                 context.admin_token,
                 initial,
                 {:replace, %{"peers" => [peer]}}
               )

      partner = %{
        "id" => "reset-partner",
        "peer_ids" => ["screening-peer"],
        "inbound_origin_realms" => ["example.net"],
        "outbound_destination_realms" => ["target.example.net"],
        "applications" => ["S6a"],
        "commands" => [%{"application_id" => "s6A", "command_code" => "ulr"}],
        "screening_mode" => "enforce",
        "on_reject" => %{"action" => "answer", "result_code" => 3003}
      }

      fields = %{"partners" => [partner], "roles" => []}
      path = "/v1/configuration"

      assert {:applied, changed, operation_id} =
               apply_versioned_change(
                 interface,
                 version,
                 {:replace, fields},
                 {:patch, path, fields},
                 ~w(config patch),
                 fields,
                 context
               )

      assert changed == version + 1
      assert {:ok, %{generation: ^changed, primary: primary}} = :opendsc_config.backup_snapshot()
      persisted = Map.take(JSON.decode!(primary), ~w(partners roles))

      assert %{
               "partners" => [
                 %{
                   "id" => "reset-partner",
                   "peer_ids" => ["screening-peer"],
                   "screening_mode" => "enforce",
                   "applications" => [16_777_251],
                   "commands" => [%{"application_id" => 16_777_251, "command_code" => 316}]
                 }
               ]
             } =
               persisted

      response = rest(:get, path, context.operator_token)
      assert response.status == 200
      assert get_resp_header(response, "etag") == [~s("#{changed}")]
      presented = JSON.decode!(response.resp_body)

      assert [
               %{
                 "applications" => ["s6a"],
                 "commands" => [%{"application_id" => "s6a", "command_code" => "ULR"}]
               }
             ] = presented["partners"]

      assert {0, ^presented} =
               cli_json(
                 cli(
                   ~w(config show),
                   context.operator_token,
                   context.base_url,
                   context.ca_file
                 )
               )

      if interface != :native do
        assert_versioned_audit(
          "patchConfiguration",
          operation_id,
          "admin",
          :administrator,
          version,
          changed,
          :success
        )
      end
    end
  end

  test "F10 screening and cold backend outcomes match native, REST and HTTPS CLI", %{
    admin_token: admin_token,
    operator_token: operator_token,
    current_version: boot_version,
    base_url: base_url,
    ca_file: ca_file
  } do
    assert {:ok, %{token: viewer, version: initial_version}} =
             audited_update(
               admin_token,
               boot_version,
               {:create_token, "policy-viewer", :viewer}
             )

    screening = %{"partners" => [], "roles" => []}
    rest_screening = rest(:patch, "/v1/configuration", screening, admin_token, initial_version)
    assert rest_screening.status == 200
    screening_version = JSON.decode!(rest_screening.resp_body)["version"]
    assert_received {:audit_write, "audit.intent", %{operation: "patchConfiguration"}}
    assert_received {:audit_write, "audit.outcome", %{result: :success}}

    {:ok, screening_input} = StringIO.open(JSON.encode!(screening))

    cli_screening =
      try do
        cli_json(
          cli(
            [~w(config patch)],
            admin_token,
            base_url,
            ca_file,
            expected_version: screening_version,
            input: screening_input
          )
        )
      after
        StringIO.close(screening_input)
      end

    assert {0, %{"outcome" => "applied", "persisted" => true, "version" => cli_version}} =
             cli_screening

    assert cli_version == screening_version + 1
    assert_received {:audit_write, "audit.intent", %{operation: "patchConfiguration"}}
    assert_received {:audit_write, "audit.outcome", %{result: :success}}

    assert {:ok, %{version: native_version, persisted: true}} =
             audited_update(admin_token, cli_version, {:replace, screening})

    assert native_version == cli_version + 1
    assert {:ok, %{generation: ^native_version} = snapshot} = :opendsc_config.backup_snapshot()

    assert {:error, {:version_conflict, ^native_version}} =
             audited_update(admin_token, initial_version, {:replace, screening})

    stale_rest =
      rest(
        :patch,
        "/v1/configuration",
        screening,
        admin_token,
        initial_version
      )

    assert stale_rest.status == 412

    assert %{
             "code" => "stale_configuration_version",
             "current_version" => ^native_version
           } = JSON.decode!(stale_rest.resp_body)

    {:ok, stale_input} = StringIO.open(JSON.encode!(screening))

    stale_cli =
      try do
        cli_json(
          cli(
            [~w(config patch)],
            admin_token,
            base_url,
            ca_file,
            expected_version: initial_version,
            input: stale_input
          )
        )
      after
        StringIO.close(stale_input)
      end

    assert {1,
            %{
              "code" => "stale_configuration_version",
              "status" => 412,
              "current_version" => ^native_version
            }} = stale_cli

    for _ <- 1..2 do
      assert_received {:audit_write, "audit.intent",
                       %{operation: "patchConfiguration", version: ^initial_version}}

      assert_received {:audit_write, "audit.outcome", %{result: :failed}}
    end

    invalid_screening = %{"partners" => false, "roles" => []}

    assert {:error, %{outcome: :rejected, version: ^native_version, reasons: [_ | _]}} =
             audited_update(admin_token, native_version, {:replace, invalid_screening})

    invalid_rest =
      rest(
        :patch,
        "/v1/configuration",
        invalid_screening,
        admin_token,
        native_version
      )

    assert invalid_rest.status == 422
    rest_problem = JSON.decode!(invalid_rest.resp_body)

    {:ok, invalid_input} = StringIO.open(JSON.encode!(invalid_screening))

    invalid_cli =
      try do
        cli_json(
          cli(
            [~w(config patch)],
            admin_token,
            base_url,
            ca_file,
            expected_version: native_version,
            input: invalid_input
          )
        )
      after
        StringIO.close(invalid_input)
      end

    assert {1, cli_problem} = invalid_cli
    assert cli_problem["status"] == invalid_rest.status
    assert cli_problem["code"] == rest_problem["code"]
    assert cli_problem["reasons"] == rest_problem["reasons"]

    for _ <- 1..2 do
      assert_received {:audit_write, "audit.intent",
                       %{operation: "patchConfiguration", version: ^native_version}}

      assert_received {:audit_write, "audit.outcome", %{result: :failed}}
    end

    assert Map.take(
             JSON.decode!(rest(:get, "/v1/configuration", admin_token).resp_body),
             ~w(partners roles)
           ) == screening

    assert {0, cli_screening_view} =
             cli_json(cli([~w(config show)], admin_token, base_url, ca_file))

    assert Map.take(cli_screening_view, ~w(partners roles)) == screening
    assert {:ok, ^snapshot} = :opendsc_config.backup_snapshot()

    backend = %{
      "id" => "hss",
      "module" => "opendsc_app",
      "local_identity" => "hss.example.net",
      "applications" => [16_777_251]
    }

    backends = %{"backends" => [backend]}

    assert {:error,
            %{
              outcome: :rejected,
              phase: :preparing,
              version: ^native_version,
              reasons: [%{reason: :cold_backend_change}]
            }} = audited_update(admin_token, native_version, {:replace, backends})

    rest_backend = rest(:put, "/v1/backend-bindings", backends, admin_token, native_version)

    assert rest_backend.status == 409
    assert JSON.decode!(rest_backend.resp_body)["code"] == "restart_required"
    assert_received {:audit_write, "audit.intent", %{operation: "replaceBackendBindings"}}
    assert_received {:audit_write, "audit.outcome", _}

    {:ok, backend_input} = StringIO.open(JSON.encode!(backends))

    cli_backend =
      try do
        cli_json(
          cli(
            [~w(backends replace)],
            admin_token,
            base_url,
            ca_file,
            expected_version: native_version,
            input: backend_input
          )
        )
      after
        StringIO.close(backend_input)
      end

    assert {1, %{"code" => "restart_required", "status" => 409}} = cli_backend
    assert_received {:audit_write, "audit.intent", %{operation: "replaceBackendBindings"}}
    assert_received {:audit_write, "audit.outcome", _}

    assert {:ok, ^snapshot} = :opendsc_config.backup_snapshot()

    assert JSON.decode!(rest(:get, "/v1/backend-bindings", admin_token).resp_body) == %{
             "version" => native_version,
             "items" => [],
             "next_cursor" => nil
           }

    assert {0, %{"version" => ^native_version, "items" => [], "next_cursor" => nil}} =
             cli_json(cli([~w(backends show)], admin_token, base_url, ca_file))

    for {role, user, token} <- [
          {:viewer, "policy-viewer", viewer},
          {:operator, "operator", operator_token}
        ],
        {operation, method, path, command, fields} <- [
          {"patchConfiguration", :patch, "/v1/configuration", ~w(config patch), screening},
          {"replaceBackendBindings", :put, "/v1/backend-bindings", ~w(backends replace), backends}
        ] do
      assert {:error, :authorization_denied} =
               audited_update(token, native_version, {:replace, fields})

      assert {:ok, ^snapshot} = :opendsc_config.backup_snapshot()

      response = rest(method, path, fields, token, native_version)

      assert {:denied, rest_id} =
               versioned_response(response.status, JSON.decode!(response.resp_body))

      assert {:ok, ^snapshot} = :opendsc_config.backup_snapshot()

      {:ok, input} = StringIO.open(JSON.encode!(fields))

      outcome =
        try do
          cli(command, token, base_url, ca_file, expected_version: native_version, input: input)
          |> cli_versioned_response()
        after
          StringIO.close(input)
        end

      assert {:denied, cli_id} = outcome
      assert {:ok, ^snapshot} = :opendsc_config.backup_snapshot()

      for id <- [rest_id, cli_id] do
        assert_versioned_audit(operation, id, user, role, native_version, native_version, :denied)
      end
    end
  end

  test "native, REST, and HTTPS CLI backups agree on metadata and offline-only restore",
       %{
         admin_token: admin_token,
         operator_token: operator_token,
         current_version: initial,
         base_url: base_url,
         ca_file: ca_file,
         backup_directory: backup_directory
       } do
    assert {:ok, %{token: viewer, version: version}} =
             audited_update(
               admin_token,
               initial,
               {:create_token, "backup-viewer", :viewer}
             )

    assert {:ok, %{backup_id: native_backup_id, generation: ^version}} =
             :opendsc_backup.create_managed()

    created = rest(:post, "/v1/backups", nil, admin_token)
    assert created.status == 201
    created_body = JSON.decode!(created.resp_body)
    backup_id = created_body["backup"]["backup_id"]

    assert_versioned_audit(
      "createBackup",
      created_body["operation_id"],
      "admin",
      :administrator,
      :null,
      :null,
      :success
    )

    assert Regex.match?(~r/\A[0-9a-f]{32}\z/, backup_id)
    assert File.regular?(Path.join(backup_directory, backup_id <> ".odsc"))

    {0, cli_created} = cli_json(cli([~w(backup create)], admin_token, base_url, ca_file))

    assert_versioned_audit(
      "createBackup",
      cli_created["operation_id"],
      "admin",
      :administrator,
      :null,
      :null,
      :success
    )

    cli_backup_id = cli_created["backup"]["backup_id"]
    assert Regex.match?(~r/\A[0-9a-f]{32}\z/, cli_backup_id)
    assert File.regular?(Path.join(backup_directory, cli_backup_id <> ".odsc"))

    {list_exit, list_result} = cli_json(cli([~w(backup list)], operator_token, base_url, ca_file))
    assert list_exit == 0, inspect(list_result)

    assert {:ok, %{items: native_items, next_cursor: :undefined}} =
             :opendsc_backup.list(%{})

    assert Enum.sort(Enum.map(native_items, & &1.backup_id)) ==
             Enum.sort([native_backup_id, backup_id, cli_backup_id])

    assert Enum.map(list_result["items"], & &1["backup_id"]) ==
             Enum.map(native_items, & &1.backup_id)

    rest_list = rest(:get, "/v1/backups", operator_token)
    assert rest_list.status == 200
    assert JSON.decode!(rest_list.resp_body) == list_result

    for id <- [native_backup_id, backup_id, cli_backup_id] do
      assert {:ok, %{backup_id: ^id, configuration_version: ^version, verified: true} = native} =
               :opendsc_backup.metadata(id)

      rest_view = rest(:get, "/v1/backups/#{id}", operator_token)
      assert rest_view.status == 200

      assert {0, viewed} =
               cli_json(cli([~w(backup view #{id})], operator_token, base_url, ca_file))

      assert JSON.decode!(rest_view.resp_body) == viewed
      assert viewed["backup_id"] == id
      assert viewed["configuration_version"] == version
      assert viewed["verified"] == native.verified
      assert {:ok, created_at, 0} = DateTime.from_iso8601(viewed["created_at"])
      assert {:ok, native_created_at, 0} = DateTime.from_iso8601(native.created_at)
      assert DateTime.compare(created_at, native_created_at) == :eq
    end

    assert {:ok, snapshot} = :opendsc_config.backup_snapshot()
    files = Enum.sort(File.ls!(backup_directory))

    for {role, user, token} <- [
          {:viewer, "backup-viewer", viewer},
          {:operator, "operator", operator_token}
        ],
        {operation, path, command, expected} <- [
          {"createBackup", "/v1/backups", ~w(backup create), nil},
          {"restoreBackup", "/v1/backups/#{backup_id}/restore", ~w(backup restore #{backup_id}),
           version}
        ] do
      response = rest(:post, path, nil, token, expected)
      assert response.status == 403

      assert %{"code" => "authorization_denied", "operation_id" => rest_id} =
               JSON.decode!(response.resp_body)

      assert {1, %{"status" => 403, "code" => "authorization_denied", "operation_id" => cli_id}} =
               cli_json(cli(command, token, base_url, ca_file, expected_version: expected))

      audit_version = expected || :null

      for id <- [rest_id, cli_id] do
        assert_versioned_audit(operation, id, user, role, audit_version, audit_version, :denied)
      end

      assert Enum.sort(File.ls!(backup_directory)) == files
      assert {:ok, ^snapshot} = :opendsc_config.backup_snapshot()
    end

    assert {:error, :node_running} = :opendsc_backup.restore_managed(backup_id, version)

    rest_restore = rest(:post, "/v1/backups/#{backup_id}/restore", nil, admin_token, version)

    {1, cli_restore_problem} =
      cli_json(
        cli(
          [~w(backup restore #{backup_id})],
          admin_token,
          base_url,
          ca_file,
          expected_version: version
        )
      )

    assert rest_restore.status == cli_restore_problem["status"]
    rest_problem = JSON.decode!(rest_restore.resp_body)
    assert rest_problem["code"] == "incompatible_state"
    assert cli_restore_problem["code"] == "incompatible_state"

    for id <- [rest_problem["operation_id"], cli_restore_problem["operation_id"]] do
      assert_versioned_audit(
        "restoreBackup",
        id,
        "admin",
        :administrator,
        version,
        version,
        :failed
      )
    end

    assert {:ok, ^snapshot} = :opendsc_config.backup_snapshot()
  end

  test "health and audit-provider failures remain explicit across all interfaces", %{
    admin_token: admin_token,
    base_url: base_url,
    ca_file: ca_file
  } do
    assert {:error, :not_started} = :opendsc.status()
    live = rest(:get, "/v1/health/live", admin_token)
    assert live.status == 503
    assert JSON.decode!(live.resp_body)["code"] == "core_unavailable"

    {1, health_problem} =
      cli_json(cli([~w(health live)], admin_token, base_url, ca_file))

    assert health_problem["code"] == "core_unavailable"

    :ok = GenServer.stop(:opendsc_audit)
    assert {:error, :audit_failure} = :opendsc.audit_history(%{})
    audit = rest(:get, "/v1/audit", admin_token)
    assert audit.status == 503
    assert JSON.decode!(audit.resp_body)["code"] == "audit_unavailable"

    {1, audit_problem} =
      cli_json(cli([~w(audit history)], admin_token, base_url, ca_file))

    assert audit_problem["code"] == "audit_unavailable"
  end

  test "absent F14 key capabilities match REST and HTTPS CLI outcomes by role", %{
    admin_token: admin_token,
    operator_token: operator_token,
    current_version: initial_version,
    base_url: base_url,
    ca_file: ca_file
  } do
    {:ok, %{token: viewer_token, version: version}} =
      audited_update(
        admin_token,
        initial_version,
        {:create_token, "capability-viewer", :viewer}
      )

    assert {:ok, %{generation: ^version} = snapshot} = :opendsc_config.backup_snapshot()

    cases = [
      {:get, "/v1/keys", ~w(keys list), "listKeyMetadata", [:administrator], nil, true},
      {:post, "/v1/keys/rotate", ~w(keys rotate), "rotateKey", [:administrator], version, true}
    ]

    for {method, path, command, operation, permitted, expected, audited?} <- cases,
        {role, user, token} <- [
          {:viewer, "capability-viewer", viewer_token},
          {:operator, "operator", operator_token},
          {:administrator, "admin", admin_token}
        ] do
      assert {:error, :unsupported} = OpenDSC.Management.Capabilities.provider(operation)

      {status, code, result} =
        if role in permitted,
          do: {503, "unsupported_capability", :failed},
          else: {403, "authorization_denied", :denied}

      rest_response = rest(method, path, nil, token, expected)
      rest_problem = JSON.decode!(rest_response.resp_body)
      assert rest_response.status == status
      assert %{"code" => ^code} = rest_problem
      assert {:ok, ^snapshot} = :opendsc_config.backup_snapshot()

      assert {1, %{"code" => ^code, "status" => ^status} = cli_problem} =
               cli_json(cli(command, token, base_url, ca_file, expected_version: expected))

      assert {:ok, ^snapshot} = :opendsc_config.backup_snapshot()

      if audited? do
        audit_version = expected || :null

        for id <- [rest_problem["operation_id"], cli_problem["operation_id"]] do
          assert_versioned_audit(operation, id, user, role, audit_version, audit_version, result)
        end
      else
        refute_received {:audit_write, _, %{operation: ^operation}}
      end
    end
  end

  for interface <- [:native, :rest, :cli] do
    @tag topology_interface: interface
    test "#{interface} configures F14 topology policy through F10 and the management interface",
         %{topology_interface: interface, current_version: initial} = context do
      start_supervised!(%{id: :opendsc_registry, start: {:opendsc_registry, :start_link, []}})
      start_supervised!({PeerTransport, self()})

      peer = %{
        "id" => "topology-peer",
        "diameter_host" => "topology-peer.example.net",
        "diameter_realm" => "example.net",
        "direction" => "outbound",
        "address" => "127.0.0.2",
        "local_address" => "127.0.0.1",
        "local_port" => 0,
        "port" => 3868
      }

      assert {:ok, %{version: version, persisted: true}} =
               audited_update(
                 context.admin_token,
                 initial,
                 {:replace, %{"peers" => [peer]}}
               )

      fields = %{
        "peer_id" => "topology-peer",
        "partner_facing_realm" => "partner.example.net",
        "max_host_retention_days" => 7,
        "applications" => %{
          "s6a" => %{"ingress" => false, "egress" => false, "commands" => ["ULR", "AIR"]}
        }
      }

      path = "/v1/policies/topology-hiding/peers"

      assert {:applied, changed, operation_id} =
               apply_versioned_change(
                 interface,
                 version,
                 {:audit, :add_topology_hiding_peer, {:add_topology_peer, fields}},
                 {:post, path, fields},
                 ~w(topology add),
                 fields,
                 context
               )

      assert changed == version + 1
      assert {:ok, %{generation: ^changed, primary: primary}} = :opendsc_config.backup_snapshot()

      assert get_in(
               JSON.decode!(primary),
               [
                 "topology_hiding",
                 "partners",
                 "topology-peer",
                 "applications",
                 "16777251",
                 "commands"
               ]
             ) == [316, 318]

      response = rest(:get, path <> "/topology-peer", context.operator_token)
      assert response.status == 200
      assert get_resp_header(response, "etag") == [~s("#{changed}")]
      assert JSON.decode!(response.resp_body) == fields

      assert {0, ^fields} =
               cli_json(
                 cli(
                   ~w(topology get topology-peer),
                   context.operator_token,
                   context.base_url,
                   context.ca_file
                 )
               )

      stale_rest =
        rest(
          :post,
          path,
          fields,
          context.admin_token,
          version
        )

      assert stale_rest.status == 412
      stale_problem = JSON.decode!(stale_rest.resp_body)
      assert stale_problem["code"] == "stale_configuration_version"

      {:ok, stale_input} = StringIO.open(JSON.encode!(fields))

      stale_cli =
        try do
          cli_json(
            cli(
              ~w(topology add),
              context.admin_token,
              context.base_url,
              context.ca_file,
              expected_version: version,
              input: stale_input
            )
          )
        after
          StringIO.close(stale_input)
        end

      assert {1,
              %{
                "status" => 412,
                "code" => "stale_configuration_version",
                "current_version" => ^changed
              }} = stale_cli

      invalid_fields = Map.put(fields, "max_host_retention_days", 30)

      invalid_rest =
        rest(:patch, path <> "/topology-peer", invalid_fields, context.admin_token, changed)

      assert invalid_rest.status == 422
      invalid_problem = JSON.decode!(invalid_rest.resp_body)
      assert invalid_problem["code"] == "invalid_input"

      {:ok, invalid_input} = StringIO.open(JSON.encode!(invalid_fields))

      invalid_cli =
        try do
          cli_json(
            cli(
              ~w(topology update topology-peer),
              context.admin_token,
              context.base_url,
              context.ca_file,
              expected_version: changed,
              input: invalid_input
            )
          )
        after
          StringIO.close(invalid_input)
        end

      assert {1, cli_problem} = invalid_cli
      assert cli_problem["status"] == invalid_rest.status
      assert cli_problem["code"] == invalid_problem["code"]
      assert cli_problem["reasons"] == invalid_problem["reasons"]
      assert {:ok, %{generation: ^changed}} = :opendsc_config.backup_snapshot()

      if interface != :native do
        assert_versioned_audit(
          "addTopologyHidingPeer",
          operation_id,
          "admin",
          :administrator,
          version,
          changed,
          :success
        )
      end
    end
  end

  defp rollback(:native, token, current, target, _context) do
    native_versioned_result(
      :opendsc_config.command(token, {:rollback, current, target}, <<"127.0.0.1">>)
    )
  end

  defp rollback(:rest, token, current, target, _context) do
    response = rest(:post, "/v1/configuration/rollback", %{"version" => target}, token, current)
    versioned_response(response.status, JSON.decode!(response.resp_body))
  end

  defp rollback(:cli, token, current, target, %{base_url: url, ca_file: ca}) do
    cli(~w(config rollback #{target}), token, url, ca, expected_version: current)
    |> cli_versioned_response()
  end

  defp replace_routes(:native, token, current, fields, _context) do
    native_versioned_result(audited_update(token, current, {:replace, fields}))
  end

  defp replace_routes(:rest, token, current, fields, _context) do
    response = rest(:patch, "/v1/configuration", fields, token, current)
    versioned_response(response.status, JSON.decode!(response.resp_body))
  end

  defp replace_routes(:cli, token, current, fields, %{base_url: url, ca_file: ca}) do
    {:ok, input} = StringIO.open(JSON.encode!(fields))

    try do
      cli(~w(config patch), token, url, ca, expected_version: current, input: input)
      |> cli_versioned_response()
    after
      StringIO.close(input)
    end
  end

  defp native_versioned_result({:error, :authorization_denied}), do: {:denied, nil}
  defp native_versioned_result({:error, %{reason: :authorization_denied}}), do: {:denied, nil}

  defp native_versioned_result({:error, {:version_conflict, version}}),
    do: {:stale, version, nil}

  defp native_versioned_result({:error, %{reason: {:version_conflict, version}}}),
    do: {:stale, version, nil}

  defp native_versioned_result({:ok, %{outcome: :applied, version: version, persisted: true}}),
    do: {:applied, version, nil}

  defp audited_update(token, version, operation) do
    case :opendsc_config.command(token, {:update, version, operation}, <<"127.0.0.1">>) do
      {:error, %{reason: :uncertain} = error} ->
        {:error, error}

      {:error, %{reason: {:version_conflict, version}}} ->
        {:error, {:version_conflict, version}}

      {:error, %{reason: :authorization_denied}} ->
        {:error, :authorization_denied}

      {:error, %{reason: reason}} ->
        {:error, reason}

      result ->
        result
    end
  end

  defp cli_versioned_response(output) do
    case cli_json(output) do
      {0, body} -> versioned_response(200, body)
      {1, %{"status" => status} = body} -> versioned_response(status, body)
    end
  end

  defp versioned_response(403, %{"code" => "authorization_denied", "operation_id" => id}),
    do: {:denied, id}

  defp versioned_response(412, %{
         "code" => "stale_configuration_version",
         "current_version" => version,
         "operation_id" => id,
         "outcome" => "not_applied"
       }),
       do: {:stale, version, id}

  defp versioned_response(412, %{
         "code" => "stale_configuration_version",
         "current_version" => version,
         "outcome" => "not_applied"
       }),
       do: {:stale, version, nil}

  defp versioned_response(status, %{
         "outcome" => "applied",
         "persisted" => true,
         "version" => version,
         "operation_id" => id
       })
       when status in [200, 201],
       do: {:applied, version, id}

  defp assert_versioned_audit(operation, expected_id, actor, role, previous, current, result) do
    assert_received {:audit_write, "audit.intent",
                     %{
                       operation_id: id,
                       operation: ^operation,
                       actor_id: ^actor,
                       actor_role: ^role,
                       version: ^previous,
                       observed_at_us: intent_at,
                       result: :pending
                     }}
                    when expected_id == :from_intent or expected_id == id

    assert is_binary(id) and byte_size(id) == 32

    assert_received {:audit_write, "audit.outcome",
                     %{
                       operation_id: ^id,
                       operation: ^operation,
                       actor_id: ^actor,
                       actor_role: ^role,
                       version: ^current,
                       observed_at_us: outcome_at,
                       result: ^result
                     }}

    assert is_integer(intent_at) and is_integer(outcome_at) and intent_at <= outcome_at
  end

  defp rest(method, path, body, token, version \\ nil) do
    request =
      conn(method, "https://localhost" <> path, if(body, do: JSON.encode!(body), else: ""))
      |> put_req_header("authorization", "Bearer " <> token)

    request =
      if body,
        do:
          put_req_header(
            request,
            "content-type",
            if(method == :patch, do: "application/merge-patch+json", else: "application/json")
          ),
        else: request

    request =
      if version,
        do: put_req_header(request, "if-match", ~s("#{version}")),
        else: request

    Router.call(request, Router.init(provider: Core.Erlang))
  end

  defp rest(method, path, token), do: rest(method, path, nil, token)

  defp cli(commands, token, base_url, ca_file, options \\ []) do
    switches =
      ["--base-url", base_url, "--ca-cert", ca_file, "--format", "json"] ++
        case options[:expected_version] do
          nil -> []
          version -> ["--expected-version", Integer.to_string(version)]
        end ++
        case options[:token_output] do
          nil -> []
          path -> ["--token-output", path]
        end

    CLI.run(switches ++ List.flatten(commands),
      environment_token: token,
      input: Keyword.get(options, :input, :stdio)
    )
  end

  defp cli_json({exit, stdout, stderr}) do
    output = if IO.iodata_length(stdout) > 0, do: stdout, else: stderr
    {exit, output |> IO.iodata_to_binary() |> JSON.decode!()}
  end
end
