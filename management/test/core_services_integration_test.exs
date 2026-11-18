defmodule OpenDSC.Management.CoreServicesIntegrationTest do
  use ExUnit.Case, async: false
  import Plug.Conn
  import Plug.Test
  import OpenDSC.Management.TestCertificates, only: [certificate: 5]

  alias OpenDSC.Management.{CLI, Core, Router}

  @moduletag timeout: 180_000
  @curve {:namedCurve, {1, 2, 840, 10_045, 3, 1, 7}}

  setup do
    directory =
      Path.join(
        System.tmp_dir!(),
        "f15-core-" <> Base.encode16(:crypto.strong_rand_bytes(16), case: :lower)
      )

    File.mkdir!(directory)
    File.chmod!(directory, 0o700)
    on_exit(fn -> File.rm_rf!(directory) end)

    {:ok, _} = Application.ensure_all_started(:ssl)
    {:ok, _} = Application.ensure_all_started(:bandit)
    {:ok, _} = Application.ensure_all_started(:sasl)

    alarm_store =
      start_supervised!(%{
        id: :opendsc_alarm_store,
        start:
          {:opendsc_alarm_store, :start_link,
           [%{alarm_history_limit: 100, alarm_peers: [<<"peer-1">>], alarm_realms: []}]},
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
    release = Path.join(directory, "release")
    backup_directory = Path.join(directory, "backups")
    File.mkdir!(state)
    File.mkdir!(release)
    File.mkdir!(backup_directory)
    File.chmod!(state, 0o700)
    File.chmod!(backup_directory, 0o700)

    primary = Path.join(directory, "peers.json")
    bootstrap_file = Path.join(directory, "sys.config")
    key_file = Path.join(directory, "backup.key")
    File.write!(bootstrap_file, <<"managed integration bootstrap">>)
    File.chmod!(bootstrap_file, 0o600)
    File.write!(key_file, :crypto.strong_rand_bytes(32))
    File.chmod!(key_file, 0o600)

    document = %{
      schema_version: 6,
      peers: [],
      routes: [],
      backends: [],
      partners: [],
      roles: [],
      management_users: [],
      sctp_parameter_sets: %{}
    }

    File.write!(primary, JSON.encode!(document))
    File.chmod!(primary, 0o600)

    {:ok, bootstrap} =
      :opendsc_config.bootstrap(%{
        origin_host: "opendsc.example.net",
        origin_realm: "example.net",
        listen_address: "127.0.0.1",
        peers_file: String.to_charlist(primary),
        config_state_dir: String.to_charlist(state),
        backup_directory: String.to_charlist(backup_directory),
        backup_key_file: String.to_charlist(key_file),
        backup_bootstrap_file: String.to_charlist(bootstrap_file)
      })

    {:ok, store} =
      :opendsc_config_store.prepare(%{
        peers_file: String.to_charlist(primary),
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
    {:ok, %{token: admin_token}} = :opendsc_config.provision_administrator(1, "admin")
    {:ok, admin} = :opendsc_config.authenticate(admin_token)

    {:ok, %{token: operator_token}} =
      :opendsc_config.update(2, {:create_token, "operator", :operator}, admin)

    observer = self()

    start_supervised!(%{
      id: :opendsc_audit,
      restart: :temporary,
      start:
        {:opendsc_audit, :start_link,
         [
           %{
             write: fn name, fields, _ ->
               send(observer, {:audit_write, name, fields})
               :ok
             end,
             recover: fn _ -> {:ok, []} end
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
       admin_token: admin_token,
       operator_token: operator_token,
       admin: admin,
       current_version: 3,
       base_url: "https://localhost:#{port}",
       ca_file: ca_file,
       backup_directory: backup_directory,
       directory: directory
     }}
  end

  test "F10 rollback and the HTTPS CLI observe the same versioned core state", %{
    admin_token: admin_token,
    current_version: version,
    base_url: base_url,
    ca_file: ca_file
  } do
    changed = rest(:put, "/v1/routes", %{"routes" => []}, admin_token, version)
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

  test "REST and HTTPS CLI share route state, versions, audit, and role enforcement", %{
    admin_token: admin_token,
    admin: admin,
    current_version: initial_version,
    base_url: base_url,
    ca_file: ca_file
  } do
    {:ok, %{token: viewer_token}} =
      :opendsc_config.update(initial_version, {:create_token, "viewer", :viewer}, admin)

    {:ok, %{versions: versions}} = :opendsc_config.history()
    version = Enum.find(versions, & &1.active).version
    {:ok, input} = StringIO.open(~s({"routes":[]}))

    cli_change =
      try do
        cli_json(
          cli(
            [~w(routes replace)],
            admin_token,
            base_url,
            ca_file,
            expected_version: version,
            input: input
          )
        )
      after
        StringIO.close(input)
      end

    assert {0, %{"outcome" => "applied", "persisted" => true, "version" => cli_version}} =
             cli_change

    assert cli_version == version + 1
    assert_received {:audit_write, "audit.intent", %{operation: "replaceRoutes"}}
    assert_received {:audit_write, "audit.outcome", %{result: :success}}

    cli_routes = rest(:get, "/v1/routes", admin_token)
    assert cli_routes.status == 200
    assert get_resp_header(cli_routes, "etag") == [~s("#{cli_version}")]
    assert JSON.decode!(cli_routes.resp_body)["routes"] == []

    rest_change = rest(:put, "/v1/routes", %{"routes" => []}, admin_token, cli_version)
    assert rest_change.status == 200

    assert %{"outcome" => "applied", "persisted" => true, "version" => rest_version} =
             JSON.decode!(rest_change.resp_body)

    assert rest_version == cli_version + 1
    {0, viewed_routes} = cli_json(cli([~w(routes show)], viewer_token, base_url, ca_file))
    assert viewed_routes["routes"] == []

    assert get_resp_header(rest(:get, "/v1/routes", admin_token), "etag") ==
             [~s("#{rest_version}")]

    {:ok, denied_input} = StringIO.open(~s({"routes":[]}))

    denied =
      try do
        cli_json(
          cli(
            [~w(routes replace)],
            viewer_token,
            base_url,
            ca_file,
            expected_version: rest_version,
            input: denied_input
          )
        )
      after
        StringIO.close(denied_input)
      end

    assert {1, %{"code" => "authorization_denied", "status" => 403}} = denied
    {:ok, %{versions: unchanged}} = :opendsc_config.history()
    assert Enum.find(unchanged, & &1.active).version == rest_version
    assert JSON.decode!(rest(:get, "/v1/routes", admin_token).resp_body)["routes"] == []
  end

  test "available resource reads have equivalent REST and HTTPS CLI outcomes by role", %{
    admin: admin,
    admin_token: admin_token,
    current_version: initial_version,
    base_url: base_url,
    ca_file: ca_file
  } do
    {:ok, %{token: viewer_token}} =
      :opendsc_config.update(initial_version, {:create_token, "read-viewer", :viewer}, admin)

    viewer_reads = [
      {:get, "/v1/health/live", ~w(health live)},
      {:get, "/v1/health/ready", ~w(health ready)},
      {:get, "/v1/peers", ~w(peers list)},
      {:get, "/v1/routes", ~w(routes show)},
      {:get, "/v1/policies/screening", ~w(screening show)},
      {:get, "/v1/policies/topology-hiding", ~w(topology show)},
      {:get, "/v1/backend-bindings", ~w(backends show)},
      {:get, "/v1/configuration/versions", ~w(config versions)},
      {:get, "/v1/configuration/versions/#{initial_version}",
       ["config", "view", Integer.to_string(initial_version)]},
      {:get, "/v1/alarms/active", ~w(alarms active)},
      {:get, "/v1/alarms/history?from=0&until=9223372036854775807",
       ~w(alarms history --from 0 --until 9223372036854775807)},
      {:get, "/v1/backups", ~w(backup list)},
      {:get, "/v1/users", ~w(users list)},
      {:get, "/v1/keys", ~w(keys list)}
    ]

    backup_created = rest(:post, "/v1/backups", nil, admin_token)
    assert backup_created.status == 201
    backup_id = JSON.decode!(backup_created.resp_body)["backup"]["backup_id"]

    viewer_reads =
      viewer_reads ++ [{:get, "/v1/backups/#{backup_id}", ["backup", "view", backup_id]}]

    administrator_reads = [
      {:get, "/v1/users", ~w(users list)},
      {:get, "/v1/keys", ~w(keys list)}
    ]

    for {role, token, reads} <- [
          {:viewer, viewer_token, viewer_reads},
          {:administrator, admin_token, administrator_reads}
        ],
        {method, path, command} <- reads do
      rest_response = rest(method, path, token)
      {cli_exit, cli_response} = cli_json(cli(command, token, base_url, ca_file))
      rest_body = JSON.decode!(rest_response.resp_body)

      assert cli_exit == if(rest_response.status in 200..299, do: 0, else: 1),
             "#{role} #{command} exit code differs from REST #{rest_response.status}"

      assert cli_response["code"] == rest_body["code"],
             "#{role} #{command} problem code differs between REST and CLI"

      if rest_response.status in 200..299 do
        assert cli_response == rest_body, "#{role} #{command} response differs"
      else
        assert cli_response["status"] == rest_response.status,
               "#{role} #{command} problem status differs"
      end
    end
  end

  test "peer mutation denials match over REST and HTTPS CLI without changing F10 state", %{
    admin: admin,
    operator_token: operator_token,
    current_version: initial_version,
    base_url: base_url,
    ca_file: ca_file
  } do
    {:ok, %{token: viewer_token}} =
      :opendsc_config.update(initial_version, {:create_token, "peer-viewer", :viewer}, admin)

    {:ok, %{versions: versions}} = :opendsc_config.history()
    version = Enum.find(versions, & &1.active).version

    peer = %{
      "id" => "denied-peer",
      "diameter_host" => "peer.example.net",
      "diameter_realm" => "example.net",
      "direction" => "outbound",
      "address" => "127.0.0.2",
      "local_address" => "127.0.0.1",
      "port" => 3868,
      "enabled" => true
    }

    cases = [
      {:post, "/v1/peers", ~w(peers add), "addPeer", peer},
      {:delete, "/v1/peers/denied-peer", ~w(peers remove denied-peer), "removePeer", nil},
      {:put, "/v1/peers/denied-peer/administrative-state", ~w(peers enable denied-peer),
       "setPeerAdministrativeState", %{"enabled" => true}}
    ]

    for {role, token, actor_id} <- [
          {:viewer, viewer_token, "peer-viewer"},
          {:operator, operator_token, "operator"}
        ],
        {method, path, command, operation, body} <- cases do
      rest_response = rest(method, path, body, token, version)

      assert rest_response.status == 403
      assert JSON.decode!(rest_response.resp_body)["code"] == "authorization_denied"

      input =
        if operation == "addPeer" do
          {:ok, input} = StringIO.open(JSON.encode!(peer))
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
          if operation == "addPeer", do: StringIO.close(input)
        end

      assert {1, %{"code" => "authorization_denied", "status" => 403}} = cli_result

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

    {:ok, %{versions: after_denials}} = :opendsc_config.history()
    assert Enum.find(after_denials, & &1.active).version == version
    assert {:ok, bytes} = :opendsc_config.export(version)
    assert JSON.decode!(bytes)["peers"] == []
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

  test "native alarm acknowledgements have REST and HTTPS CLI parity", %{
    operator_token: operator_token,
    admin_token: admin_token,
    base_url: base_url,
    ca_file: ca_file
  } do
    alarm_type = :backend_failing
    alarm_object = {:backend, "f15-integration-#{System.unique_integer([:positive])}"}

    assert :ok =
             :opendsc_alarm.raise(alarm_type, alarm_object, :major, %{})

    active = rest(:get, "/v1/alarms/active", admin_token)
    assert active.status == 200
    alarm = JSON.decode!(active.resp_body)["items"] |> hd()
    refute alarm["acknowledged"]

    {0, acknowledgement} =
      cli_json(
        cli(
          [~w(alarms acknowledge #{alarm["alarm_id"]})],
          operator_token,
          base_url,
          ca_file
        )
      )

    assert acknowledgement["outcome"] == "completed"
    [acknowledged] = JSON.decode!(rest(:get, "/v1/alarms/active", admin_token).resp_body)["items"]
    assert acknowledged["acknowledged"]
    assert acknowledged["acknowledged_by"] == "operator"
    assert :ok = :opendsc_alarm.clear(alarm_type, alarm_object)

    rest_alarm_object = {:backend, "f15-rest-ack-#{System.unique_integer([:positive])}"}
    assert :ok = :opendsc_alarm.raise(alarm_type, rest_alarm_object, :major, %{})

    [rest_alarm] =
      JSON.decode!(rest(:get, "/v1/alarms/active", admin_token).resp_body)["items"]

    rest_ack =
      rest(
        :post,
        "/v1/alarms/#{rest_alarm["alarm_id"]}/acknowledge",
        nil,
        operator_token
      )

    assert rest_ack.status == 200
    assert JSON.decode!(rest_ack.resp_body)["outcome"] == "completed"
    assert_received {:audit_write, "audit.intent", %{operation: "acknowledgeAlarm"}}
    assert_received {:audit_write, "audit.outcome", %{result: :success}}

    {0, cli_active} =
      cli_json(cli([~w(alarms active)], operator_token, base_url, ca_file))

    assert [
             %{
               "alarm_id" => alarm_id,
               "acknowledged" => true,
               "acknowledged_by" => "operator"
             }
           ] = cli_active["items"]

    assert alarm_id == rest_alarm["alarm_id"]
    assert :ok = :opendsc_alarm.clear(alarm_type, rest_alarm_object)
  end

  test "F10 screening writes and cold backend rejection match REST and HTTPS CLI", %{
    admin_token: admin_token,
    current_version: initial_version,
    base_url: base_url,
    ca_file: ca_file
  } do
    screening = %{"partners" => [], "roles" => []}
    rest_screening = rest(:put, "/v1/policies/screening", screening, admin_token, initial_version)
    assert rest_screening.status == 200
    screening_version = JSON.decode!(rest_screening.resp_body)["version"]
    assert_received {:audit_write, "audit.intent", %{operation: "replaceScreeningPolicies"}}
    assert_received {:audit_write, "audit.outcome", %{result: :success}}

    {:ok, screening_input} = StringIO.open(JSON.encode!(screening))

    cli_screening =
      try do
        cli_json(
          cli(
            [~w(screening replace)],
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
    assert_received {:audit_write, "audit.intent", %{operation: "replaceScreeningPolicies"}}
    assert_received {:audit_write, "audit.outcome", %{result: :success}}

    stale_rest =
      rest(
        :put,
        "/v1/policies/screening",
        screening,
        admin_token,
        initial_version
      )

    assert stale_rest.status == 412
    assert JSON.decode!(stale_rest.resp_body)["code"] == "stale_configuration_version"

    {:ok, stale_input} = StringIO.open(JSON.encode!(screening))

    stale_cli =
      try do
        cli_json(
          cli(
            [~w(screening replace)],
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

    assert {1, %{"code" => "stale_configuration_version", "status" => 412}} = stale_cli

    for _ <- 1..2 do
      assert_received {:audit_write, "audit.intent",
                       %{operation: "replaceScreeningPolicies", version: ^initial_version}}

      assert_received {:audit_write, "audit.outcome", %{result: :failed}}
    end

    invalid_screening = %{"partners" => false, "roles" => []}

    invalid_rest =
      rest(
        :put,
        "/v1/policies/screening",
        invalid_screening,
        admin_token,
        cli_version
      )

    assert invalid_rest.status == 422
    rest_problem = JSON.decode!(invalid_rest.resp_body)

    {:ok, invalid_input} = StringIO.open(JSON.encode!(invalid_screening))

    invalid_cli =
      try do
        cli_json(
          cli(
            [~w(screening replace)],
            admin_token,
            base_url,
            ca_file,
            expected_version: cli_version,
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
                       %{operation: "replaceScreeningPolicies", version: ^cli_version}}

      assert_received {:audit_write, "audit.outcome", %{result: :failed}}
    end

    assert JSON.decode!(rest(:get, "/v1/policies/screening", admin_token).resp_body) == screening

    assert {0, cli_screening_view} =
             cli_json(cli([~w(screening show)], admin_token, base_url, ca_file))

    assert cli_screening_view == screening
    {:ok, %{versions: after_stale_attempts}} = :opendsc_config.history()
    assert Enum.find(after_stale_attempts, & &1.active).version == cli_version

    backend = %{
      "id" => "hss",
      "module" => "opendsc_app",
      "local_identity" => "hss.example.net",
      "applications" => [16_777_251]
    }

    rest_backend =
      rest(:put, "/v1/backend-bindings", %{"backends" => [backend]}, admin_token, cli_version)

    assert rest_backend.status == 409
    assert JSON.decode!(rest_backend.resp_body)["code"] == "restart_required"
    assert_received {:audit_write, "audit.intent", %{operation: "replaceBackendBindings"}}
    assert_received {:audit_write, "audit.outcome", _}

    {:ok, backend_input} = StringIO.open(JSON.encode!(%{"backends" => [backend]}))

    cli_backend =
      try do
        cli_json(
          cli(
            [~w(backends replace)],
            admin_token,
            base_url,
            ca_file,
            expected_version: cli_version,
            input: backend_input
          )
        )
      after
        StringIO.close(backend_input)
      end

    assert {1, %{"code" => "restart_required", "status" => 409}} = cli_backend
    assert_received {:audit_write, "audit.intent", %{operation: "replaceBackendBindings"}}
    assert_received {:audit_write, "audit.outcome", _}

    {:ok, %{versions: versions}} = :opendsc_config.history()
    assert Enum.find(versions, & &1.active).version == cli_version

    assert JSON.decode!(rest(:get, "/v1/backend-bindings", admin_token).resp_body) == %{
             "backends" => []
           }

    assert {0, %{"backends" => []}} =
             cli_json(cli([~w(backends show)], admin_token, base_url, ca_file))
  end

  test "managed backups created through REST are scoped in CLI and restore remains offline-only",
       %{
         admin_token: admin_token,
         current_version: version,
         base_url: base_url,
         ca_file: ca_file,
         backup_directory: backup_directory
       } do
    created = rest(:post, "/v1/backups", nil, admin_token)
    assert created.status == 201
    backup_id = JSON.decode!(created.resp_body)["backup"]["backup_id"]
    assert Regex.match?(~r/\A[0-9a-f]{32}\z/, backup_id)
    assert File.regular?(Path.join(backup_directory, backup_id <> ".odsc"))

    {0, cli_created} = cli_json(cli([~w(backup create)], admin_token, base_url, ca_file))
    cli_backup_id = cli_created["backup"]["backup_id"]
    assert Regex.match?(~r/\A[0-9a-f]{32}\z/, cli_backup_id)
    assert File.regular?(Path.join(backup_directory, cli_backup_id <> ".odsc"))

    {list_exit, list_result} = cli_json(cli([~w(backup list)], admin_token, base_url, ca_file))
    assert list_exit == 0, inspect(list_result)

    assert Enum.any?(list_result["items"], &(&1["backup_id"] == backup_id))
    rest_list = rest(:get, "/v1/backups", admin_token)
    assert rest_list.status == 200
    assert JSON.decode!(rest_list.resp_body) == list_result

    {0, viewed} =
      cli_json(cli([~w(backup view #{backup_id})], admin_token, base_url, ca_file))

    assert viewed["verified"]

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
    assert JSON.decode!(rest_restore.resp_body)["code"] == "incompatible_state"
    assert cli_restore_problem["code"] == "incompatible_state"
  end

  test "health and audit-provider failures remain explicit through REST and CLI", %{
    admin_token: admin_token,
    base_url: base_url,
    ca_file: ca_file
  } do
    live = rest(:get, "/v1/health/live", admin_token)
    assert live.status == 503
    assert JSON.decode!(live.resp_body)["code"] == "core_unavailable"

    {1, health_problem} =
      cli_json(cli([~w(health live)], admin_token, base_url, ca_file))

    assert health_problem["code"] == "core_unavailable"

    :ok = GenServer.stop(:opendsc_audit)
    audit = rest(:get, "/v1/audit", admin_token)
    assert audit.status == 503
    assert JSON.decode!(audit.resp_body)["code"] == "audit_unavailable"

    {1, audit_problem} =
      cli_json(cli([~w(audit history)], admin_token, base_url, ca_file))

    assert audit_problem["code"] == "audit_unavailable"
  end

  test "absent F14 and F17 providers stay explicitly unsupported through REST and HTTPS CLI", %{
    admin_token: admin_token,
    operator_token: operator_token,
    base_url: base_url,
    ca_file: ca_file,
    current_version: initial_version
  } do
    for {method, path, command, token, operation, audited} <- [
          {:get, "/v1/policies/topology-hiding", ~w(topology show), admin_token,
           "getTopologyHidingPolicies", false},
          {:post, "/v1/captures", ~w(capture start), operator_token, "startCapture", true},
          {:get, "/v1/keys", ~w(keys list), admin_token, "listKeyMetadata", true}
        ] do
      rest_reply = rest(method, path, nil, token)
      assert rest_reply.status == 503
      assert JSON.decode!(rest_reply.resp_body)["code"] == "unsupported_capability"

      assert {1, %{"code" => "unsupported_capability", "status" => 503}} =
               cli_json(cli(command, token, base_url, ca_file))

      if audited do
        assert_received {:audit_write, "audit.intent", %{operation: ^operation}}
        assert_received {:audit_write, "audit.outcome", _}
        assert_received {:audit_write, "audit.intent", %{operation: ^operation}}
        assert_received {:audit_write, "audit.outcome", _}
      else
        refute_received {:audit_write, _, _}
      end
    end

    {:ok, %{versions: versions}} = :opendsc_config.history()
    assert Enum.find(versions, & &1.active).version == initial_version
  end

  test "capture and key role outcomes match across REST and HTTPS CLI", %{
    admin: admin,
    admin_token: admin_token,
    operator_token: operator_token,
    current_version: initial_version,
    base_url: base_url,
    ca_file: ca_file
  } do
    {:ok, %{token: viewer_token}} =
      :opendsc_config.update(
        initial_version,
        {:create_token, "capability-viewer", :viewer},
        admin
      )

    {:ok, %{versions: versions}} = :opendsc_config.history()
    before_version = Enum.find(versions, & &1.active).version

    cases = [
      {:post, "/v1/captures", ~w(capture start), viewer_token, "startCapture",
       "capability-viewer", :viewer, 403, "authorization_denied"},
      {:post, "/v1/captures", ~w(capture start), operator_token, "startCapture", "operator",
       :operator, 503, "unsupported_capability"},
      {:post, "/v1/captures", ~w(capture start), admin_token, "startCapture", "admin",
       :administrator, 503, "unsupported_capability"},
      {:delete, "/v1/captures/capture-1", ~w(capture stop capture-1), viewer_token, "stopCapture",
       "capability-viewer", :viewer, 403, "authorization_denied"},
      {:delete, "/v1/captures/capture-1", ~w(capture stop capture-1), operator_token,
       "stopCapture", "operator", :operator, 403, "authorization_denied"},
      {:delete, "/v1/captures/capture-1", ~w(capture stop capture-1), admin_token, "stopCapture",
       "admin", :administrator, 503, "unsupported_capability"},
      {:post, "/v1/keys/rotate", ~w(keys rotate), operator_token, "rotateKey", "operator",
       :operator, 403, "authorization_denied"},
      {:post, "/v1/keys/rotate", ~w(keys rotate), admin_token, "rotateKey", "admin",
       :administrator, 503, "unsupported_capability"},
      {:put, "/v1/policies/topology-hiding", ~w(topology replace), viewer_token,
       "replaceTopologyHidingPolicies", "capability-viewer", :viewer, 403,
       "authorization_denied"},
      {:put, "/v1/policies/topology-hiding", ~w(topology replace), operator_token,
       "replaceTopologyHidingPolicies", "operator", :operator, 403, "authorization_denied"},
      {:put, "/v1/policies/topology-hiding", ~w(topology replace), admin_token,
       "replaceTopologyHidingPolicies", "admin", :administrator, 503, "unsupported_capability"}
    ]

    for {method, path, command, token, operation, actor_id, role, status, code} <- cases do
      version =
        if command in [~w(keys rotate), ~w(topology replace)], do: before_version, else: nil

      audit_version = if version, do: version, else: :null
      audit_result = if status == 403, do: :denied, else: :failed
      rest_response = rest(method, path, nil, token, version)

      assert_received {:audit_write, "audit.intent",
                       %{
                         operation: ^operation,
                         actor_id: ^actor_id,
                         actor_role: ^role,
                         version: ^audit_version,
                         operation_id: rest_operation_id
                       }}

      assert_received {:audit_write, "audit.outcome",
                       %{operation_id: ^rest_operation_id, result: ^audit_result}}

      {cli_exit, cli_response} =
        cli_json(cli(command, token, base_url, ca_file, expected_version: version))

      assert_received {:audit_write, "audit.intent",
                       %{
                         operation: ^operation,
                         actor_id: ^actor_id,
                         actor_role: ^role,
                         version: ^audit_version,
                         operation_id: cli_operation_id
                       }}

      assert_received {:audit_write, "audit.outcome",
                       %{operation_id: ^cli_operation_id, result: ^audit_result}}

      rest_problem = JSON.decode!(rest_response.resp_body)

      assert rest_response.status == status
      assert rest_problem["code"] == code
      assert cli_exit == 1
      assert cli_response["status"] == status
      assert cli_response["code"] == code
    end

    {:ok, %{versions: after_operations}} = :opendsc_config.history()
    assert Enum.find(after_operations, & &1.active).version == before_version
  end

  defp rest(method, path, body, token, version \\ nil) do
    request =
      conn(method, "https://localhost" <> path, if(body, do: JSON.encode!(body), else: ""))
      |> put_req_header("authorization", "Bearer " <> token)

    request =
      if body, do: put_req_header(request, "content-type", "application/json"), else: request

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
