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
    defdelegate management_role(realm, application), to: Core.Erlang
    defdelegate management_routes(limit, cursor), to: Core.Erlang
    defdelegate management_route(id), to: Core.Erlang
    defdelegate management_screening_items(collection, limit, cursor), to: Core.Erlang
    defdelegate management_partner(id), to: Core.Erlang
    defdelegate management_backends(limit, cursor), to: Core.Erlang
    defdelegate management_backend(id), to: Core.Erlang
    defdelegate management_topology(query), to: Core.Erlang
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
    primary = Path.join(directory, "diameter.json")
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
                  "enabled" => not Map.get(context, :disabled_timer_peer, false),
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

    document =
      if context[:backend_binding] do
        %{
          document
          | backends: [
              %{
                id: "hss",
                module: "opendsc_app",
                local_identity: "hss.example.net",
                applications: ["s6a"],
                answer_timeout_ms: 2000
              }
            ]
        }
      else
        document
      end

    document =
      if context[:global_configuration] do
        Map.put(document, :global, %{
          origin_host: "opendsc.example.net",
          origin_realm: "example.net",
          vendor_id: 10_415,
          tc_ms: 30_000,
          tw_ms: 30_000,
          capx_timeout_ms: 5_000,
          dpa_timeout_ms: 2_000
        })
      else
        document
      end

    File.write!(primary, JSON.encode!(document))

    File.chmod!(primary, 0o600)

    bootstrap_options = %{
      origin_host: "opendsc.example.net",
      origin_realm: "example.net",
      diameter_file: String.to_charlist(primary),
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
        diameter_file: String.to_charlist(primary),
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
                    fields.operation == "setPeerAdministrativeState" do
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
               "peers" => [
                 %{"id" => "out", "local_port" => 0, "administrative_state" => "disabled"}
               ]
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
                 "id" => "out",
                 "local_address" => "127.0.0.1",
                 "local_port" => 0
               }
             ]
           } = JSON.decode!(response.resp_body)

    refute response.resp_body =~ "listener_id"

    status = request(:get, "/v1/peers/status", token)
    assert status.status == 200, status.resp_body

    assert %{
             "items" => [
               %{
                 "configured" => %{
                   "id" => "out",
                   "local_address" => "127.0.0.1",
                   "local_port" => 0
                 },
                 "administrative_state" => "disabled",
                 "state" => "disconnected"
               }
             ]
           } = JSON.decode!(status.resp_body)
  end

  @tag :transit_peer
  test "peer list retains configured transit designations", %{token: token} do
    start_supervised!(%{id: :opendsc_registry, start: {:opendsc_registry, :start_link, []}})
    start_supervised!({SuccessfulTransport, self()})

    response = request(:get, "/v1/peers", token)
    assert response.status == 200

    assert %{
             "items" => [
               %{"cx_transit" => true, "transit_agent" => true}
             ]
           } = JSON.decode!(response.resp_body)
  end

  @tag :hold_intent
  @tag :disabled_peer
  test "peer enable synchronizes audit intent before transport and outcome afterward", %{
    token: token,
    version: version
  } do
    start_supervised!(%{id: :opendsc_registry, start: {:opendsc_registry, :start_link, []}})
    start_supervised!({SuccessfulTransport, self()})

    task =
      Task.async(fn ->
        request(
          :patch,
          "/v1/peers/out/status",
          token,
          %{"administrative_state" => "enabled"},
          version
        )
      end)

    assert_receive {:intent_waiting, writer}, 1_000

    try do
      refute_received {:transport_added, _}
      assert {:ok, %{version: ^version}} = :opendsc_config.snapshot()
    after
      send(writer, :release_intent)
    end

    response = Task.await(task, 5_000)
    assert response.status == 200
    assert_received {:audit_observed, "audit.intent", "setPeerAdministrativeState", intent_at}
    assert_received {:transport_observed, :add, "out", transport_at}
    assert_received {:audit_observed, "audit.outcome", "setPeerAdministrativeState", outcome_at}
    assert intent_at <= transport_at and transport_at <= outcome_at
  end

  @tag :peer_disabled_gate
  test "peer collection creates disabled peers with an ephemeral outbound source port",
       %{token: token, version: version} do
    start_supervised!(%{id: :opendsc_registry, start: {:opendsc_registry, :start_link, []}})
    start_supervised!({SuccessfulTransport, self()})
    peer = public_disabled_peer() |> Map.delete("local_port")
    created = request(:post, "/v1/peers", token, peer, version)
    assert created.status == 201, created.resp_body
    assert get_resp_header(created, "location") == ["/v1/peers/out"]
    next = JSON.decode!(created.resp_body)["version"]
    read = request(:get, "/v1/peers/out", token)
    assert read.status == 200
    assert JSON.decode!(read.resp_body)["local_port"] == 0
    assert get_resp_header(read, "etag") == [~s("#{next}")]
    list = request(:get, "/v1/peers?limit=1", token)
    assert list.status == 200
    assert [%{"id" => "out"}] = JSON.decode!(list.resp_body)["items"]

    assert request(:patch, "/v1/peers/missing", token, %{}, next).status == 404
    assert request(:delete, "/v1/peers/missing", token, nil, next).status == 404

    assert request(:patch, "/v1/peers/out/status", token, %{"state" => "connected"}, next).status ==
             400
  end

  @tag :timer_peer
  test "status changes are audited, versioned and separate from disabled-only configuration edits",
       %{token: token, version: version} do
    start_supervised!(%{id: :opendsc_registry, start: {:opendsc_registry, :start_link, []}})
    start_supervised!({SuccessfulTransport, self()})
    path = "/v1/peers/out"
    status_path = path <> "/status"

    assert request(:patch, path, token, %{"validation_mode" => "non_strict"}, version).status ==
             409

    assert request(:patch, path, token, %{"administrative_state" => "disabled"}, version).status ==
             400

    assert request(
             :patch,
             status_path,
             token,
             %{"administrative_state" => "disabled"},
             version + 1
           ).status ==
             412

    disabled =
      request(:patch, status_path, token, %{"administrative_state" => "disabled"}, version)

    assert disabled.status == 200, disabled.resp_body
    next = JSON.decode!(disabled.resp_body)["version"]
    assert_received {:journal, "audit.intent", %{operation: "setPeerAdministrativeState"}}

    assert_received {:journal, "audit.outcome",
                     %{operation: "setPeerAdministrativeState", result: :success}}

    status = request(:get, status_path, token)
    assert status.status == 200, status.resp_body
    assert get_resp_header(status, "etag") == []
    assert JSON.decode!(status.resp_body)["administrative_state"] == "disabled"

    edited = request(:patch, path, token, %{"validation_mode" => "non_strict"}, next)
    assert edited.status == 200, edited.resp_body
    next = JSON.decode!(edited.resp_body)["version"]
    enabled = request(:patch, status_path, token, %{"administrative_state" => "enabled"}, next)
    assert enabled.status == 200, enabled.resp_body
    assert JSON.decode!(request(:get, path, token).resp_body)["administrative_state"] == "enabled"
  end

  @tag :peer_disabled_gate
  test "peer item creation rejects explicitly non-disabled state", %{
    token: token,
    version: version
  } do
    start_supervised!(%{id: :opendsc_registry, start: {:opendsc_registry, :start_link, []}})
    start_supervised!({SuccessfulTransport, self()})
    peer = public_disabled_peer()
    assert {:ok, before} = :opendsc_config.backup_snapshot()

    for state <- ["enabled", nil] do
      reply =
        request(:post, "/v1/peers", token, Map.put(peer, "administrative_state", state), version)

      assert reply.status == 409, reply.resp_body

      assert JSON.decode!(reply.resp_body)["reasons"] == [
               %{"field" => "peer", "reason" => "peer_not_disabled"}
             ]

      assert {:ok, ^before} = :opendsc_config.backup_snapshot()
    end

    refute_received {:transport_added, _}
    assert request(:post, "/v1/peers", token, peer, version).status == 201
  end

  @tag :peer_disabled_gate
  test "peer creation defaults omitted administrative state to disabled",
       %{token: token, version: version} do
    start_supervised!(%{id: :opendsc_registry, start: {:opendsc_registry, :start_link, []}})
    start_supervised!({SuccessfulTransport, self()})
    peer = Map.delete(public_disabled_peer(), "administrative_state")
    created = request(:post, "/v1/peers", token, peer, version)
    assert created.status == 201, created.resp_body
    assert_received {:journal, "audit.intent", %{operation: "createPeerConfiguration"}}

    assert_received {:journal, "audit.outcome",
                     %{operation: "createPeerConfiguration", result: :success}}

    read = request(:get, "/v1/peers/out", token)
    assert read.status == 200
    assert JSON.decode!(read.resp_body)["administrative_state"] == "disabled"
    refute_received {:transport_added, _}
  end

  @tag :peer_disabled_gate
  @tag :timer_peer
  test "enabled peer configuration mutations fail atomically until status is disabled",
       %{token: token, version: version} do
    start_supervised!(%{id: :opendsc_registry, start: {:opendsc_registry, :start_link, []}})
    start_supervised!({SuccessfulTransport, self()})
    path = "/v1/peers/out"
    status_path = path <> "/status"
    peer = JSON.decode!(request(:get, path, token).resp_body)
    assert peer["administrative_state"] == "enabled"
    assert {:ok, before} = :opendsc_config.backup_snapshot()

    assert {:error, %{reason: %{reasons: [%{field: :peer, reason: :peer_not_disabled}]}}} =
             :opendsc_config.command(
               token,
               {:update, version, {:audit, :remove_peer, {:remove_peer, "out"}}},
               "127.0.0.1"
             )

    for {method, body} <- [
          {:patch, %{"validation_mode" => "non_strict"}},
          {:patch, %{}},
          {:delete, nil}
        ] do
      reply = request(method, path, token, body, version)
      assert reply.status == 409, reply.resp_body

      assert JSON.decode!(reply.resp_body)["reasons"] == [
               %{"field" => "peer", "reason" => "peer_not_disabled"}
             ]

      assert {:ok, ^before} = :opendsc_config.backup_snapshot()
    end

    assert request(:patch, status_path, token, %{"administrative_state" => "disabled"}).status ==
             428

    assert request(
             :patch,
             status_path,
             token,
             %{"administrative_state" => "disabled"},
             version + 1
           ).status ==
             412

    assert {:ok, ^before} = :opendsc_config.backup_snapshot()
    refute_received {:transport_removed, _}
    refute_received {:transport_added, _}

    for operation <- ["patchPeerConfiguration", "removePeer"] do
      assert_received {:journal, "audit.intent", %{operation: ^operation}}
      assert_received {:journal, "audit.outcome", %{operation: ^operation, result: :failed}}
    end

    disabled =
      request(:patch, status_path, token, %{"administrative_state" => "disabled"}, version)

    assert disabled.status == 200, disabled.resp_body
    next = JSON.decode!(disabled.resp_body)["version"]

    patched = request(:patch, path, token, %{"validation_mode" => "non_strict"}, next)
    assert patched.status == 200, patched.resp_body
    next = JSON.decode!(patched.resp_body)["version"]
    assert request(:delete, path, token, nil, next).status == 200
    assert {:ok, %{role: :administrator}} = :opendsc_config.authenticate(token)
  end

  @tag :disabled_peer
  @tag :peer_mutation_refinement
  test "status PATCH retains native boolean storage and rejects mixed configuration changes",
       %{token: token, version: version} do
    start_supervised!(%{id: :opendsc_registry, start: {:opendsc_registry, :start_link, []}})
    start_supervised!({SuccessfulTransport, self()})
    read = request(:get, "/v1/peers/out", token)
    peer = JSON.decode!(read.resp_body)
    assert peer["administrative_state"] == "disabled"
    refute Map.has_key?(peer, "enabled")

    for path <- ["/v1/configuration", "/v1/configuration/versions/#{version}"] do
      body = JSON.decode!(request(:get, path, token).resp_body)
      configuration = Map.get(body, "configuration", body)
      assert [%{"administrative_state" => "disabled"} = configured] = configuration["peers"]
      refute Map.has_key?(configured, "enabled")
    end

    changed =
      request(
        :patch,
        "/v1/peers/out",
        token,
        %{
          "administrative_state" => "enabled",
          "s6a_node_type" => "mme"
        },
        version
      )

    assert changed.status == 400
    changed = request(:patch, "/v1/peers/out", token, %{"s6a_node_type" => "mme"}, version)
    assert changed.status == 200, changed.resp_body
    next = JSON.decode!(changed.resp_body)["version"]

    enabled =
      request(:patch, "/v1/peers/out/status", token, %{"administrative_state" => "enabled"}, next)

    assert enabled.status == 200, enabled.resp_body
    next = JSON.decode!(enabled.resp_body)["version"]
    assert {:ok, bytes} = :opendsc_config.export(next)
    assert [%{"enabled" => true, "s6a_node_type" => "mme"}] = JSON.decode!(bytes)["peers"]

    disabled =
      request(
        :patch,
        "/v1/peers/out/status",
        token,
        %{"administrative_state" => "disabled"},
        next
      )

    assert disabled.status == 200, disabled.resp_body
    next = JSON.decode!(disabled.resp_body)["version"]

    cleared =
      request(
        :patch,
        "/v1/peers/out",
        token,
        %{"s6a_node_type" => nil},
        next
      )

    assert cleared.status == 200, cleared.resp_body
    current = JSON.decode!(cleared.resp_body)["version"]

    public =
      request(:get, "/v1/peers/out", token) |> then(&JSON.decode!(&1.resp_body))

    assert public["administrative_state"] == "disabled"
    refute Map.has_key?(public, "s6a_node_type")

    for fields <- [
          %{"id" => "other"},
          %{"id" => nil},
          %{"diameter_host" => nil},
          %{"operation" => "removePeer"},
          %{"administrative_state" => "invalid"},
          %{"enabled" => false}
        ] do
      assert request(:patch, "/v1/peers/out", token, fields, current).status in [
               400,
               422
             ]

      assert JSON.decode!(request(:get, "/v1/peers/out", token).resp_body) == public
    end

    assert request(:patch, "/v1/peers/out", token, %{}, version).status == 412
    assert_received {:journal, "audit.intent", %{operation: "patchPeerConfiguration"}}

    assert_received {:journal, "audit.outcome",
                     %{operation: "patchPeerConfiguration", result: :success}}
  end

  @tag :peer_mutation_refinement
  test "collection POST is create-only and item DELETE preserves credential authority",
       %{token: token, version: version} do
    start_supervised!(%{id: :opendsc_registry, start: {:opendsc_registry, :start_link, []}})
    start_supervised!({SuccessfulTransport, self()})
    peer = disabled_peer() |> Map.delete("enabled") |> Map.put("administrative_state", "disabled")
    created = request(:post, "/v1/peers", token, peer, version)
    assert created.status == 201, created.resp_body
    next = JSON.decode!(created.resp_body)["version"]
    assert request(:post, "/v1/peers", token, peer, next).status == 409

    cleared = request(:delete, "/v1/peers/out", token, nil, next)
    assert cleared.status == 200, cleared.resp_body

    assert JSON.decode!(request(:get, "/v1/peers", token).resp_body)["items"] == []

    assert_received {:journal, "audit.intent", %{operation: "createPeerConfiguration"}}
    assert_received {:journal, "audit.intent", %{operation: "removePeer"}}
    assert {:ok, %{role: :administrator}} = :opendsc_config.authenticate(token)
  end

  @tag :disabled_peer
  test "peer configuration collection and individual reads agree",
       %{
         token: token,
         version: version
       } do
    collection = request(:get, "/v1/peers", token)
    assert collection.status == 200
    body = JSON.decode!(collection.resp_body)
    single = request(:get, "/v1/peers/out", token)
    peer = JSON.decode!(single.resp_body)
    assert body["items"] == [peer]
    assert get_resp_header(single, "etag") == [~s("#{version}")]
    assert request(:put, "/v1/peers/out", token, peer, version).status == 404
  end

  @tag :named_configuration
  @tag :global_configuration
  test "whole configuration GET round-trips through PUT and POST without changing credentials", %{
    token: token,
    version: version
  } do
    read = request(:get, "/v1/configuration", token)
    assert read.status == 200
    assert get_resp_header(read, "etag") == [~s("#{version}")]
    document = JSON.decode!(read.resp_body)
    refute Map.has_key?(document, "management_users")
    assert Map.has_key?(document, "diameter_timer_sets")
    assert document["global"]["origin_host"] == "opendsc.example.net"
    assert hd(document["partners"])["applications"] == ["s6a", 4_294_967_294]

    for {method, expected, operation} <- [
          {:put, version, "replaceConfiguration"},
          {:post, version + 1, "applyConfiguration"}
        ] do
      reply = request(method, "/v1/configuration", token, document, expected)
      assert reply.status == 200
      assert_received {:audit_observed, "audit.intent", ^operation, _}
      assert_received {:audit_observed, "audit.outcome", ^operation, _}
      assert {:ok, %{role: :administrator}} = :opendsc_config.authenticate(token)
      assert request(method, "/v1/configuration", token, document, expected).status == 412
    end

    assert request(
             :put,
             "/v1/configuration",
             token,
             Map.put(document, "management_users", []),
             version + 2
           ).status == 400

    assert request(:post, "/v1/configuration", token, %{}, version + 2).status == 422
  end

  @tag :global_configuration
  test "global configuration excludes obsolete listener address and port",
       %{token: token, version: version} do
    response = request(:get, "/v1/configuration/global", token)
    assert response.status == 200
    global = JSON.decode!(response.resp_body)
    refute Map.has_key?(global, "listen_address")
    refute Map.has_key?(global, "listen_port")

    assert request(:patch, "/v1/configuration/global", token, %{"listen_port" => 3868}, version).status ==
             422
  end

  @tag :global_configuration
  @tag :timer_peer
  test "global resource reads and writes report enabled peers atomically",
       %{token: token, version: version, primary: primary} do
    before = request(:get, "/v1/configuration", token)
    global = JSON.decode!(before.resp_body)["global"]
    response = request(:get, "/v1/configuration/global", token)
    assert response.status == 200
    assert JSON.decode!(response.resp_body) == global
    assert get_resp_header(response, "etag") == [~s("#{version}")]
    bytes = File.read!(primary)

    for {method, body} <- [
          {:put, Map.put(global, "vendor_id", 0)},
          {:patch, %{"vendor_id" => 0}}
        ] do
      rejected = request(method, "/v1/configuration/global", token, body, version)
      assert rejected.status == 409, rejected.resp_body
      assert JSON.decode!(rejected.resp_body)["enabled_peers"] == ["out"]
      assert File.read!(primary) == bytes
      assert request(:get, "/v1/configuration/global", token).resp_body == response.resp_body
      assert_received {:journal, "audit.intent", _}
      assert_received {:journal, "audit.outcome", _}
      assert request(method, "/v1/configuration/global", token, body, version + 1).status == 412
    end
  end

  @tag :global_configuration
  @tag :disabled_peer
  test "global resource accepts audited replacements and patches and validates requests",
       %{token: token, version: version} do
    global =
      request(:get, "/v1/configuration/global", token) |> Map.fetch!(:resp_body) |> JSON.decode!()

    for {method, body, expected, operation} <- [
          {:put, global, version, "replaceGlobalConfiguration"},
          {:patch, %{"vendor_id" => global["vendor_id"]}, version + 1, "patchGlobalConfiguration"}
        ] do
      reply = request(method, "/v1/configuration/global", token, body, expected)
      assert reply.status == 200, reply.resp_body
      assert_received {:audit_observed, "audit.intent", ^operation, _}
      assert_received {:audit_observed, "audit.outcome", ^operation, _}
      assert request(method, "/v1/configuration/global", token, body, expected).status == 412
    end

    for {method, body} <- [
          {:put, Map.delete(global, "vendor_id")},
          {:patch, %{"vendor_id" => nil}},
          {:patch, %{"unknown" => 1}}
        ] do
      response = request(method, "/v1/configuration/global", token, body, version + 2)
      assert response.status == 422, response.resp_body
    end

    assert request(:put, "/v1/configuration/global", token, global).status == 428

    bad_media =
      conn(:patch, "https://localhost/v1/configuration/global", JSON.encode!(%{"vendor_id" => 1}))
      |> put_req_header("authorization", "Bearer " <> token)
      |> put_req_header("content-type", "application/json")
      |> put_req_header("if-match", ~s("#{version + 2}"))
      |> Router.call(Router.init(provider: Provider))

    assert bad_media.status == 415
    assert JSON.decode!(request(:get, "/v1/configuration/global", token).resp_body) == global

    viewer =
      request(
        :post,
        "/v1/tokens",
        token,
        %{"user_id" => "viewer", "role" => "viewer"},
        version + 2
      )
      |> then(&JSON.decode!(&1.resp_body))

    assert request(:get, "/v1/configuration/global", viewer["token"]).status == 200

    assert request(:patch, "/v1/configuration/global", viewer["token"], %{}, viewer["version"]).status ==
             403
  end

  @tag :global_configuration
  @tag :timer_peer
  test "Diameter globals are preserved and audited changes conflict while peers are enabled",
       %{token: token, version: version, primary: primary} do
    before = request(:get, "/v1/configuration", token)
    document = JSON.decode!(before.resp_body)
    bytes = File.read!(primary)
    changed = put_in(document, ["global", "vendor_id"], 0)

    for {method, body} <- [
          {:put, changed},
          {:post, changed},
          {:patch, %{"global" => %{"vendor_id" => 0}}}
        ] do
      response = request(method, "/v1/configuration", token, body, version)
      assert response.status == 409, response.resp_body
      assert JSON.decode!(response.resp_body)["enabled_peers"] == ["out"]
      assert File.read!(primary) == bytes
      assert request(:get, "/v1/configuration", token).resp_body == before.resp_body
      assert_received {:journal, "audit.intent", _}
      assert_received {:journal, "audit.outcome", _}
    end

    for method <- [:put, :patch] do
      response = request(method, "/v1/configuration", token, %{"global" => nil}, version)
      assert response.status == 422, response.resp_body
      assert File.read!(primary) == bytes
    end

    response =
      request(:put, "/v1/configuration", token, Map.delete(document, "global"), version)

    assert response.status == 200, response.resp_body
    after_document = JSON.decode!(request(:get, "/v1/configuration", token).resp_body)
    assert after_document["global"] == document["global"]
    assert {:ok, %{role: :administrator}} = :opendsc_config.authenticate(token)
  end

  test "whole configuration merge patch is atomic and replaces arrays while preserving credentials",
       %{token: token, version: version} do
    role = %{"realm" => "example.net", "application_id" => "s6a", "role" => "relay"}

    patch = fn body, expected ->
      conn(:patch, "https://localhost/v1/configuration", JSON.encode!(body))
      |> put_req_header("authorization", "Bearer " <> token)
      |> put_req_header("content-type", "application/merge-patch+json")
      |> put_req_header("if-match", ~s("#{expected}"))
      |> Router.call(Router.init(provider: Provider))
    end

    assert patch.(
             %{"sctp_parameter_sets" => %{"edge" => %{"rto_min_ms" => 1000}}, "roles" => [role]},
             version
           ).status ==
             200

    assert patch.(%{"sctp_parameter_sets" => %{"edge" => %{"rto_max_ms" => 5000}}}, version + 1).status ==
             200

    document = JSON.decode!(request(:get, "/v1/configuration", token).resp_body)
    assert document["sctp_parameter_sets"]["edge"]["rto_min_ms"] == 1000
    assert document["sctp_parameter_sets"]["edge"]["rto_max_ms"] == 5000

    assert patch.(%{"sctp_parameter_sets" => %{"edge" => nil}, "roles" => []}, version + 2).status ==
             200

    document = JSON.decode!(request(:get, "/v1/configuration", token).resp_body)
    refute Map.has_key?(document["sctp_parameter_sets"], "edge")
    assert document["roles"] == []
    assert patch.(%{"management_users" => nil}, version + 3).status == 400
    assert patch.(%{"peers" => nil, "roles" => [role]}, version + 3).status == 422
    assert JSON.decode!(request(:get, "/v1/configuration", token).resp_body) == document
    assert patch.(%{"roles" => []}, version + 2).status == 412
    assert {:ok, %{role: :administrator}} = :opendsc_config.authenticate(token)
    assert_received {:audit_observed, "audit.intent", "patchConfiguration", _}

    wrong_type =
      conn(:patch, "https://localhost/v1/configuration", "{}")
      |> put_req_header("authorization", "Bearer " <> token)
      |> put_req_header("content-type", "application/json")
      |> put_req_header("if-match", ~s("#{version + 3}"))
      |> Router.call(Router.init(provider: Provider))

    assert wrong_type.status == 415
  end

  @tag :disabled_peer
  test "whole replacement clears omitted defaults and round-trips over HTTPS CLI",
       %{token: token, version: version} = context do
    options = https(context)
    before = request(:get, "/v1/configuration", token) |> Map.fetch!(:resp_body) |> JSON.decode!()
    with_default = Map.put(before, "default_route", %{"peer_id" => "out"})
    assert request(:put, "/v1/configuration", token, with_default, version).status == 200
    {:ok, input} = StringIO.open(JSON.encode!(before))

    try do
      assert {0, _, ""} =
               OpenDSC.Management.CLI.run(
                 options ++
                   ["--expected-version", to_string(version + 1), "config", "replace"],
                 environment_token: token,
                 input: input
               )
    after
      StringIO.close(input)
    end

    current = JSON.decode!(request(:get, "/v1/configuration", token).resp_body)
    refute Map.has_key?(current, "default_route")

    {:ok, input} = StringIO.open(JSON.encode!(%{"default_route" => %{"peer_id" => "out"}}))

    try do
      assert {0, _, ""} =
               OpenDSC.Management.CLI.run(
                 options ++
                   ["--expected-version", to_string(version + 2), "config", "patch"],
                 environment_token: token,
                 input: input
               )
    after
      StringIO.close(input)
    end

    assert {0, output, ""} =
             OpenDSC.Management.CLI.run(
               options ++ ["config", "show"],
               environment_token: token
             )

    assert JSON.decode!(IO.iodata_to_binary(output))["default_route"]["peers"] != []
    assert {:ok, %{role: :administrator}} = :opendsc_config.authenticate(token)
  end

  test "whole configuration writes retain native cold-change rejection", %{
    token: token,
    version: version,
    primary: primary
  } do
    before = File.read!(primary)
    configuration = JSON.decode!(request(:get, "/v1/configuration", token).resp_body)

    backends = [
      %{
        "id" => "cold",
        "module" => "opendsc_app",
        "local_identity" => "backend.example.net",
        "applications" => ["s6a"]
      }
    ]

    for method <- [:put, :post, :patch] do
      body =
        if method == :patch,
          do: %{"backends" => backends},
          else: Map.put(configuration, "backends", backends)

      reply =
        conn(method, "https://localhost/v1/configuration", JSON.encode!(body))
        |> put_req_header("authorization", "Bearer " <> token)
        |> put_req_header(
          "content-type",
          if(method == :patch, do: "application/merge-patch+json", else: "application/json")
        )
        |> put_req_header("if-match", ~s("#{version}"))
        |> Router.call(Router.init(provider: Provider))

      assert reply.status == 409
      assert JSON.decode!(reply.resp_body)["code"] == "restart_required"
      assert File.read!(primary) == before
    end
  end

  test "removed peer collection methods cannot change native state", %{
    token: token,
    version: version
  } do
    start_supervised!(%{id: :opendsc_registry, start: {:opendsc_registry, :start_link, []}})
    start_supervised!({SuccessfulTransport, self()})
    peer = public_disabled_peer()

    assert {:ok, before} = :opendsc_config.backup_snapshot()

    for {method, body} <- [
          {:post, peer},
          {:put, %{"peers" => [peer]}}
        ] do
      reply = request(method, "/v1/peers/configuration", token, body, version)
      assert reply.status == 404, reply.resp_body
      assert {:ok, ^before} = :opendsc_config.backup_snapshot()
    end

    refute_received {:transport_added, _}
    refute_received {:transport_removed, _}
  end

  @tag :disabled_peer
  test "route creation, errors and version-bound pages", %{token: token, version: version} do
    first = %{"id" => "route one", "realm" => "one.example.net", "peer_id" => "out"}
    second = %{"id" => "route/two", "realm" => "two.example.net", "peer_id" => "out"}

    created = request(:post, "/v1/routes", token, first, version)
    assert created.status == 201
    assert get_resp_header(created, "location") == ["/v1/routes/route%20one"]
    assert_received {:audit_observed, "audit.intent", "addRoute", _}
    assert_received {:audit_observed, "audit.outcome", "addRoute", _}
    item = request(:get, "/v1/routes/route%20one", token)
    assert item.status == 200
    assert JSON.decode!(item.resp_body)["id"] == "route one"
    assert get_resp_header(item, "etag") == [~s("#{version + 1}")]
    assert request(:post, "/v1/routes", token, first, version + 1).status == 409

    for invalid <- [
          %{"id" => "invalid", "realm" => "invalid.example.net"},
          %{"id" => "invalid", "realm" => "invalid.example.net", "peers" => []},
          first |> Map.put("id", "invalid") |> Map.put("peers", [%{"peer_id" => "out"}]),
          first
          |> Map.put("id", "invalid")
          |> Map.put("match", %{"operator" => "exists", "path" => ["Session-Id"]})
        ] do
      assert request(:post, "/v1/routes", token, invalid, version + 1).status == 422
    end

    second_created = request(:post, "/v1/routes", token, second, version + 1)
    assert second_created.status == 201
    assert get_resp_header(second_created, "location") == ["/v1/routes/route%2Ftwo"]
    assert request(:get, "/v1/routes/route%2Ftwo", token).status == 200

    assert request(
             :put,
             "/v1/routes/missing",
             token,
             Map.put(first, "id", "missing"),
             version + 2
           ).status == 404

    assert request(:delete, "/v1/routes/missing", token, nil, version + 2).status == 404

    page = request(:get, "/v1/routes?limit=1", token)
    assert page.status == 200
    assert request(:get, "/v1/routes?limit=0", token).status == 400
    assert request(:get, "/v1/routes?cursor=invalid", token).status == 400

    assert %{"version" => current, "items" => [%{"id" => "route one"}], "next_cursor" => cursor} =
             JSON.decode!(page.resp_body)

    assert current == version + 2
    assert get_resp_header(page, "etag") == []

    next = request(:get, "/v1/routes?limit=1&cursor=" <> cursor, token)

    assert %{"items" => [%{"id" => "route/two"}], "next_cursor" => nil} =
             JSON.decode!(next.resp_body)

    assert request(:delete, "/v1/routes/route%2Ftwo", token, nil, current).status == 200
    assert request(:get, "/v1/routes?limit=1&cursor=" <> cursor, token).status == 412
  end

  @tag :disabled_peer
  test "legacy routes can be assigned IDs by replacement and single routes mutate", %{
    token: token,
    version: version
  } do
    route = %{"realm" => "other.example.net", "peer_id" => "out"}
    assert {:ok, initial} = :opendsc_config.backup_snapshot()
    assert request(:put, "/v1/routes", token, %{"routes" => [route]}, version).status == 404
    assert {:ok, ^initial} = :opendsc_config.backup_snapshot()

    assert request(:patch, "/v1/configuration", token, %{"routes" => [route]}, version).status ==
             200

    previous =
      request(:get, "/v1/configuration/versions/#{version + 1}", token)
      |> Map.fetch!(:resp_body)
      |> JSON.decode!()

    assert {:ok, before} = :opendsc_config.backup_snapshot()
    assert request(:post, "/v1/routes/migrate-ids", token, nil, version + 1).status == 404
    assert {:ok, ^before} = :opendsc_config.backup_snapshot()

    identified = Map.put(route, "id", "legacy-route")

    assert request(:patch, "/v1/configuration", token, %{"routes" => [identified]}, version + 1).status ==
             200

    routes = request(:get, "/v1/routes", token) |> Map.fetch!(:resp_body) |> JSON.decode!()
    assert [%{"id" => "legacy-route"} = migrated] = routes["items"]
    id = "legacy-route"

    assert JSON.decode!(
             request(:get, "/v1/configuration/versions/#{version + 1}", token).resp_body
           ) ==
             previous

    assert JSON.decode!(request(:get, "/v1/routes/" <> id, token).resp_body) == migrated

    assert request(
             :put,
             "/v1/routes/" <> id,
             token,
             Map.put(migrated, "id", "other"),
             version + 2
           ).status == 422

    replacement = Map.put(migrated, "realm", "changed.example.net")
    assert request(:put, "/v1/routes/" <> id, token, replacement, version + 2).status == 200
    assert request(:delete, "/v1/routes/" <> id, token, nil, version + 3).status == 200
    assert request(:get, "/v1/routes/" <> id, token).status == 404
  end

  test "collection clears use distinct audited commands", %{token: token, version: version} do
    assert {:ok, initial} = :opendsc_config.backup_snapshot()
    assert request(:delete, "/v1/routes", token, nil, version).status == 404
    assert {:ok, ^initial} = :opendsc_config.backup_snapshot()

    for {path, operation, expected} <- [
          {"/v1/backend-bindings", "clearBackendBindings", version}
        ] do
      assert request(:delete, path, token, nil, expected).status == 200
      assert_received {:audit_observed, "audit.intent", ^operation, _}
      assert_received {:audit_observed, "audit.outcome", ^operation, _}
      assert request(:delete, path, token, nil, expected).status == 412
    end
  end

  test "identified screening partners can be added, read, patched and removed", %{
    token: token,
    version: version
  } do
    partner = %{"id" => "p1", "on_reject" => %{"action" => "discard"}}
    path = "/v1/policies/screening/partners"
    created = request(:post, path, token, partner, version)
    assert created.status == 201
    assert get_resp_header(created, "location") == [path <> "/p1"]
    assert_received {:audit_observed, "audit.intent", "addScreeningPartner", _}
    assert request(:get, path <> "/p1", token).status == 200
    assert JSON.decode!(request(:get, path, token).resp_body)["items"] != []

    assert request(:patch, path <> "/p1", token, %{"screening_mode" => "enforce"}, version + 1).status ==
             200

    assert request(:delete, path <> "/p1", token, nil, version + 2).status == 200
    assert request(:get, path <> "/p1", token).status == 404
  end

  test "screening partner locations encode identities and audit failure blocks patches",
       %{token: token, version: version} do
    id = "../partner?x#y"
    partner = %{"id" => id, "on_reject" => %{"action" => "discard"}}
    created = request(:post, "/v1/policies/screening/partners", token, partner, version)
    assert created.status == 201

    assert [location] = get_resp_header(created, "location")
    assert location == "/v1/policies/screening/partners/%2E%2E%2Fpartner%3Fx%23y"
    assert JSON.decode!(request(:get, location, token).resp_body)["id"] == id
    assert {:ok, before} = :opendsc_config.backup_snapshot()

    stop_supervised!(:opendsc_audit)
    failed = request(:patch, location, token, %{"screening_mode" => "enforce"}, version + 1)
    assert failed.status == 503
    assert JSON.decode!(failed.resp_body)["code"] == "audit_unavailable"
    assert {:ok, ^before} = :opendsc_config.backup_snapshot()
  end

  test "screening roles use a case-insensitive realm and named or numeric application ID",
       %{
         token: token,
         version: version
       } = context do
    path = "/v1/policies/screening/roles"
    role = %{"realm" => "example.net", "application_id" => "s6a", "role" => "relay"}
    created = request(:post, path, token, role, version)
    assert created.status == 201
    assert get_resp_header(created, "location") == [path <> "/example%2Enet/16777251"]
    read = request(:get, path <> "/EXAMPLE.NET/16777251", token)
    assert read.status == 200
    assert JSON.decode!(read.resp_body)["application_id"] == "s6a"

    assert {0, output, ""} =
             OpenDSC.Management.CLI.run(
               https(context) ++ ["roles", "get", "EXAMPLE.NET", "s6d"],
               environment_token: token
             )

    assert JSON.decode!(IO.iodata_to_binary(output))["application_id"] == "s6a"
    assert request(:get, path <> "/example.net/no-such-app", token).status == 400

    assert request(:patch, path <> "/example.net/s6a", token, %{"role" => "invalid"}, version + 1).status ==
             422

    assert request(:patch, path <> "/example.net/s6a", token, %{"role" => "proxy"}, version).status ==
             412

    update = request(:patch, path <> "/example.net/S6D", token, %{"role" => "proxy"}, version + 1)
    assert update.status == 200
    assert_received {:audit_observed, "audit.intent", "updateScreeningRole", _}
    assert request(:delete, path <> "/example.net/s6a", token, nil, version + 2).status == 200
    assert request(:get, path <> "/example.net/s6a", token).status == 404
  end

  test "screening patches merge nested objects, replace arrays and remove optional fields atomically",
       %{token: token, version: version} do
    path = "/v1/policies/screening/partners/p1"

    partner = %{
      "id" => "p1",
      "applications" => ["s6a"],
      "screening_mode" => "enforce",
      "on_reject" => %{"action" => "answer", "result_code" => 3003}
    }

    assert request(:post, "/v1/policies/screening/partners", token, partner, version).status ==
             201

    patch = %{
      "applications" => [],
      "screening_mode" => nil,
      "on_reject" => %{"result_code" => 5003}
    }

    assert request(:patch, path, token, patch, version + 1).status == 200
    read = request(:get, path, token)
    result = JSON.decode!(read.resp_body)
    assert result["id"] == "p1"
    assert result["applications"] == []
    refute Map.has_key?(result, "screening_mode")
    assert result["on_reject"] == %{"action" => "answer", "result_code" => 5003}
    assert get_resp_header(read, "etag") == [~s("#{version + 2}")]
    assert_received {:audit_observed, "audit.intent", "updateScreeningPartner", _}

    assert request(
             :patch,
             path,
             token,
             %{"on_reject" => %{"action" => "discard", "result_code" => nil}},
             version + 2
           ).status == 200

    assert JSON.decode!(request(:get, path, token).resp_body)["on_reject"] == %{
             "action" => "discard"
           }

    assert {:ok, before} = :opendsc_config.backup_snapshot()

    for invalid <- [%{"id" => "other"}, %{"unknown" => true}, %{"on_reject" => nil}] do
      assert request(:patch, path, token, invalid, version + 3).status == 422
      assert {:ok, ^before} = :opendsc_config.backup_snapshot()
    end

    assert request(:patch, path, token, %{}, version + 1).status == 412

    wrong_media =
      conn(:patch, "https://localhost" <> path, "{}")
      |> put_req_header("authorization", "Bearer " <> token)
      |> put_req_header("if-match", ~s("#{version + 3}"))
      |> put_req_header("content-type", "application/json")
      |> Router.call(Router.init(provider: Provider))

    assert wrong_media.status == 415
    assert {:ok, ^before} = :opendsc_config.backup_snapshot()
  end

  @tag :disabled_peer
  test "screening duplicate identities and missing items have consistent errors",
       %{token: token, version: version} do
    partners = "/v1/policies/screening/partners"
    roles = "/v1/policies/screening/roles"
    partner = %{"id" => "p1", "peer_ids" => ["out"], "on_reject" => %{"action" => "discard"}}
    role = %{"realm" => "EXAMPLE.NET", "application_id" => "s6d", "role" => "relay"}
    assert request(:post, partners, token, partner, version).status == 201
    assert request(:post, partners, token, partner, version + 1).status == 409

    assert request(:post, partners, token, Map.put(partner, "id", "p2"), version + 1).status ==
             409

    assert request(:post, roles, token, role, version + 1).status == 201

    assert request(
             :post,
             roles,
             token,
             Map.merge(role, %{"realm" => "example.net", "application_id" => 16_777_251}),
             version + 2
           ).status == 409

    assert {:ok, before} = :opendsc_config.backup_snapshot()

    for path <- [partners <> "/missing", roles <> "/missing.net/s6a"],
        method <- [:get, :patch, :delete] do
      body = if method == :patch, do: %{}, else: nil
      assert request(method, path, token, body, version + 2).status == 404
    end

    for patch <- [%{"realm" => "other.net"}, %{"application_id" => "s13"}, %{"role" => nil}] do
      assert request(:patch, roles <> "/example.net/s6a", token, patch, version + 2).status == 422
    end

    assert {:ok, ^before} = :opendsc_config.backup_snapshot()
  end

  test "screening collections paginate at one version and reject stale continuations",
       %{token: token, version: version} do
    for {collection, items} <- [
          {"partners",
           for(id <- ~w(a b c), do: %{"id" => id, "on_reject" => %{"action" => "discard"}})},
          {"roles",
           for(
             realm <- ~w(a.net b.net c.net),
             do: %{"realm" => realm, "application_id" => "s6a", "role" => "relay"}
           )}
        ] do
      assert {:ok, %{version: current}} = :opendsc_config.management_status()

      assert request(:patch, "/v1/configuration", token, %{collection => items}, current).status ==
               200

      path = "/v1/policies/screening/" <> collection
      response = request(:get, path <> "?limit=2", token)
      assert response.status == 200
      assert get_resp_header(response, "etag") == []
      first = JSON.decode!(response.resp_body)
      assert length(first["items"]) == 2
      assert first["version"] > version
      next = request(:get, path <> "?limit=2&cursor=" <> first["next_cursor"], token)
      assert next.status == 200

      assert %{"items" => [_], "next_cursor" => nil, "version" => page_version} =
               JSON.decode!(next.resp_body)

      assert page_version == first["version"]

      assert request(:patch, "/v1/configuration", token, %{collection => []}, page_version).status ==
               200

      assert request(:get, path <> "?cursor=" <> first["next_cursor"], token).status == 412
      assert request(:get, path <> "?cursor=invalid", token).status == 400
    end
  end

  test "HTTPS CLI screening patches preserve fields and aliases with the same audited native outcomes",
       %{token: token, version: version} = context do
    partner = %{"id" => "p1", "on_reject" => %{"action" => "answer", "result_code" => 3003}}
    role = %{"realm" => "example.net", "application_id" => "s6a", "role" => "relay"}

    assert request(:post, "/v1/policies/screening/partners", token, partner, version).status ==
             201

    assert request(:post, "/v1/policies/screening/roles", token, role, version + 1).status ==
             201

    options = https(context)

    for {command, patch, expected, operation} <- [
          {~w(partners update p1), %{"on_reject" => %{"result_code" => 5003}}, version + 2,
           "updateScreeningPartner"},
          {~w(roles update EXAMPLE.NET s6d), %{"role" => "proxy"}, version + 3,
           "updateScreeningRole"}
        ] do
      {:ok, input} = StringIO.open(JSON.encode!(patch))

      try do
        assert {0, output, ""} =
                 OpenDSC.Management.CLI.run(
                   options ++ ["--expected-version", to_string(expected)] ++ command,
                   environment_token: token,
                   input: input
                 )

        assert JSON.decode!(IO.iodata_to_binary(output))["version"] == expected + 1
      after
        StringIO.close(input)
      end

      assert_received {:audit_observed, "audit.intent", ^operation, _}
      assert_received {:audit_observed, "audit.outcome", ^operation, _}
    end

    assert JSON.decode!(request(:get, "/v1/policies/screening/partners/p1", token).resp_body)[
             "on_reject"
           ] ==
             %{"action" => "answer", "result_code" => 5003}

    assert JSON.decode!(
             request(:get, "/v1/policies/screening/roles/example.net/16777251", token).resp_body
           )["role"] == "proxy"

    assert {0, output, ""} =
             OpenDSC.Management.CLI.run(options ++ ~w(partners list --limit 1),
               environment_token: token
             )

    assert %{"items" => [_], "version" => current, "next_cursor" => nil} =
             JSON.decode!(IO.iodata_to_binary(output))

    assert current == version + 4
  end

  test "removed screening aggregate, collection mutations and item PUT cannot change configuration",
       %{token: token} do
    assert {:ok, before} = :opendsc_config.backup_snapshot()

    for {path, methods} <- [
          {"/v1/policies/screening", [:get, :put, :patch, :delete]},
          {"/v1/policies/screening/partners", [:put, :patch, :delete]},
          {"/v1/policies/screening/roles", [:put, :patch, :delete]},
          {"/v1/policies/screening/partners/p1", [:put]},
          {"/v1/policies/screening/roles/example.net/s6a", [:put]}
        ],
        method <- methods do
      assert request(method, path, token).status == 404
    end

    assert {:ok, ^before} = :opendsc_config.backup_snapshot()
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
    outbound = public_disabled_peer()

    inbound =
      outbound
      |> Map.delete("port")
      |> Map.put("direction", "inbound")

    for peer <- [
          Map.delete(inbound, "local_port"),
          inbound,
          Map.put(outbound, "listener_id", "legacy")
        ] do
      peer = peer |> Map.delete("enabled") |> Map.put("administrative_state", "disabled")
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
    assert get_resp_header(read, "etag") == []

    assert %{"items" => [], "version" => ^version, "next_cursor" => nil} =
             JSON.decode!(read.resp_body)

    reply = request(:patch, "/v1/configuration", token, %{"routes" => []}, version)
    assert reply.status == 200
    assert %{"version" => next, "persisted" => true} = JSON.decode!(reply.resp_body)
    assert next > version
    assert JSON.decode!(File.read!(primary))["version"] == next
    assert {:ok, _} = :opendsc_config.authenticate(token)
    assert_received {:journal, "audit.intent", %{operation: "patchConfiguration"}}
    assert_received {:journal, "audit.outcome", %{result: :success}}

    stale = request(:patch, "/v1/configuration", token, %{"routes" => []}, version)
    assert stale.status == 412
    assert JSON.decode!(stale.resp_body)["current_version"] == next

    invalid = request(:patch, "/v1/configuration", token, %{"routes" => false}, next)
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

    assert JSON.decode!(read.resp_body) == %{
             "version" => version,
             "items" => [],
             "next_cursor" => nil
           }

    added = request(:post, "/v1/backend-bindings", token, backend, version)
    assert added.status == 409
    assert JSON.decode!(added.resp_body)["code"] == "restart_required"
    assert get_resp_header(added, "location") == []
    assert_received {:audit_observed, "audit.intent", "addBackendBinding", _}
    assert request(:get, "/v1/backend-bindings/hss", token).status == 404
  end

  @tag :backend_binding
  test "backend runtime PATCH and HTTPS CLI preserve defaults and native audit/version fences",
       %{token: token, version: version, primary: primary} = context do
    before = request(:get, "/v1/backend-bindings/hss", token)
    assert before.status == 200
    assert JSON.decode!(before.resp_body)["applications"] == ["s6a"]
    assert get_resp_header(before, "etag") == [~s("#{version}")]
    patch = %{"alarm_raise_count" => 8, "alarm_clear_count" => 3}
    assert request(:patch, "/v1/backend-bindings/hss", token, patch).status == 428
    reply = request(:patch, "/v1/backend-bindings/hss", token, patch, version)
    assert reply.status == 200, reply.resp_body
    assert JSON.decode!(reply.resp_body)["version"] == version + 1
    operation_id = JSON.decode!(reply.resp_body)["operation_id"]
    next_version = version + 1

    assert_received {:journal, "audit.intent",
                     %{
                       operation: "patchBackendBinding",
                       operation_id: ^operation_id,
                       version: ^version
                     }}

    assert_received {:journal, "audit.outcome",
                     %{
                       operation: "patchBackendBinding",
                       operation_id: ^operation_id,
                       version: ^next_version,
                       result: :success
                     }}

    applied = request(:get, "/v1/backend-bindings/hss", token)
    assert JSON.decode!(applied.resp_body)["answer_timeout_ms"] == 2000
    unchanged = File.read!(primary)

    for fields <- [
          %{},
          %{"id" => "other"},
          %{"applications" => ["s6a"]},
          %{"module" => "opendsc_config"},
          %{"alarm_clear_count" => 8},
          %{"answer_timeout_ms" => 99}
        ] do
      failure = request(:patch, "/v1/backend-bindings/hss", token, fields, version + 1)
      assert failure.status in [400, 422], failure.resp_body
      assert File.read!(primary) == unchanged
    end

    assert request(:patch, "/v1/backend-bindings/hss", token, patch, version).status == 412

    assert request(:patch, "/v1/backend-bindings/missing", token, patch, version + 1).status ==
             404

    binding = JSON.decode!(applied.resp_body)

    assert request(
             :put,
             "/v1/backend-bindings/missing",
             token,
             Map.put(binding, "id", "missing"),
             version + 1
           ).status == 404

    assert request(:delete, "/v1/backend-bindings/missing", token, nil, version + 1).status == 404
    assert request(:post, "/v1/backend-bindings", token, binding, version + 1).status == 409
    assert File.read!(primary) == unchanged

    page = request(:get, "/v1/backend-bindings?limit=1", token)
    assert JSON.decode!(page.resp_body)["items"] == [JSON.decode!(applied.resp_body)]
    options = https(context)
    {:ok, input} = StringIO.open(JSON.encode!(%{"answer_timeout_ms" => nil}))

    try do
      assert {0, output, ""} =
               OpenDSC.Management.CLI.run(
                 options ++
                   ["--expected-version", to_string(version + 1), "backends", "patch", "hss"],
                 environment_token: token,
                 input: input
               )

      assert JSON.decode!(IO.iodata_to_binary(output))["version"] == version + 2
    after
      StringIO.close(input)
    end

    reset = request(:get, "/v1/backend-bindings/hss", token)
    assert JSON.decode!(reset.resp_body)["answer_timeout_ms"] == 1000
    assert JSON.decode!(reset.resp_body)["alarm_raise_count"] == 8
    {:ok, stored} = File.read!(primary) |> JSON.decode()
    assert hd(stored["backends"])["applications"] == [16_777_251]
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
      "administrative_state" => "disabled"
    }

    added = request(:post, "/v1/peers", token, peer, version)
    assert added.status == 201
    add_result = JSON.decode!(added.resp_body)
    assert add_result["persisted"]
    assert add_result["version"] > version
    assert {:ok, added_bytes} = :opendsc_config.export(add_result["version"])

    assert [%{"id" => "out", "enabled" => false, "local_port" => 0}] =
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
            ["--expected-version", Integer.to_string(removed["version"])] ++ ~w(peers create),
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

    for operation <- [
          "createPeerConfiguration",
          "removePeer",
          "createPeerConfiguration",
          "removePeer"
        ] do
      assert_received {:journal, "audit.intent", %{operation: ^operation}}
      assert_received {:journal, "audit.outcome", %{operation: ^operation, result: :success}}
    end

    refute_received {:transport_added, _}
    assert_received {:transport_removed, "out"}
    assert_received {:transport_removed, "out"}
  end

  @tag :timer_peer
  @tag :disabled_timer_peer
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
             :patch,
             "/v1/peers/out",
             issued["token"],
             %{"diameter_timer_set" => nil},
             issued["version"]
           ).status == 403

    cleared =
      request(
        :patch,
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
    refute cleared_peer["enabled"]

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
    assert_received {:transport_removed, "out"}
    refute_received {:transport_added, _}

    assert request(
             :patch,
             "/v1/peers/out",
             admin,
             %{"id" => "other"},
             cli_result["version"]
           ).status == 422

    assert request(
             :patch,
             "/v1/peers/out",
             admin,
             %{"diameter_timer_set" => "missing"},
             cli_result["version"]
           ).status == 422

    assert request(
             :patch,
             "/v1/peers/out",
             admin,
             %{"s6a_node_type" => "mme"},
             version
           ).status == 412

    assert_received {:journal, "audit.intent", %{operation: "patchPeerConfiguration"}}

    assert_received {:journal, "audit.outcome",
                     %{operation: "patchPeerConfiguration", result: :success}}

    assert_received {:journal, "audit.intent", %{operation: "patchPeerConfiguration"}}

    assert_received {:journal, "audit.outcome",
                     %{operation: "patchPeerConfiguration", result: :success}}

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
        :patch,
        "/v1/configuration",
        token,
        %{"routes" => [], "default_route" => default_route},
        version
      )

    assert installed.status == 200, installed.resp_body
    installed_result = JSON.decode!(installed.resp_body)
    assert {:ok, installed_bytes} = :opendsc_config.export(installed_result["version"])

    assert %{"peers" => [%{"peer_id" => "out"}]} =
             JSON.decode!(installed_bytes)["default_route"]

    assert %{"default_route" => %{"peers" => [%{"peer_id" => "out"}]}} =
             JSON.decode!(request(:get, "/v1/routes", token).resp_body)

    preserved =
      request(
        :patch,
        "/v1/configuration",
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
        :patch,
        "/v1/configuration",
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
                     ~w(config patch),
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
                     ~w(config patch),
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

    assert %{"items" => [], "next_cursor" => nil} =
             JSON.decode!(request(:get, "/v1/routes", token).resp_body)

    stale =
      request(
        :patch,
        "/v1/configuration",
        token,
        %{"routes" => [], "default_route" => nil},
        cli_installed["version"]
      )

    assert stale.status == 412

    for _ <- 1..5 do
      assert_received {:journal, "audit.intent", %{operation: "patchConfiguration"}}

      assert_received {:journal, "audit.outcome",
                       %{operation: "patchConfiguration", result: :success}}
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
      request(
        :patch,
        "/v1/peers/out/status",
        token,
        %{"administrative_state" => "enabled"},
        version
      )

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
      {:patch, "/v1/configuration", %{"routes" => []}},
      {:patch, "/v1/configuration", %{"partners" => [], "roles" => []}}
    ]

    replies =
      Task.async_stream(requests, fn {method, path, body} ->
        request(method, path, token, body, version).status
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

    changed = request(:patch, "/v1/configuration", admin, %{"routes" => []}, current)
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
    changed = request(:patch, "/v1/configuration", admin, %{"routes" => []}, target)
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
      diameter_file: String.to_charlist(primary),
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

  @tag :disabled_peer
  test "topology settings and peer lifecycle normalize names and preserve unrelated configuration",
       %{token: token, version: version} do
    root = "/v1/policies/topology-hiding"
    collection = root <> "/peers"
    item = collection <> "/out"

    policy = %{
      "peer_id" => "out",
      "partner_facing_realm" => "partner.example.net",
      "max_host_retention_days" => 7,
      "applications" => %{"s6d" => %{"commands" => ["ulr", 318]}}
    }

    read = request(:get, root, token)
    assert read.status == 200
    assert JSON.decode!(read.resp_body)["retention_days"] == 30
    refute Map.has_key?(JSON.decode!(read.resp_body), "partners")
    assert get_resp_header(read, "etag") == [~s("#{version}")]
    assert request(:put, root, token, %{}, version).status == 404
    assert request(:post, collection, token, policy).status == 428
    created = request(:post, collection, token, policy, version)
    assert created.status == 201
    assert get_resp_header(created, "location") == [item]
    assert get_resp_header(created, "etag") == []
    assert_received {:audit_observed, "audit.intent", "addTopologyHidingPeer", _}
    assert_received {:audit_observed, "audit.outcome", "addTopologyHidingPeer", _}

    duplicate = request(:post, collection, token, policy, version + 1)
    assert duplicate.status == 409
    assert request(:get, item <> "?unexpected=1", token).status == 400
    assert request(:get, collection <> "/missing", token).status == 404
    assert request(:patch, collection <> "/missing", token, %{}, version + 1).status == 404
    assert request(:delete, collection <> "/missing", token, nil, version + 1).status == 404

    response = request(:get, item, token)
    assert response.status == 200
    body = JSON.decode!(response.resp_body)

    assert body["applications"] == %{
             "s6a" => %{"ingress" => false, "egress" => false, "commands" => ["ULR", "AIR"]}
           }

    assert request(:patch, item, token, %{"peer_id" => "other"}, version + 1).status == 422
    assert request(:patch, item, token, %{"typo" => 1}, version + 1).status == 422
    assert request(:patch, item, token, %{"typo" => nil}, version + 1).status == 422

    assert request(:patch, item, token, %{"applications" => %{"s13" => nil}}, version + 1).status ==
             422

    assert request(
             :patch,
             item,
             token,
             %{"applications" => %{"s6a" => %{"typo" => nil}}},
             version + 1
           ).status == 422

    assert request(:patch, root, token, %{"partners" => %{}}, version + 1).status == 422

    assert request(:patch, root, token, %{"resolution_alarm" => %{"typo" => nil}}, version + 1).status ==
             422

    assert request(:patch, root, token, %{"retention_days" => 7}, version + 1).status == 422

    patch = %{"applications" => %{"16777251" => %{"commands" => []}}}
    assert request(:patch, item, token, patch, version + 1).status == 200

    assert get_in(
             JSON.decode!(request(:get, item, token).resp_body),
             ["applications", "s6a", "commands"]
           ) == []

    patch = %{"applications" => %{"S6D" => %{"commands" => nil}}}
    assert request(:patch, item, token, patch, version + 2).status == 200
    body = JSON.decode!(request(:get, item, token).resp_body)
    refute Map.has_key?(body["applications"]["s6a"], "commands")
    assert body["partner_facing_realm"] == policy["partner_facing_realm"]

    unavailable =
      request(
        :patch,
        item,
        token,
        %{"applications" => %{"s6a" => %{"egress" => true}}},
        version + 3
      )

    assert unavailable.status == 503

    scoped =
      request(
        :patch,
        item,
        token,
        %{"applications" => %{"s6a" => %{"egress" => true, "commands" => ["ULR"]}}},
        version + 3
      )

    assert scoped.status == 503
    assert JSON.decode!(scoped.resp_body)["code"] == "unsupported_capability"

    assert JSON.decode!(request(:get, item, token).resp_body)["applications"]["s6a"]["egress"] ==
             false

    assert request(
             :patch,
             root,
             token,
             %{"resolution_alarm" => %{"raise_count" => 8}},
             version + 3
           ).status == 200

    global = JSON.decode!(request(:get, root, token).resp_body)

    assert global["resolution_alarm"] == %{
             "raise_count" => 8,
             "clear_count" => 2,
             "window_seconds" => 60
           }

    page = request(:get, collection <> "?limit=1", token)
    assert get_resp_header(page, "etag") == []

    assert %{"items" => [%{"peer_id" => "out"}], "next_cursor" => nil} =
             JSON.decode!(page.resp_body)

    assert request(:delete, item, token, nil, version).status == 412
    assert request(:delete, item, token, nil, version + 4).status == 200
    assert request(:get, item, token).status == 404
    assert JSON.decode!(request(:get, root, token).resp_body) == global
    assert {:ok, %{primary: primary}} = :opendsc_config.backup_snapshot()
    assert [%{"id" => "out"}] = JSON.decode!(primary)["peers"]
  end

  @tag :disabled_peer
  test "topology HTTPS CLI uses the same native peer commands and global patches",
       %{token: token, version: version} = context do
    options = https(context)

    policy = %{
      "peer_id" => "out",
      "partner_facing_realm" => "partner.example",
      "max_host_retention_days" => 7,
      "applications" => %{"s6a" => %{"commands" => ["ULR"]}}
    }

    for {command, input, current} <- [
          {~w(topology add), policy, version},
          {~w(topology update out), %{"applications" => %{"s6d" => %{"commands" => [318]}}},
           version + 1},
          {~w(topology patch), %{"retention_days" => 40}, version + 2}
        ] do
      {:ok, stdin} = StringIO.open(JSON.encode!(input))

      try do
        assert {0, output, ""} =
                 OpenDSC.Management.CLI.run(
                   options ++ ["--expected-version", to_string(current)] ++ command,
                   environment_token: token,
                   input: stdin
                 )

        assert JSON.decode!(IO.iodata_to_binary(output))["version"] == current + 1
      after
        StringIO.close(stdin)
      end
    end

    assert {0, output, ""} =
             OpenDSC.Management.CLI.run(options ++ ~w(topology get out),
               environment_token: token
             )

    assert get_in(
             JSON.decode!(IO.iodata_to_binary(output)),
             ["applications", "s6a", "commands"]
           ) == ["AIR"]

    assert {0, _, ""} =
             OpenDSC.Management.CLI.run(
               options ++
                 ["--expected-version", to_string(version + 3)] ++ ~w(topology remove out),
               environment_token: token
             )
  end

  @tag :disabled_peer
  test "topology pagination is version-bound and global null resets native defaults",
       %{token: token, version: version} do
    start_supervised!(%{id: :opendsc_registry, start: {:opendsc_registry, :start_link, []}})
    start_supervised!({SuccessfulTransport, self()})
    root = "/v1/policies/topology-hiding"

    peers =
      Enum.map(~w(a out z), fn id ->
        public_disabled_peer()
        |> Map.put("id", id)
        |> Map.put("diameter_host", id <> ".example.net")
      end)

    policies =
      Map.new(~w(a out z), fn id ->
        {id, %{"partner_facing_realm" => "partner.example", "max_host_retention_days" => 7}}
      end)

    assert request(
             :patch,
             "/v1/configuration",
             token,
             %{"peers" => peers, "topology_hiding" => %{"partners" => policies}},
             version
           ).status == 200

    page = request(:get, root <> "/peers?limit=2", token)
    assert page.status == 200
    assert get_resp_header(page, "etag") == []

    assert %{"items" => [%{"peer_id" => "a"}, %{"peer_id" => "out"}], "next_cursor" => cursor} =
             JSON.decode!(page.resp_body)

    assert is_binary(cursor)
    next = request(:get, root <> "/peers?limit=2&cursor=" <> cursor, token)

    assert %{"items" => [%{"peer_id" => "z"}], "next_cursor" => nil} =
             JSON.decode!(next.resp_body)

    assert request(:get, root <> "/peers?limit=101", token).status == 400
    assert request(:get, root <> "/peers?cursor=invalid", token).status == 400

    assert request(:patch, root, token, %{"retention_days" => 40}, version + 1).status == 200
    assert request(:get, root <> "/peers?cursor=" <> cursor, token).status == 412

    assert request(
             :patch,
             root,
             token,
             %{"retention_days" => nil, "resolution_alarm" => nil},
             version + 2
           ).status == 200

    global = JSON.decode!(request(:get, root, token).resp_body)

    assert global == %{
             "retention_days" => 30,
             "resolution_alarm" => %{
               "raise_count" => 5,
               "clear_count" => 2,
               "window_seconds" => 60
             }
           }

    path = root <> "/peers/out"

    assert request(:patch, path, token, %{"partner_facing_realm" => nil}, version + 3).status ==
             422

    assert request(
             :patch,
             path,
             token,
             %{"applications" => %{"s6a" => %{}, "16777251" => %{}}},
             version + 3
           ).status == 422

    assert request(:patch, path, token, %{"applications" => nil}, version + 3).status == 200
    assert JSON.decode!(request(:get, path, token).resp_body)["applications"] == %{}
  end

  test "topology encoded identities round-trip and audit loss prevents every mutation",
       %{token: token, version: version} do
    start_supervised!(%{id: :opendsc_registry, start: {:opendsc_registry, :start_link, []}})
    start_supervised!({SuccessfulTransport, self()})
    id = "../peer?x#y"
    peer = public_disabled_peer() |> Map.put("id", id)

    assert request(:patch, "/v1/configuration", token, %{"peers" => [peer]}, version).status ==
             200

    root = "/v1/policies/topology-hiding"
    collection = root <> "/peers"

    body = %{
      "peer_id" => id,
      "partner_facing_realm" => "partner.example",
      "max_host_retention_days" => 7
    }

    created = request(:post, collection, token, body, version + 1)
    assert created.status == 201
    assert [location] = get_resp_header(created, "location")
    assert location == collection <> "/%2E%2E%2Fpeer%3Fx%23y"
    assert JSON.decode!(request(:get, location, token).resp_body)["peer_id"] == id
    assert {:ok, before} = :opendsc_config.backup_snapshot()
    stop_supervised!(:opendsc_audit)

    for {method, path, body} <- [
          {:patch, root, %{"retention_days" => 40}},
          {:post, collection, body},
          {:patch, location, %{"max_host_retention_days" => 8}},
          {:delete, location, nil}
        ] do
      failed = request(method, path, token, body, version + 2)
      assert failed.status == 503
      assert JSON.decode!(failed.resp_body)["code"] == "audit_unavailable"
    end

    assert {:ok, ^before} = :opendsc_config.backup_snapshot()
  end

  defp public_disabled_peer do
    disabled_peer() |> Map.delete("enabled") |> Map.put("administrative_state", "disabled")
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
      if body,
        do:
          put_req_header(
            conn,
            "content-type",
            if(method == :patch, do: "application/merge-patch+json", else: "application/json")
          ),
        else: conn
    end)
    |> then(fn conn ->
      if version, do: put_req_header(conn, "if-match", ~s("#{version}")), else: conn
    end)
    |> put_private(:management_settings, settings)
    |> Router.call(Router.init(provider: Provider))
  end
end
