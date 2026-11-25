defmodule OpenDSC.Management.NativeConfigurationResourcesTest do
  use ExUnit.Case, async: false
  import Plug.Conn
  import Plug.Test
  import OpenDSC.Management.TestCertificates, only: [certificate: 5]

  alias OpenDSC.Management.{Core, Router}

  @moduletag :capture_log

  defmodule Provider do
    defdelegate authenticate(token), to: Core.Erlang
    defdelegate peers(), to: Core.Erlang
    defdelegate configuration_history(), to: Core.Erlang
    defdelegate configuration_export(version), to: Core.Erlang
    defdelegate update_configuration(version, operation, actor), to: Core.Erlang
    defdelegate configuration_command(token, request, source), to: Core.Erlang
    defdelegate management_users(), to: Core.Erlang
    defdelegate rollback_configuration(version, target, actor), to: Core.Erlang
    defdelegate status(), to: Core.Erlang
    defdelegate emit_event(name, fields), to: Core.Erlang

    def execute_audit(context, effect, timeout),
      do: :opendsc_audit.execute(context, effect, timeout)
  end

  defmodule Alarm do
    use GenServer
    def start_link(_), do: GenServer.start_link(__MODULE__, [], name: :opendsc_alarm)
    def init(state), do: {:ok, state}
    def handle_call({:submit, _, _, _, _}, _, state), do: {:reply, :ok, state}
    def handle_call({:condition, _, _}, _, state), do: {:reply, :ok, state}
  end

  defmodule FailingTransport do
    use GenServer

    def start_link(observer),
      do: GenServer.start_link(__MODULE__, observer, name: :opendsc_service)

    def init(observer), do: {:ok, observer}

    def handle_call({:remove_peer, "out", _}, _, observer) do
      send(observer, :transport_removed)
      {:reply, {:ok, []}, observer}
    end

    def handle_call({:add_peer, %{enabled: false}, _, _, _}, _, observer) do
      send(observer, :disabled_transport_restored)
      {:reply, {:ok, []}, observer}
    end

    def handle_call({:add_peer, %{enabled: true}, _, _, _}, _, observer) do
      send(observer, :transport_add_failed)
      {:reply, {:error, :synthetic_transport_failure}, observer}
    end
  end

  defmodule SuccessfulTransport do
    use GenServer

    def start_link(observer),
      do: GenServer.start_link(__MODULE__, observer, name: :opendsc_service)

    def init(observer), do: {:ok, observer}

    def handle_call(:peer_connections, _, observer), do: {:reply, {:ok, %{}}, observer}

    def handle_call({:add_peer, %{id: id}, _, _, _}, _, observer) do
      send(observer, {:transport_observed, :add, id, System.monotonic_time()})
      send(observer, {:transport_added, id})
      {:reply, {:ok, make_ref()}, observer}
    end

    def handle_call({:remove_peer, id, _}, _, observer) do
      send(observer, {:transport_removed, id})
      {:reply, {:ok, []}, observer}
    end

    def handle_call({:remove_peer, id, refs, _}, _, observer) do
      send(observer, {:transport_removed, id})
      {:reply, {:ok, refs}, observer}
    end
  end

  setup context do
    directory =
      Path.join(System.tmp_dir!(), "f15-native-" <> Base.encode16(:crypto.strong_rand_bytes(16)))

    File.mkdir!(directory)
    on_exit(fn -> File.rm_rf!(directory) end)
    File.chmod!(directory, 0o700)
    primary = Path.join(directory, "peers.json")
    state = Path.join(directory, "state")
    release = Path.join(directory, "release")
    File.mkdir!(state)
    File.chmod!(state, 0o700)
    File.mkdir!(release)
    capture = Path.join(directory, "captures")
    File.mkdir!(capture)
    File.chmod!(capture, 0o700)

    token = Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
    digest = Base.encode16(:crypto.hash(:sha256, token), case: :lower)

    document = %{
      schema_version: 1,
      peers: [],
      routes: [],
      backends: [],
      partners: [],
      roles: [],
      management_users: [
        %{
          user_id: "admin",
          role: "administrator",
          enabled: true,
          tokens: [%{token_id: "admin-seed", token_digest: digest, created_at: 1}]
        }
      ],
      sctp_parameter_sets: %{}
    }

    document =
      cond do
        context[:sctp_peer] ->
          %{document | peers: [sctp_peer()]}

        context[:transit_peer] ->
          %{
            document
            | peers: [
                Map.merge(disabled_peer(), %{"cx_transit" => true, "transit_agent" => true})
              ]
          }

        context[:timer_peer] ->
          %{
            document
            | peers: [
                Map.merge(disabled_peer(), %{
                  "enabled" => true,
                  "diameter_timer_set" => "edge"
                })
              ]
          }
          |> Map.put(:diameter_timer_sets, %{"edge" => %{"tc_ms" => 45_000}})

        context[:disabled_peer] ->
          %{document | peers: [disabled_peer()]}

        true ->
          document
      end

    document =
      if context[:named_configuration],
        do: Map.merge(document, named_configuration()),
        else: document

    File.write!(primary, JSON.encode!(document))

    File.chmod!(primary, 0o600)

    bootstrap_options = %{
      origin_host: "opendsc.example.net",
      origin_realm: "example.net",
      listen_address: "127.0.0.1",
      peers_file: String.to_charlist(primary),
      config_state_dir: String.to_charlist(state),
      capture_directory: String.to_charlist(capture),
      capture_storage_quota_bytes: 1_048_576
    }

    bootstrap_options =
      if context[:alias_collision] do
        Map.put(bootstrap_options, :application_modules, %{
          16_777_251 => %{alias: :base, dictionary: :opendsc_s6a_r19}
        })
      else
        bootstrap_options
      end

    {:ok, bootstrap} =
      :opendsc_config.bootstrap(bootstrap_options)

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

    start_supervised!(Alarm)
    :ok = :opendsc_config.commit_boot()
    {:ok, _} = :opendsc_config.confirm_start()

    {:ok, actor} = :opendsc_config.authenticate(token)
    version = 1

    caller = self()
    hold_intent = context[:hold_intent]

    start_supervised!(%{
      id: :opendsc_audit,
      restart: :temporary,
      start:
        {:opendsc_audit, :start_link,
         [
           %{
             write: fn name, fields, _ ->
               send(caller, {:audit_observed, name, fields.operation, System.monotonic_time()})
               send(caller, {:journal, name, fields})

               if hold_intent == true and name == "audit.intent" and
                    fields.operation == "addPeer" do
                 send(caller, {:intent_waiting, self()})

                 receive do
                   :release_intent -> :ok
                 end
               end

               :ok
             end,
             recover: fn _ -> {:ok, []} end,
             sequence: OpenDSC.Management.TestServices.audit_sequence()
           }
         ]}
    })

    %{
      token: token,
      version: version,
      actor: actor,
      primary: primary,
      directory: directory,
      state: state,
      release: release,
      bootstrap: bootstrap
    }
  end

  @tag :disabled_peer
  test "retained configuration exposes current peer-local format without credentials", %{
    token: token,
    version: version
  } do
    response = request(:get, "/v1/configuration/versions/#{version}", token)
    assert response.status == 200

    assert %{
             "version" => ^version,
             "configuration" => %{
               "schema_version" => 1,
               "peers" => [%{"id" => "out", "local_port" => 0, "enabled" => false}]
             }
           } = JSON.decode!(response.resp_body)

    refute response.resp_body =~ "management_users"
    refute response.resp_body =~ "token_digest"
    refute response.resp_body =~ token
  end

  @tag :named_configuration
  test "REST and CLI configuration views present names without rewriting numeric history",
       %{
         token: token,
         version: version
       } = context do
    version_path = Path.join(context.state, "versions/1.json")
    stored_before = File.read!(version_path)
    history_before = :opendsc_config.history()

    response = request(:get, "/v1/configuration/versions/#{version}", token)
    assert response.status == 200
    rest_result = JSON.decode!(response.resp_body)
    configuration = rest_result["configuration"]
    [partner] = configuration["partners"]
    assert partner["applications"] == ["s6a", 4_294_967_294]

    assert partner["commands"] == [
             %{"application_id" => "s6a", "command_code" => "ULR"},
             321,
             %{"application_id" => "s6a", "command_code" => 16_777_215}
           ]

    assert [%{"application_id" => "s6a"}] = configuration["roles"]

    assert {0, cli_output, ""} =
             OpenDSC.Management.CLI.run(
               https(context) ++ ["config", "view", Integer.to_string(version)],
               environment_token: token
             )

    cli_result = cli_output |> IO.iodata_to_binary() |> JSON.decode!()
    assert cli_result["configuration"] == configuration
    assert File.read!(version_path) == stored_before
    assert :opendsc_config.history() == history_before
  end

  @tag :named_configuration
  @tag :alias_collision
  test "colliding application aliases stay numeric in REST and CLI views",
       %{
         token: token,
         version: version
       } = context do
    response = request(:get, "/v1/configuration/versions/#{version}", token)
    assert response.status == 200
    configuration = JSON.decode!(response.resp_body)["configuration"]
    [partner] = configuration["partners"]
    assert partner["applications"] == [16_777_251, 4_294_967_294]

    assert [%{"application_id" => 16_777_251, "command_code" => "ULR"} | _] =
             partner["commands"]

    assert [%{"application_id" => 16_777_251}] = configuration["roles"]

    assert {0, cli_output, ""} =
             OpenDSC.Management.CLI.run(
               https(context) ++ ["config", "view", Integer.to_string(version)],
               environment_token: token
             )

    cli_configuration =
      cli_output
      |> IO.iodata_to_binary()
      |> JSON.decode!()
      |> Map.fetch!("configuration")

    assert cli_configuration == configuration
  end

  @tag :sctp_peer
  test "retained configuration preserves SCTP address sets and local port", %{
    token: token,
    version: version
  } do
    response = request(:get, "/v1/configuration/versions/#{version}", token)
    assert response.status == 200

    assert %{
             "configuration" => %{
               "peers" => [
                 %{
                   "transport" => "sctp",
                   "addresses" => ["127.0.0.2", "127.0.0.3"],
                   "local_addresses" => ["127.0.0.1", "127.0.0.4"],
                   "local_port" => 3869
                 }
               ]
             }
           } = JSON.decode!(response.resp_body)
  end

  @tag :disabled_peer
  test "peer list includes the configured peer-local endpoint", %{token: token} do
    start_supervised!(%{id: :opendsc_registry, start: {:opendsc_registry, :start_link, []}})
    start_supervised!({SuccessfulTransport, self()})

    response = request(:get, "/v1/peers", token)
    assert response.status == 200

    assert %{
             "items" => [
               %{
                 "administrative_state" => "disabled",
                 "configured" => %{
                   "id" => "out",
                   "local_address" => "127.0.0.1",
                   "local_port" => 0
                 }
               }
             ]
           } = JSON.decode!(response.resp_body)

    refute response.resp_body =~ "listener_id"
  end

  @tag :transit_peer
  test "peer list retains configured transit designations", %{token: token} do
    start_supervised!(%{id: :opendsc_registry, start: {:opendsc_registry, :start_link, []}})
    start_supervised!({SuccessfulTransport, self()})

    response = request(:get, "/v1/peers", token)
    assert response.status == 200

    assert %{
             "items" => [
               %{"configured" => %{"cx_transit" => true, "transit_agent" => true}}
             ]
           } = JSON.decode!(response.resp_body)
  end

  @tag :hold_intent
  test "peer add synchronizes audit intent before transport and outcome afterward", %{
    token: token,
    version: version
  } do
    start_supervised!(%{id: :opendsc_registry, start: {:opendsc_registry, :start_link, []}})
    start_supervised!({SuccessfulTransport, self()})
    peer = Map.put(disabled_peer(), "enabled", true)

    task = Task.async(fn -> request(:post, "/v1/peers", token, peer, version) end)
    assert_receive {:intent_waiting, writer}, 1_000

    try do
      refute_received {:transport_added, _}
      assert {:ok, %{version: ^version}} = :opendsc_config.snapshot()
    after
      send(writer, :release_intent)
    end

    response = Task.await(task, 5_000)
    assert response.status == 200
    assert_received {:audit_observed, "audit.intent", "addPeer", intent_at}
    assert_received {:transport_observed, :add, "out", transport_at}
    assert_received {:audit_observed, "audit.outcome", "addPeer", outcome_at}
    assert intent_at <= transport_at and transport_at <= outcome_at
  end

  test "invalid peer-local endpoints are rejected without effects", %{
    token: token,
    version: version,
    primary: primary
  } do
    start_supervised!(%{id: :opendsc_registry, start: {:opendsc_registry, :start_link, []}})
    start_supervised!({SuccessfulTransport, self()})
    {:ok, before_snapshot} = :opendsc_config.snapshot()
    before_primary = File.read!(primary)
    outbound = disabled_peer()

    inbound =
      outbound
      |> Map.delete("port")
      |> Map.put("direction", "inbound")

    for peer <- [
          Map.delete(outbound, "local_port"),
          inbound,
          Map.put(outbound, "listener_id", "legacy")
        ] do
      response = request(:post, "/v1/peers", token, peer, version)
      assert response.status == 422
      assert {:ok, ^before_snapshot} = :opendsc_config.snapshot()
      assert File.read!(primary) == before_primary
      refute_received {:transport_added, _}
    end
  end

  test "registered routes preserve real F10 persistence, validation, CAS and credential authority",
       %{token: token, version: version, primary: primary} do
    read = request(:get, "/v1/routes", token)
    assert read.status == 200
    assert get_resp_header(read, "etag") == [~s("#{version}")]
    assert JSON.decode!(read.resp_body)["routes"] == []

    reply = request(:put, "/v1/routes", token, %{"routes" => []}, version)
    assert reply.status == 200
    assert %{"version" => next, "persisted" => true} = JSON.decode!(reply.resp_body)
    assert next > version
    assert JSON.decode!(File.read!(primary))["version"] == next
    assert {:ok, _} = :opendsc_config.authenticate(token)
    assert_received {:journal, "audit.intent", %{operation: "replaceRoutes"}}
    assert_received {:journal, "audit.outcome", %{result: :success}}

    stale = request(:put, "/v1/routes", token, %{"routes" => []}, version)
    assert stale.status == 412
    assert JSON.decode!(stale.resp_body)["current_version"] == next

    invalid = request(:put, "/v1/routes", token, %{"routes" => false}, next)
    assert invalid.status == 422
    assert JSON.decode!(invalid.resp_body)["current_version"] == next
    assert {:ok, %{versions: versions}} = :opendsc_config.history()
    assert Enum.find(versions, & &1.active).version == next
    refute request(:get, "/v1/routes", token).resp_body =~ token
  end

  test "registered backend changes retain real F10 restart-required classification",
       %{token: token, version: version} do
    backend = %{
      "id" => "hss",
      "module" => "opendsc_app",
      "local_identity" => "hss.example.net",
      "applications" => [16_777_251]
    }

    reply = request(:put, "/v1/backend-bindings", token, %{"backends" => [backend]}, version)
    assert reply.status == 409, reply.resp_body
    assert JSON.decode!(reply.resp_body)["code"] == "restart_required"
    assert JSON.decode!(reply.resp_body)["restart_required"] == true
    assert {:ok, %{versions: versions}} = :opendsc_config.history()
    assert Enum.find(versions, & &1.active).version == version
    read = request(:get, "/v1/backend-bindings", token)
    assert read.status == 200
    assert JSON.decode!(read.resp_body) == %{"backends" => []}
  end

  test "peer add/remove state and audits match REST and CLI with a substituted service adapter",
       %{token: token, version: version, primary: primary} = context do
    start_supervised!(%{id: :opendsc_registry, start: {:opendsc_registry, :start_link, []}})
    start_supervised!({SuccessfulTransport, self()})
    cli_options = https(%{directory: context.directory})

    peer = %{
      "id" => "out",
      "diameter_host" => "peer.example.net",
      "diameter_realm" => "example.net",
      "direction" => "outbound",
      "address" => "127.0.0.2",
      "local_address" => "127.0.0.1",
      "local_port" => 0,
      "port" => 3868,
      "enabled" => true
    }

    added = request(:post, "/v1/peers", token, peer, version)
    assert added.status == 200
    add_result = JSON.decode!(added.resp_body)
    assert add_result["persisted"]
    assert add_result["version"] > version
    assert {:ok, added_bytes} = :opendsc_config.export(add_result["version"])

    assert [%{"id" => "out", "enabled" => true, "local_port" => 0}] =
             JSON.decode!(added_bytes)["peers"]

    assert {0, removed_output, ""} =
             OpenDSC.Management.CLI.run(
               cli_options ++
                 ["--expected-version", Integer.to_string(add_result["version"])] ++
                 ~w(peers remove out),
               environment_token: token
             )

    removed = JSON.decode!(IO.iodata_to_binary(removed_output))
    assert removed["persisted"]
    assert {:ok, removed_bytes} = :opendsc_config.export(removed["version"])
    assert JSON.decode!(removed_bytes)["peers"] == []

    {:ok, add_input} = StringIO.open(JSON.encode!(peer))

    cli_added =
      try do
        OpenDSC.Management.CLI.run(
          cli_options ++
            ["--expected-version", Integer.to_string(removed["version"])] ++ ~w(peers add),
          environment_token: token,
          input: add_input
        )
      after
        StringIO.close(add_input)
      end

    assert {0, cli_added_output, ""} = cli_added
    cli_add_result = JSON.decode!(IO.iodata_to_binary(cli_added_output))
    assert cli_add_result["persisted"]
    assert {:ok, cli_added_bytes} = :opendsc_config.export(cli_add_result["version"])
    assert [%{"id" => "out", "local_port" => 0}] = JSON.decode!(cli_added_bytes)["peers"]

    rest_removed =
      request(
        :delete,
        "/v1/peers/out",
        token,
        nil,
        cli_add_result["version"]
      )

    assert rest_removed.status == 200
    rest_remove_result = JSON.decode!(rest_removed.resp_body)
    assert rest_remove_result["persisted"]
    assert {:ok, final_bytes} = :opendsc_config.export(rest_remove_result["version"])
    assert JSON.decode!(final_bytes)["peers"] == []
    assert JSON.decode!(File.read!(primary))["peers"] == []

    for operation <- ["addPeer", "removePeer", "addPeer", "removePeer"] do
      assert_received {:journal, "audit.intent", %{operation: ^operation}}
      assert_received {:journal, "audit.outcome", %{operation: ^operation, result: :success}}
    end

    assert_received {:transport_added, "out"}
    assert_received {:transport_removed, "out"}
    assert_received {:transport_added, "out"}
    assert_received {:transport_removed, "out"}
  end

  @tag :timer_peer
  test "general peer updates preserve fields, clear optional timer inheritance, and match CLI",
       %{token: admin, version: version, primary: primary} = context do
    start_supervised!(%{id: :opendsc_registry, start: {:opendsc_registry, :start_link, []}})
    start_supervised!({SuccessfulTransport, self()})

    issued =
      request(
        :post,
        "/v1/tokens",
        admin,
        %{"user_id" => "viewer", "role" => "viewer"},
        version
      )
      |> then(&JSON.decode!(&1.resp_body))

    assert request(
             :put,
             "/v1/peers/out",
             issued["token"],
             %{"diameter_timer_set" => nil},
             issued["version"]
           ).status == 403

    cleared =
      request(
        :put,
        "/v1/peers/out",
        admin,
        %{"diameter_timer_set" => nil},
        issued["version"]
      )

    assert cleared.status == 200, cleared.resp_body
    clear_result = JSON.decode!(cleared.resp_body)
    assert clear_result["version"] > issued["version"]
    assert {:ok, cleared_bytes} = :opendsc_config.export(clear_result["version"])
    [cleared_peer] = JSON.decode!(cleared_bytes)["peers"]
    refute Map.has_key?(cleared_peer, "diameter_timer_set")
    assert cleared_peer["diameter_host"] == "peer.example.net"
    assert cleared_peer["enabled"]

    {:ok, input} = StringIO.open(JSON.encode!(%{"diameter_timer_set" => "edge"}))

    cli_result =
      try do
        assert {0, output, ""} =
                 OpenDSC.Management.CLI.run(
                   https(context) ++
                     ["--expected-version", Integer.to_string(clear_result["version"])] ++
                     ~w(peers update out),
                   environment_token: admin,
                   input: input
                 )

        JSON.decode!(IO.iodata_to_binary(output))
      after
        StringIO.close(input)
      end

    assert cli_result["version"] > clear_result["version"]
    assert {:ok, updated_bytes} = :opendsc_config.export(cli_result["version"])
    [updated_peer] = JSON.decode!(updated_bytes)["peers"]
    assert updated_peer["diameter_timer_set"] == "edge"
    assert updated_peer["diameter_host"] == cleared_peer["diameter_host"]
    assert updated_peer["local_port"] == cleared_peer["local_port"]
    assert_received {:transport_removed, "out"}
    assert_received {:transport_added, "out"}
    assert_received {:transport_removed, "out"}
    assert_received {:transport_added, "out"}

    assert request(
             :put,
             "/v1/peers/out",
             admin,
             %{"id" => "other"},
             cli_result["version"]
           ).status == 400

    assert request(
             :put,
             "/v1/peers/out",
             admin,
             %{"diameter_timer_set" => "missing"},
             cli_result["version"]
           ).status == 422

    assert request(
             :put,
             "/v1/peers/out",
             admin,
             %{"s6a_node_type" => "mme"},
             version
           ).status == 412

    assert_received {:journal, "audit.intent", %{operation: "updatePeer"}}
    assert_received {:journal, "audit.outcome", %{operation: "updatePeer", result: :success}}
    assert_received {:journal, "audit.intent", %{operation: "updatePeer"}}
    assert_received {:journal, "audit.outcome", %{operation: "updatePeer", result: :success}}
    assert {:ok, %{role: :viewer}} = :opendsc_config.authenticate(issued["token"])
    assert JSON.decode!(File.read!(primary))["peers"] == [updated_peer]
  end

  @tag :disabled_peer
  test "null default_route removes it through REST and HTTPS CLI atomically",
       %{token: token, version: version} = context do
    cli_options = https(context)
    default_route = %{"peer_id" => "out"}

    installed =
      request(
        :put,
        "/v1/routes",
        token,
        %{"routes" => [], "default_route" => default_route},
        version
      )

    assert installed.status == 200, installed.resp_body
    installed_result = JSON.decode!(installed.resp_body)
    assert {:ok, installed_bytes} = :opendsc_config.export(installed_result["version"])

    assert %{"peers" => [%{"peer_id" => "out"}]} =
             JSON.decode!(installed_bytes)["default_route"]

    preserved =
      request(
        :put,
        "/v1/routes",
        token,
        %{"routes" => []},
        installed_result["version"]
      )

    assert preserved.status == 200, preserved.resp_body
    preserved_result = JSON.decode!(preserved.resp_body)
    assert {:ok, preserved_bytes} = :opendsc_config.export(preserved_result["version"])

    assert %{"peers" => [%{"peer_id" => "out"}]} =
             JSON.decode!(preserved_bytes)["default_route"]

    rest_removed =
      request(
        :put,
        "/v1/routes",
        token,
        %{"routes" => [], "default_route" => nil},
        preserved_result["version"]
      )

    assert rest_removed.status == 200, rest_removed.resp_body
    rest_removed_result = JSON.decode!(rest_removed.resp_body)
    assert {:ok, rest_removed_bytes} = :opendsc_config.export(rest_removed_result["version"])
    refute Map.has_key?(JSON.decode!(rest_removed_bytes), "default_route")

    {:ok, install_input} =
      StringIO.open(JSON.encode!(%{"routes" => [], "default_route" => default_route}))

    cli_installed =
      try do
        assert {0, output, ""} =
                 OpenDSC.Management.CLI.run(
                   cli_options ++
                     ["--expected-version", Integer.to_string(rest_removed_result["version"])] ++
                     ~w(routes replace),
                   environment_token: token,
                   input: install_input
                 )

        JSON.decode!(IO.iodata_to_binary(output))
      after
        StringIO.close(install_input)
      end

    assert {:ok, cli_installed_bytes} = :opendsc_config.export(cli_installed["version"])

    assert %{"peers" => [%{"peer_id" => "out"}]} =
             JSON.decode!(cli_installed_bytes)["default_route"]

    {:ok, input} =
      StringIO.open(JSON.encode!(%{"routes" => [], "default_route" => nil}))

    removed =
      try do
        assert {0, output, ""} =
                 OpenDSC.Management.CLI.run(
                   cli_options ++
                     ["--expected-version", Integer.to_string(cli_installed["version"])] ++
                     ~w(routes replace),
                   environment_token: token,
                   input: input
                 )

        JSON.decode!(IO.iodata_to_binary(output))
      after
        StringIO.close(input)
      end

    assert removed["version"] > cli_installed["version"]
    assert {:ok, removed_bytes} = :opendsc_config.export(removed["version"])
    refute Map.has_key?(JSON.decode!(removed_bytes), "default_route")
    assert JSON.decode!(request(:get, "/v1/routes", token).resp_body) == %{"routes" => []}

    stale =
      request(
        :put,
        "/v1/routes",
        token,
        %{"routes" => [], "default_route" => nil},
        cli_installed["version"]
      )

    assert stale.status == 412

    for _ <- 1..5 do
      assert_received {:journal, "audit.intent", %{operation: "replaceRoutes"}}
      assert_received {:journal, "audit.outcome", %{operation: "replaceRoutes", result: :success}}
    end

    assert {:ok, current_bytes} = :opendsc_config.export(removed["version"])
    assert current_bytes == removed_bytes
  end

  @tag disabled_peer: true
  test "REST and HTTPS CLI report the same real F10 warm failure with a synthetic service adapter",
       %{token: token, version: version, primary: primary} do
    before = File.read!(primary)

    refute Process.whereis(:opendsc_service)
    start_supervised!(%{id: :opendsc_registry, start: {:opendsc_registry, :start_link, []}})
    start_supervised!({FailingTransport, self()})

    reply =
      request(:put, "/v1/peers/out/administrative-state", token, %{"enabled" => true}, version)

    assert reply.status == 409, reply.resp_body

    assert %{
             "outcome" => "not_applied",
             "code" => "operation_failed",
             "current_version" => ^version
           } = JSON.decode!(reply.resp_body)

    cli_options = https(%{directory: Path.dirname(primary)})

    assert {1, stdout, stderr} =
             OpenDSC.Management.CLI.run(
               cli_options ++
                 ["--expected-version", Integer.to_string(version)] ++ ~w(peers enable out),
               environment_token: token
             )

    output = if IO.iodata_length(stdout) > 0, do: stdout, else: stderr
    cli_result = JSON.decode!(IO.iodata_to_binary(output))
    rest_result = JSON.decode!(reply.resp_body)
    assert cli_result["code"] == rest_result["code"]
    assert cli_result["outcome"] == rest_result["outcome"]
    assert cli_result["current_version"] == rest_result["current_version"]

    assert File.read!(primary) == before
    assert {:ok, bytes} = :opendsc_config.export(version)
    assert [%{"id" => "out", "enabled" => false}] = JSON.decode!(bytes)["peers"]
    assert {:ok, _} = :opendsc_config.authenticate(token)

    for _ <- 1..2 do
      assert_received :transport_add_failed
      assert_received :transport_removed
      assert_received :disabled_transport_restored
      assert_received {:journal, "audit.intent", %{operation: "setPeerAdministrativeState"}}
      assert_received {:journal, "audit.outcome", %{result: :failed}}
    end
  end

  test "concurrent registered changes have one native F10 CAS winner", %{
    token: token,
    version: version
  } do
    requests = [
      {"/v1/routes", %{"routes" => []}},
      {"/v1/policies/screening", %{"partners" => [], "roles" => []}}
    ]

    replies =
      Task.async_stream(requests, fn {path, body} ->
        request(:put, path, token, body, version).status
      end)
      |> Enum.map(fn {:ok, status} -> status end)

    assert Enum.sort(replies) == [200, 412]
    assert {:ok, %{versions: versions}} = :opendsc_config.history()
    assert Enum.find(versions, & &1.active).version == version + 1
  end

  test "administrator token issuance is once-only, native, digest-backed and audited",
       %{token: admin, version: version, primary: primary} do
    reply =
      request(:post, "/v1/tokens", admin, %{"user_id" => "viewer", "role" => "viewer"}, version)

    assert reply.status == 201

    assert %{
             "token" => secret,
             "token_id" => token_id,
             "user_id" => "viewer",
             "version" => next,
             "persisted" => true,
             "outcome" => "applied",
             "operation_id" => operation_id
           } = JSON.decode!(reply.resp_body)

    assert Regex.match?(~r/\A[A-Za-z0-9_-]{43}\z/, secret)
    assert is_binary(token_id) and is_binary(operation_id)
    assert {:ok, %{role: :viewer, user_id: "viewer"}} = :opendsc_config.authenticate(secret)
    refute File.read!(primary) =~ secret
    assert {:ok, exported} = :opendsc_config.export(next)
    refute exported =~ secret
    refute exported =~ "token_digest"
    assert get_resp_header(reply, "cache-control") == ["no-store"]
    assert_received {:journal, "audit.intent", intent}
    assert_received {:journal, "audit.outcome", outcome}
    refute :erlang.term_to_binary({intent, outcome}) =~ secret

    assert request(
             :post,
             "/v1/tokens",
             secret,
             %{"user_id" => "attacker", "role" => "administrator"},
             next
           ).status == 403
  end

  test "token rotation revokes the old credential immediately and revocation prevents reuse",
       %{token: admin, version: version} do
    created =
      request(
        :post,
        "/v1/tokens",
        admin,
        %{"user_id" => "operator", "role" => "operator"},
        version
      )

    assert created.status == 201
    first = JSON.decode!(created.resp_body)

    rotated =
      request(
        :post,
        "/v1/tokens/" <> first["token_id"] <> "/rotate",
        admin,
        nil,
        first["version"]
      )

    assert rotated.status == 201
    second = JSON.decode!(rotated.resp_body)
    refute second["token"] == first["token"]
    assert {:error, :authentication_failed} = :opendsc_config.authenticate(first["token"])
    assert {:ok, %{role: :operator}} = :opendsc_config.authenticate(second["token"])
    revoked = request(:delete, "/v1/tokens/" <> second["token_id"], admin, nil, second["version"])
    assert revoked.status == 200
    refute revoked.resp_body =~ second["token"]
    assert {:error, :authentication_failed} = :opendsc_config.authenticate(second["token"])
  end

  test "native token lifecycle accepts generated IDs below the configured user-ID limit",
       %{token: admin, version: version} do
    settings = [identifier_max_bytes: 3]

    created =
      request(
        :post,
        "/v1/tokens",
        admin,
        %{"user_id" => "usr", "role" => "operator"},
        version,
        settings
      )

    assert created.status == 201
    first = JSON.decode!(created.resp_body)
    assert byte_size(first["token_id"]) == 32

    rotated =
      request(
        :post,
        "/v1/tokens/" <> first["token_id"] <> "/rotate",
        admin,
        nil,
        first["version"],
        settings
      )

    assert rotated.status == 201
    second = JSON.decode!(rotated.resp_body)
    assert byte_size(second["token_id"]) == 32
    assert {:error, :authentication_failed} = :opendsc_config.authenticate(first["token"])

    revoked =
      request(
        :delete,
        "/v1/tokens/" <> second["token_id"],
        admin,
        nil,
        second["version"],
        settings
      )

    assert revoked.status == 200
    assert {:error, :authentication_failed} = :opendsc_config.authenticate(second["token"])
  end

  test "token routes preserve preconditions, final-administrator protection and audit failure",
       %{token: admin, version: version, actor: actor} do
    body = %{"user_id" => "new", "role" => "viewer"}
    assert request(:post, "/v1/tokens", admin, body).status == 428
    assert request(:post, "/v1/tokens", admin, body, version + 1).status == 412

    assert request(:post, "/v1/tokens", admin, Map.put(body, "role", "root"), version).status ==
             400

    last = request(:delete, "/v1/tokens/" <> actor.token_id, admin, nil, version)
    assert last.status == 422
    assert {:ok, _} = :opendsc_config.authenticate(admin)
    GenServer.stop(:opendsc_audit)
    blocked = request(:post, "/v1/tokens", admin, body, version)
    assert blocked.status == 503
    refute JSON.decode!(blocked.resp_body)["token"]
    assert {:ok, %{versions: versions}} = :opendsc_config.history()
    assert Enum.find(versions, & &1.active).version == version
  end

  test "administrator user views conceal credentials and role changes take immediate effect",
       %{token: admin, version: version} do
    created =
      request(:post, "/v1/tokens", admin, %{"user_id" => "viewer", "role" => "viewer"}, version)

    issued = JSON.decode!(created.resp_body)
    read = request(:get, "/v1/users", admin)
    assert read.status == 200

    assert %{"items" => [first, second], "version" => current, "next_cursor" => nil} =
             JSON.decode!(read.resp_body)

    assert Map.keys(first) |> Enum.sort() == ~w(enabled role user_id)
    assert second["role"] == "viewer"
    refute read.resp_body =~ issued["token"]
    refute read.resp_body =~ "token_digest"
    assert request(:get, "/v1/users", issued["token"]).status == 403

    assert request(
             :put,
             "/v1/users/viewer",
             issued["token"],
             %{"role" => "administrator"},
             current
           ).status == 403

    updated = request(:put, "/v1/users/viewer", admin, %{"role" => "operator"}, current)
    assert updated.status == 200
    assert {:ok, %{role: :operator}} = :opendsc_config.authenticate(issued["token"])

    assert request(
             :put,
             "/v1/users/admin",
             admin,
             %{"role" => "viewer"},
             JSON.decode!(updated.resp_body)["version"]
           ).status == 422
  end

  test "user pages are bounded and version-bound and administrator reads require audit",
       %{token: admin, version: version} do
    created =
      request(:post, "/v1/tokens", admin, %{"user_id" => "viewer", "role" => "viewer"}, version)

    current = JSON.decode!(created.resp_body)["version"]
    page = request(:get, "/v1/users?limit=1", admin)
    assert page.status == 200
    cursor = JSON.decode!(page.resp_body)["next_cursor"]
    assert is_binary(cursor)
    next = request(:get, "/v1/users?limit=1&cursor=" <> cursor, admin)
    assert next.status == 200
    assert JSON.decode!(next.resp_body)["next_cursor"] == nil
    assert request(:get, "/v1/users?limit=101", admin).status == 400
    changed = request(:put, "/v1/users/viewer", admin, %{"role" => "operator"}, current)
    assert changed.status == 200
    assert request(:get, "/v1/users?cursor=" <> cursor, admin).status == 412
    GenServer.stop(:opendsc_audit)
    assert request(:get, "/v1/users", admin).status == 503
    assert request(:get, "/v1/routes", admin).status == 200
  end

  test "disabled native users lose HTTP access immediately without concealing administrator state",
       %{token: admin, version: version} do
    created =
      request(:post, "/v1/tokens", admin, %{"user_id" => "viewer", "role" => "viewer"}, version)

    issued = JSON.decode!(created.resp_body)

    assert {:ok, _} =
             :opendsc_config.command(
               admin,
               {:update, issued["version"], {:set_enabled, "viewer", false}}
             )

    assert request(:get, "/v1/routes", issued["token"]).status == 401
    read = request(:get, "/v1/users", admin)
    assert read.status == 200

    assert Enum.find(JSON.decode!(read.resp_body)["items"], &(&1["user_id"] == "viewer"))[
             "enabled"
           ] == false
  end

  test "native rollback rechecks historical administrator roles, credential changes and revoked actors",
       %{token: admin, version: version} do
    created =
      request(
        :post,
        "/v1/tokens",
        admin,
        %{"user_id" => "operator", "role" => "administrator"},
        version
      )

    issued = JSON.decode!(created.resp_body)
    role = request(:put, "/v1/users/operator", admin, %{"role" => "operator"}, issued["version"])
    current = JSON.decode!(role.resp_body)["version"]
    assert {:ok, %{role: :operator}} = :opendsc_config.authenticate(issued["token"])

    assert_command_error(
      :opendsc_config.command(issued["token"], {:rollback, current, issued["version"]}),
      :authorization_denied
    )

    assert_command_error(
      :opendsc_config.command(issued["token"], {:rollback, current, version}),
      :authorization_denied
    )

    changed = request(:put, "/v1/routes", admin, %{"routes" => []}, current)
    changed_version = JSON.decode!(changed.resp_body)["version"]

    assert {:ok, %{version: rolled_version}} =
             :opendsc_config.command(issued["token"], {:rollback, changed_version, current})

    assert rolled_version > changed_version

    viewer =
      request(
        :post,
        "/v1/tokens",
        admin,
        %{"user_id" => "viewer", "role" => "viewer"},
        rolled_version
      )

    viewer_version = JSON.decode!(viewer.resp_body)["version"]

    assert {:ok, %{version: enabled_version}} =
             :opendsc_config.command(
               admin,
               {:update, viewer_version, {:set_enabled, "viewer", false}}
             )

    assert_command_error(
      :opendsc_config.command(
        issued["token"],
        {:rollback, enabled_version, viewer_version}
      ),
      :authorization_denied
    )

    rotated =
      request(
        :post,
        "/v1/tokens/" <> issued["token_id"] <> "/rotate",
        admin,
        nil,
        enabled_version
      )

    replacement = JSON.decode!(rotated.resp_body)

    assert_command_error(
      :opendsc_config.command(
        issued["token"],
        {:rollback, replacement["version"], current}
      ),
      :authentication_failed
    )

    assert_command_error(
      :opendsc_config.command(
        replacement["token"],
        {:rollback, replacement["version"], current}
      ),
      :authorization_denied
    )

    assert {:ok, %{version: disabled_version}} =
             :opendsc_config.command(
               admin,
               {:update, replacement["version"], {:set_enabled, "operator", false}}
             )

    assert_command_error(
      :opendsc_config.command(
        replacement["token"],
        {:rollback, disabled_version, replacement["version"]}
      ),
      :authentication_failed
    )
  end

  test "version REST and HTTPS CLI preserve real F10 authority, new versions and stale rejection",
       %{token: admin, version: version} = context do
    created =
      request(
        :post,
        "/v1/tokens",
        admin,
        %{"user_id" => "operator", "role" => "operator"},
        version
      )

    issued = JSON.decode!(created.resp_body)
    target = issued["version"]
    changed = request(:put, "/v1/routes", admin, %{"routes" => []}, target)
    current = JSON.decode!(changed.resp_body)["version"]

    denied =
      request(
        :post,
        "/v1/configuration/rollback",
        issued["token"],
        %{"version" => version},
        current
      )

    assert denied.status == 403
    assert {:ok, %{versions: versions}} = :opendsc_config.history()
    assert Enum.find(versions, & &1.active).version == current

    argv =
      https(context) ++
        ["--expected-version", to_string(current), "config", "rollback", to_string(target)]

    assert {0, output, ""} = OpenDSC.Management.CLI.run(argv, environment_token: issued["token"])
    result = output |> IO.iodata_to_binary() |> JSON.decode!()
    assert result["version"] > current
    assert result["persisted"] == true
    assert {:ok, %{versions: versions}} = :opendsc_config.history()
    assert Enum.find(versions, & &1.active).version == result["version"]

    assert request(
             :post,
             "/v1/configuration/rollback",
             issued["token"],
             %{"version" => target},
             current
           ).status == 412

    view = request(:get, "/v1/configuration/versions/" <> to_string(target), admin)
    assert view.status == 200
    refute view.resp_body =~ "management_users"
    refute view.resp_body =~ "token_digest"
    refute view.resp_body =~ issued["token"]
    assert request(:get, "/v1/configuration/versions?limit=1", admin).status == 200

    assert_received {:journal, "audit.outcome",
                     %{operation: "rollbackConfiguration", result: :denied}}

    assert_received {:journal, "audit.outcome",
                     %{operation: "rollbackConfiguration", result: :success}}
  end

  test "health REST and HTTPS CLI report actual lifecycle state without registry or remote peers",
       %{token: token} = context do
    start_supervised!(%{id: :opendsc_lifecycle, start: {:opendsc_lifecycle, :start_link, []}})
    refute Process.whereis(:opendsc_registry)
    reply = request(:get, "/v1/health/live", token)
    assert reply.status == 200
    assert JSON.decode!(reply.resp_body)["readiness"] == "not_ready"
    options = https(context)

    assert {0, output, ""} =
             OpenDSC.Management.CLI.run(options ++ ~w(health ready), environment_token: token)

    assert JSON.decode!(IO.iodata_to_binary(output))["reasons"] == ["startup_in_progress"]
    assert :opendsc_lifecycle.mark_ready() == :ok

    assert JSON.decode!(request(:get, "/v1/health/ready", token).resp_body)["readiness"] ==
             "ready"

    assert :opendsc_lifecycle.mark_stopping() == :ok

    assert JSON.decode!(request(:get, "/v1/health/ready", token).resp_body)["reasons"] == [
             "shutting_down"
           ]

    stop_supervised!(:opendsc_lifecycle)
    assert request(:get, "/v1/health/live", token).status == 503
  end

  test "encrypted offline restore replaces live credential authority on restart without adapter caches",
       %{
         token: admin,
         version: version,
         directory: directory,
         state: state,
         primary: primary,
         release: release,
         bootstrap: bootstrap
       } do
    created =
      request(:post, "/v1/tokens", admin, %{"user_id" => "viewer", "role" => "viewer"}, version)

    issued = JSON.decode!(created.resp_body)
    bootstrap_file = Path.join(directory, "sys.config")
    key_file = Path.join(directory, "backup.key")
    artifact = Path.join(directory, "authority.odsc")
    File.write!(bootstrap_file, "[{opendsc,[]}].\n")
    File.write!(key_file, :crypto.strong_rand_bytes(32))
    File.chmod!(bootstrap_file, 0o600)
    File.chmod!(key_file, 0o600)

    options = %{
      mode: :online,
      bootstrap_file: bootstrap_file,
      key_file: key_file,
      output: artifact,
      peers_file: String.to_charlist(primary),
      config_state_dir: String.to_charlist(state),
      release_root: String.to_charlist(release)
    }

    assert {:ok, metadata} = :opendsc_backup.create(options)
    refute inspect(metadata) =~ issued["token"]
    refute File.read!(artifact) =~ issued["token"]
    changed = request(:put, "/v1/users/viewer", admin, %{"role" => "operator"}, issued["version"])

    rotated =
      request(
        :post,
        "/v1/tokens/" <> issued["token_id"] <> "/rotate",
        admin,
        nil,
        JSON.decode!(changed.resp_body)["version"]
      )

    replacement = JSON.decode!(rotated.resp_body)
    assert request(:get, "/v1/routes", issued["token"]).status == 401
    assert {:ok, %{role: :operator}} = :opendsc_config.authenticate(replacement["token"])
    assert {:error, :node_running} = :opendsc_backup.restore(Map.put(options, :input, artifact))
    stop_supervised!(:opendsc_config)
    assert {:ok, _} = :opendsc_backup.restore(Map.put(options, :input, artifact))
    {:ok, store} = :opendsc_config_store.prepare(options)

    start_supervised!(%{
      id: :restored_config,
      start: {:opendsc_config, :start_link, [%{bootstrap: bootstrap, store: store}]},
      restart: :temporary
    })

    :ok = :opendsc_config.commit_boot()
    {:ok, _} = :opendsc_config.confirm_start()
    assert {:ok, %{role: :viewer}} = :opendsc_config.authenticate(issued["token"])
    assert request(:get, "/v1/routes", issued["token"]).status == 200
    assert request(:get, "/v1/routes", replacement["token"]).status == 401
    assert request(:get, "/v1/users", admin).status == 200
  end

  test "multiple credentials retain one unique user and cannot transfer token ownership",
       %{token: admin, version: version} do
    first =
      request(:post, "/v1/tokens", admin, %{"user_id" => "viewer", "role" => "viewer"}, version)
      |> Map.fetch!(:resp_body)
      |> JSON.decode!()

    second =
      request(
        :post,
        "/v1/tokens",
        admin,
        %{"user_id" => "viewer", "role" => "viewer"},
        first["version"]
      )
      |> Map.fetch!(:resp_body)
      |> JSON.decode!()

    refute first["token"] == second["token"]
    refute first["token_id"] == second["token_id"]
    assert {:ok, %{user_id: "viewer"}} = :opendsc_config.authenticate(first["token"])
    assert {:ok, %{user_id: "viewer"}} = :opendsc_config.authenticate(second["token"])
    users = request(:get, "/v1/users", admin) |> Map.fetch!(:resp_body) |> JSON.decode!()
    assert Enum.count(users["items"], &(&1["user_id"] == "viewer")) == 1

    assert request(
             :post,
             "/v1/tokens/" <> first["token_id"] <> "/rotate",
             admin,
             %{"user_id" => "admin"},
             second["version"]
           ).status == 400

    assert request(
             :post,
             "/v1/tokens",
             admin,
             %{"user_id" => "viewer", "role" => "administrator"},
             second["version"]
           ).status == 422

    assert {:ok, %{role: :viewer, user_id: "viewer"}} =
             :opendsc_config.authenticate(first["token"])
  end

  defp disabled_peer do
    %{
      "id" => "out",
      "diameter_host" => "peer.example.net",
      "diameter_realm" => "example.net",
      "direction" => "outbound",
      "address" => "127.0.0.2",
      "local_address" => "127.0.0.1",
      "local_port" => 0,
      "port" => 3868,
      "enabled" => false
    }
  end

  defp named_configuration do
    %{
      partners: [
        %{
          "id" => "named",
          "peer_ids" => [],
          "inbound_origin_realms" => ["partner.example"],
          "outbound_destination_realms" => ["home.example"],
          "applications" => [16_777_251, 4_294_967_294],
          "commands" => [
            %{"application_id" => 16_777_251, "command_code" => 316},
            321,
            %{"application_id" => 16_777_251, "command_code" => 16_777_215}
          ],
          "screening_mode" => "enforce",
          "on_reject" => %{"action" => "answer", "result_code" => 5003}
        }
      ],
      roles: [
        %{
          "realm" => "home.example",
          "application_id" => 16_777_251,
          "role" => "proxy"
        }
      ]
    }
  end

  defp sctp_peer do
    disabled_peer()
    |> Map.drop(["address", "local_address"])
    |> Map.merge(%{
      "transport" => "sctp",
      "addresses" => ["127.0.0.2", "127.0.0.3"],
      "local_addresses" => ["127.0.0.1", "127.0.0.4"],
      "local_port" => 3869
    })
  end

  defp https(%{directory: directory}) do
    {:ok, _} = Application.ensure_all_started(:bandit)

    root =
      :public_key.pkix_test_root_cert(~c"F15 native service test",
        key: {:namedCurve, {1, 2, 840, 10_045, 3, 1, 7}}
      )

    today = Date.utc_today()

    files =
      certificate(directory, "native-service", root, Date.add(today, -1), Date.add(today, 30))

    ca = Path.join(directory, "native-service-ca.pem")
    File.write!(ca, :public_key.pem_encode([{:Certificate, root.cert, :not_encrypted}]))

    pid =
      start_supervised!(
        {Bandit,
         files ++
           [
             scheme: :https,
             plug: {Router, [provider: Provider]},
             ip: {127, 0, 0, 1},
             port: 0,
             startup_log: false
           ]}
      )

    {:ok, {_, port}} = ThousandIsland.listener_info(pid)
    ["--base-url", "https://localhost:#{port}", "--ca-cert", ca, "--format", "json"]
  end

  defp assert_command_error({:error, %{reason: reason, operation_id: id}}, expected_reason) do
    assert reason == expected_reason
    assert is_binary(id)
  end

  defp request(method, path, token, body \\ nil, version \\ nil, settings \\ []) do
    conn(method, "https://localhost" <> path, if(body, do: JSON.encode!(body), else: ""))
    |> put_req_header("authorization", "Bearer " <> token)
    |> then(fn conn ->
      if body, do: put_req_header(conn, "content-type", "application/json"), else: conn
    end)
    |> then(fn conn ->
      if version, do: put_req_header(conn, "if-match", ~s("#{version}")), else: conn
    end)
    |> put_private(:management_settings, settings)
    |> Router.call(Router.init(provider: Provider))
  end
end
