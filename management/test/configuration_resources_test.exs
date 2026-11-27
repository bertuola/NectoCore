defmodule OpenDSC.Management.ConfigurationResourcesTest do
  use ExUnit.Case, async: false
  use ExUnitProperties

  import Plug.Conn
  import Plug.Test

  alias OpenDSC.Management.{Configuration, Router}

  @moduletag :capture_log
  @admin String.duplicate("a", 43)
  @viewer String.duplicate("v", 43)
  @operator String.duplicate("o", 43)
  @actor %{user_id: "admin", token_id: "admin-token", role: :administrator}
  @document %{
    "schema_version" => 1,
    "peers" => [
      %{
        "id" => "existing",
        "diameter_host" => "peer.test",
        "diameter_realm" => "test",
        "direction" => "inbound",
        "enabled" => false,
        "address" => "127.0.0.2",
        "local_address" => "127.0.0.1",
        "local_port" => 3868,
        "local_identity" => "node.test"
      }
    ],
    "routes" => [],
    "default_route" => %{"peer_id" => "existing"},
    "partners" => [],
    "roles" => [],
    "backends" => [],
    "topology_hiding" => %{
      "retention_days" => 30,
      "resolution_alarm" => %{
        "raise_count" => 5,
        "clear_count" => 2,
        "window_seconds" => 60_000
      },
      "partners" => %{
        "existing" => %{
          "partner_facing_realm" => "partner.example.net",
          "max_host_retention_days" => 7,
          "applications" => %{
            "16777251" => %{"ingress" => true, "egress" => false}
          }
        }
      }
    },
    "sctp_parameter_sets" => %{"set" => %{"rto_min" => 1000}},
    "management_users" => [%{"token_digest" => "synthetic-private-digest"}]
  }
  @public_peer hd(@document["peers"])
               |> Map.delete("enabled")
               |> Map.put("administrative_state", "disabled")

  defmodule Provider do
    @admin String.duplicate("a", 43)
    @viewer String.duplicate("v", 43)
    @operator String.duplicate("o", 43)

    def authenticate(@admin),
      do: {:ok, %{user_id: "admin", token_id: "admin-token", role: :administrator}}

    def authenticate(@viewer),
      do: {:ok, %{user_id: "viewer", token_id: "viewer-token", role: :viewer}}

    def authenticate(@operator),
      do: {:ok, %{user_id: "operator", token_id: "operator-token", role: :operator}}

    def authenticate(_), do: {:error, :authentication_failed}
    def emit_event(name, fields), do: :opendsc_log.emit(name, fields)

    def peers do
      Agent.get(__MODULE__, fn state ->
        send(state.observer, :peer_views)

        Map.get_lazy(state, :live, fn ->
          items =
            Enum.map(state.document["peers"], fn peer ->
              enabled = Map.get(peer, "enabled", true)

              %{
                configured: %{id: peer["id"], socket: "synthetic-private-socket"},
                administrative_state: if(enabled, do: :enabled, else: :disabled),
                state: if(enabled, do: :connected, else: :disconnected),
                capabilities: "synthetic-private-capabilities"
              }
            end)

          {:ok, %{version: state.version, items: items}}
        end)
      end)
    end

    def management_screening_items(collection, limit, cursor) do
      Agent.get(__MODULE__, fn state ->
        send(state.observer, {:screening_page, collection})
        items = state.document[Atom.to_string(collection)]
        offset = if cursor == :undefined, do: 0, else: elem(cursor, 1)
        selected = Enum.slice(items, offset, limit)

        next =
          if offset + length(selected) < length(items),
            do: offset + length(selected),
            else: :undefined

        {:ok, %{version: state.version, items: selected, next_offset: next}}
      end)
    end

    def management_partner(id) do
      Agent.get(__MODULE__, fn state ->
        send(state.observer, :partner_item)

        case Enum.find(state.document["partners"], &(&1["id"] == id)) do
          nil -> {:error, :not_found}
          item -> {:ok, %{version: state.version, item: item}}
        end
      end)
    end

    def management_backends(limit, cursor),
      do: management_screening_items(:backends, limit, cursor)

    def management_backend(id) do
      Agent.get(__MODULE__, fn state ->
        send(state.observer, :backend_item)

        case Enum.find(state.document["backends"], &(&1["id"] == id)) do
          nil -> {:error, :not_found}
          item -> {:ok, %{version: state.version, item: item}}
        end
      end)
    end

    def management_topology(:settings) do
      Agent.get(__MODULE__, fn state ->
        send(state.observer, :topology_settings)

        {:ok,
         %{
           version: state.version,
           item: Map.drop(state.document["topology_hiding"], ["partners"])
         }}
      end)
    end

    def execute_audit(context, effect, timeout),
      do: :opendsc_audit.execute(context, effect, timeout)

    def configuration_history do
      Agent.get(__MODULE__, fn state ->
        send(state.observer, :history)
        Map.get(state, :history, {:ok, %{versions: [%{version: state.version, active: true}]}})
      end)
    end

    def configuration_export(version) do
      Agent.get_and_update(__MODULE__, fn state ->
        send(state.observer, {:export, version})
        reply = Map.get(state, :export, {:ok, JSON.encode!(state.document)})
        next = if state[:advance], do: %{state | version: state.version + 1}, else: state
        {reply, next}
      end)
    end

    def management_routes(limit, cursor) do
      Agent.get(__MODULE__, fn state ->
        send(state.observer, :route_page)
        routes = state.document["routes"]
        offset = if cursor == :undefined, do: 0, else: elem(cursor, 1)
        items = Enum.slice(routes, offset, limit)

        next =
          if offset + length(items) < length(routes), do: offset + length(items), else: :undefined

        {:ok,
         %{
           version: state.version,
           items: items,
           next_offset: next,
           fields: Map.take(state.document, ["default_route"])
         }}
      end)
    end

    def management_route(id) do
      Agent.get(__MODULE__, fn state ->
        send(state.observer, :route_item)

        case Enum.find(state.document["routes"], &(&1["id"] == id)) do
          nil -> {:error, :not_found}
          route -> {:ok, %{version: state.version, route: route}}
        end
      end)
    end

    def update_configuration(version, operation, actor) do
      Agent.get_and_update(__MODULE__, fn state ->
        send(state.observer, {:update, version, operation, actor})

        cond do
          version != state.version ->
            {{:error, {:version_conflict, state.version}}, state}

          Map.has_key?(state, :result) ->
            {state.result, state}

          true ->
            document =
              case operation do
                {:replace, fields} ->
                  Map.merge(state.document, fields)

                {:patch_topology_settings, fields} ->
                  Map.update!(state.document, "topology_hiding", &Map.merge(&1, fields))

                {:create_peer, _id, peer} ->
                  Map.update!(state.document, "peers", &(&1 ++ [peer]))

                {:remove_peer, id} ->
                  Map.update!(
                    state.document,
                    "peers",
                    &Enum.reject(&1, fn peer -> peer["id"] == id end)
                  )

                {:set_peer_enabled, id, enabled} ->
                  peers =
                    Enum.map(state.document["peers"], fn
                      %{"id" => ^id} = peer -> Map.put(peer, "enabled", enabled)
                      peer -> peer
                    end)

                  Map.put(state.document, "peers", peers)

                {:patch_peer, id, fields} ->
                  peers =
                    Enum.map(state.document["peers"], fn
                      %{"id" => ^id} = peer -> Map.merge(peer, fields)
                      peer -> peer
                    end)

                  Map.put(state.document, "peers", peers)
              end

            next = %{state | version: version + 1, document: document}
            {{:ok, %{outcome: :applied, version: next.version, persisted: false}}, next}
        end
      end)
    end
  end

  setup do
    caller = self()

    start_supervised!(%{
      id: Provider,
      start:
        {Agent, :start_link,
         [fn -> %{version: 5, document: @document, observer: caller} end, [name: Provider]]}
    })

    start_supervised!(%{
      id: :audit,
      start:
        {:opendsc_audit, :start_link,
         [
           %{
             write: fn name, fields, _ ->
               send(caller, {:journal, name, fields})
               :ok
             end,
             recover: fn _ -> {:ok, []} end,
             sequence: OpenDSC.Management.TestServices.audit_sequence()
           }
         ]},
      restart: :temporary
    })

    :ok
  end

  test "version-bound reads project only the selected F10 fields" do
    for {resource, fields} <- [
          peers: ~w(peers),
          routes: ~w(routes default_route),
          screening: ~w(partners roles),
          backends: ~w(backends),
          topology: ~w(topology_hiding)
        ] do
      assert Configuration.read(resource, Provider) ==
               {:ok, %{version: 5, fields: Map.take(@document, fields)}}

      assert_receive :history
      assert_receive {:export, 5}
    end

    refute_received {:update, _, _, _}
  end

  test "resource replacement uses only the F10 merge primitive and verified actor" do
    for {resource, fields} <- [
          routes: %{"routes" => []},
          screening: %{"partners" => [], "roles" => []},
          backends: %{"backends" => []},
          topology: %{"topology_hiding" => @document["topology_hiding"]}
        ] do
      assert {:ok, %{version: version, persisted: false}} =
               Configuration.replace(resource, 5, fields, @actor, Provider)

      assert version == 6
      assert_receive {:update, 5, {:replace, ^fields}, @actor}
      Agent.update(Provider, &%{&1 | version: 5})
    end

    refute_received :history
    refute_received {:export, _}

    assert Agent.get(Provider, & &1.document["management_users"]) ==
             @document["management_users"]
  end

  test "peer candidate construction preserves unedited definitions and unrelated authority" do
    peer = %{"id" => "new-peer", "diameter_host" => "new.test"}
    assert {:ok, %{version: 6}} = Configuration.add_peer(5, peer, @actor, Provider)
    expected = @document["peers"] ++ [peer]
    assert_receive {:update, 5, {:replace, %{"peers" => ^expected}}, @actor}

    assert Agent.get(Provider, & &1.document["sctp_parameter_sets"]) ==
             @document["sctp_parameter_sets"]

    assert {:ok, %{version: 7}} =
             Configuration.remove_peer(6, "new-peer", @actor, Provider)

    original = @document["peers"]
    assert_receive {:update, 6, {:replace, %{"peers" => ^original}}, @actor}
    assert Configuration.remove_peer(7, "missing", @actor, Provider) == {:error, :not_found}
    refute_received {:update, 7, _, _}
  end

  test "peer administrative state uses the versioned F10 operation and preserves other fields" do
    assert {:ok, %{version: 6}} =
             Configuration.set_peer_enabled(5, "existing", true, @actor, Provider)

    assert_receive :history
    assert_receive {:export, 5}
    assert_receive {:update, 5, {:set_peer_enabled, "existing", true}, @actor}

    assert Agent.get(Provider, & &1.document["peers"]) == [
             %{
               "id" => "existing",
               "diameter_host" => "peer.test",
               "diameter_realm" => "test",
               "direction" => "inbound",
               "enabled" => true,
               "address" => "127.0.0.2",
               "local_address" => "127.0.0.1",
               "local_port" => 3868,
               "local_identity" => "node.test"
             }
           ]

    assert Agent.get(Provider, & &1.document["management_users"]) ==
             @document["management_users"]

    assert Configuration.set_peer_enabled(5, "existing", false, @actor, Provider) ==
             {:error, {:version_conflict, 6}}

    assert_receive :history
    refute_received {:export, _}
    refute_received {:update, _, _, _}

    assert Configuration.set_peer_enabled(6, "missing", false, @actor, Provider) ==
             {:error, :not_found}

    assert_receive :history
    assert_receive {:export, 6}
    refute_received {:update, 6, _, _}

    assert Configuration.set_peer_enabled(6, "existing", :disabled, @actor, Provider) ==
             {:error, :invalid_request}

    refute_received :history
  end

  test "stale peer snapshots and concurrent edits never overwrite a newer F10 version" do
    assert Configuration.add_peer(4, %{"id" => "new"}, @actor, Provider) ==
             {:error, {:version_conflict, 5}}

    refute_received {:export, _}
    refute_received {:update, _, _, _}
    Agent.update(Provider, &Map.put(&1, :advance, true))

    assert Configuration.remove_peer(5, "existing", @actor, Provider) ==
             {:error, {:version_conflict, 6}}

    assert Agent.get(Provider, & &1.document) == @document
  end

  test "duplicate peers remain F10 validation input rather than being silently overwritten" do
    peer = hd(@document["peers"])
    assert {:ok, _} = Configuration.add_peer(5, peer, @actor, Provider)
    assert_receive {:update, 5, {:replace, %{"peers" => [^peer, ^peer]}}, @actor}
  end

  test "HTTP preparation preserves authentication, role, precondition and audit ordering" do
    for resource <- [:routes, :screening, :backends] do
      assert response(resource, @viewer, %{"unknown" => "synthetic-secret"}).status == 403
      assert response(resource, @admin, %{"unknown" => "synthetic-secret"}, []).status == 428
      assert response(resource, @admin, %{"unknown" => "synthetic-secret"}).status == 400
    end

    refute_received {:update, _, _, _}
    assert_received {:journal, "audit.intent", _}
    assert_received {:journal, "audit.outcome", %{result: :denied}}
  end

  test "HTTP change results retain persistence and native failure semantics" do
    cases = [
      {{:ok, %{outcome: :applied, version: 6, persisted: false}}, 200, nil},
      {{:error, {:version_conflict, 6}}, 412, "stale_configuration_version"},
      {{:error,
        %{
          outcome: :rejected,
          version: 5,
          phase: :validating,
          reasons: [%{field: :routes, reason: :invalid_type}]
        }}, 422, "invalid_input"},
      {{:error, %{outcome: :rolled_back, version: 5}}, 409, "operation_failed"},
      {{:error,
        %{
          outcome: :rejected,
          version: 5,
          phase: :preparing,
          reasons: [%{field: :backends, reason: :cold_backend_change}]
        }}, 409, "restart_required"},
      {{:error, %{outcome: :restoration_failed, version: 5}}, 504, "operation_uncertain"},
      {{:error, :not_ready}, 503, "core_unavailable"}
    ]

    for {result, status, code} <- cases do
      Agent.update(Provider, &Map.put(&1, :result, result))
      reply = response(:routes, @admin, %{"routes" => []})
      assert reply.status == status
      body = JSON.decode!(reply.resp_body)
      assert is_binary(body["operation_id"])

      if code do
        assert body["code"] == code
      else
        assert body["persisted"] == false
        assert body["version"] == 6
      end
    end
  end

  test "topology policy reads and replaces only the F14 resource through F10" do
    fields = %{"topology_hiding" => @document["topology_hiding"]}

    assert Configuration.read(:topology, Provider) ==
             {:ok, %{version: 5, fields: fields}}

    assert {:ok, %{version: 6, persisted: false}} =
             Configuration.replace(:topology, 5, fields, @actor, Provider)

    assert_receive {:update, 5, {:replace, ^fields}, @actor}

    assert Configuration.replace(:topology, 6, %{"peers" => []}, @actor, Provider) ==
             {:error, :invalid_request}
  end

  test "malformed and oversized public exports fail explicitly without projection or mutation" do
    for {bytes, expected} <- [
          {~s({"routes":[],"routes":[]}), :invalid_response},
          {"[]", :invalid_response},
          {<<255>>, :invalid_response},
          {String.duplicate(" ", 1_048_577), :response_too_large},
          {~s({"routes":) <> String.duplicate("[", 32) <> "0" <> String.duplicate("]", 32) <> "}",
           :response_too_deep}
        ] do
      Agent.update(Provider, &Map.put(&1, :export, {:ok, bytes}))
      assert Configuration.read(:routes, Provider) == {:error, expected}
      assert Configuration.add_peer(5, %{}, @actor, Provider) == {:error, expected}
    end

    refute_received {:update, _, _, _}
  end

  test "public provider failures and malformed response shapes cannot become empty resources" do
    for history <- [
          {:error, :not_ready},
          {:ok, %{versions: [%{version: 0, active: true}]}},
          {:ok, %{versions: []}},
          {:ok, %{versions: [false]}},
          {:ok, %{versions: [%{version: 5, active: true}, %{version: 4, active: true}]}},
          {:ok, %{}}
        ] do
      Agent.update(Provider, &Map.put(&1, :history, history))
      result = Configuration.read(:routes, Provider)
      assert result in [{:error, :not_ready}, {:error, :invalid_response}]
      refute_received {:export, _}
    end

    Agent.update(Provider, &Map.delete(&1, :history))

    for {export, expected} <- [
          {{:error, :unavailable_version}, :unavailable_version},
          {{:ok, %{}}, :invalid_response},
          {{:ok, "{}"}, :invalid_response},
          {{:ok, ~s({"routes":false})}, :invalid_response},
          {{:ok, ~s({"peers":[false]})}, :invalid_response}
        ] do
      Agent.update(Provider, &Map.put(&1, :export, export))
      assert Configuration.remove_peer(5, "existing", @actor, Provider) == {:error, expected}
    end

    assert Configuration.read(:unknown, Provider) == {:error, :invalid_request}
    assert Configuration.replace(:routes, 5, %{}, @actor, Provider) == {:error, :invalid_request}
    refute_received {:update, _, _, _}
  end

  test "captured reads stay bound to the exported version when current history advances" do
    Agent.update(Provider, &Map.put(&1, :advance, true))

    assert Configuration.read(:routes, Provider) ==
             {:ok, %{version: 5, fields: Map.take(@document, ~w(routes default_route))}}

    assert Agent.get(Provider, & &1.version) == 6
    assert_receive {:export, 5}
    refute_received {:export, 6}
    refute_received {:update, _, _, _}
  end

  test "the HTTP boundary blocks resource effects when synchronized auditing is unavailable" do
    GenServer.stop(:opendsc_audit)
    reply = response(:routes, @admin, %{"routes" => []})
    assert reply.status == 503
    assert JSON.decode!(reply.resp_body)["code"] == "audit_unavailable"
    refute_received {:update, _, _, _}
  end

  property "malformed resource envelopes cannot write other resources or credential fields" do
    check all(value <- binary(max_length: 128), max_runs: 200) do
      assert Configuration.replace(:routes, 5, %{"management_users" => value}, @actor, Provider) ==
               {:error, :invalid_request}

      assert Configuration.replace(:screening, 5, value, @actor, Provider) ==
               {:error, :invalid_request}

      assert Configuration.replace(:topology, 5, %{"management_users" => value}, @actor, Provider) ==
               {:error, :invalid_request}
    end

    refute_received {:update, _, _, _}
  end

  test "peer status GET exposes only public live fields" do
    Agent.update(Provider, fn state ->
      update_in(state.document["peers"], fn [peer] ->
        [Map.put(peer, "token_digest", "synthetic-private-digest")]
      end)
    end)

    reply = peer_request(:get, "/v1/peers/existing/status")
    assert reply.status == 200

    view = JSON.decode!(reply.resp_body)
    refute Map.has_key?(view, "configured")
    assert view["administrative_state"] == "disabled"
    assert view["state"] == "disconnected"
    refute reply.resp_body =~ "synthetic-private"
    assert_receive :peer_views
    assert_receive {:export, 5}
    refute_received {:journal, _, _}
    assert peer_request(:get, "/v1/peers/existing/status", @operator).status == 200
    assert peer_request(:get, "/v1/peers/existing/status", @admin).status == 200
  end

  test "individual peer reads use the same consistent view and reject unknown IDs and queries" do
    reply = peer_request(:get, "/v1/peers/existing/status")
    assert reply.status == 200
    assert JSON.decode!(reply.resp_body)["administrative_state"] == "disabled"
    assert get_resp_header(reply, "etag") == []
    assert peer_request(:get, "/v1/peers/missing/status").status == 404
    assert peer_request(:get, "/v1/peers/existing/status?limit=1").status == 400
  end

  test "peer pagination is bounded, version-bound and deterministic" do
    peers = for id <- ["first", "second", "third"], do: Map.put(hd(@document["peers"]), "id", id)
    Agent.update(Provider, &put_in(&1.document["peers"], peers))

    first =
      peer_request(:get, "/v1/peers?limit=1")
      |> then(&JSON.decode!(&1.resp_body))

    assert [first_view] = first["items"]
    assert first_view["id"] == "first"
    cursor = URI.encode_www_form(first["next_cursor"])
    second = peer_request(:get, "/v1/peers?limit=1&cursor=" <> cursor)
    assert second.status == 200
    assert hd(JSON.decode!(second.resp_body)["items"])["id"] == "second"
    Agent.update(Provider, &%{&1 | version: 6})
    assert peer_request(:get, "/v1/peers?cursor=" <> cursor).status == 412

    assert peer_request(:get, "/v1/peers?limit=2", @viewer, nil, [],
             page_max_size: 1,
             page_size: 1
           ).status == 400
  end

  test "peer status collection includes safe configuration and live state with version-bound pages" do
    peers =
      for id <- ["status", "second"] do
        hd(@document["peers"])
        |> Map.put("id", id)
        |> Map.put("token_digest", "synthetic-private-digest")
      end

    Agent.update(Provider, &put_in(&1.document["peers"], peers))
    reply = peer_request(:get, "/v1/peers/status?limit=1")
    assert reply.status == 200
    assert get_resp_header(reply, "etag") == []
    refute reply.resp_body =~ "synthetic-private"
    first = JSON.decode!(reply.resp_body)
    assert first["version"] == 5

    assert [
             %{
               "configured" => configured,
               "administrative_state" => "disabled",
               "state" => "disconnected"
             }
           ] =
             first["items"]

    assert configured["id"] == "status"
    assert configured["administrative_state"] == "disabled"
    assert configured["local_port"] == 3868
    cursor = URI.encode_www_form(first["next_cursor"])
    second = peer_request(:get, "/v1/peers/status?limit=1&cursor=" <> cursor)
    assert second.status == 200
    assert [%{"configured" => %{"id" => "second"}}] = JSON.decode!(second.resp_body)["items"]
    Agent.update(Provider, &%{&1 | version: 6})
    assert peer_request(:get, "/v1/peers/status?cursor=" <> cursor).status == 412
  end

  test "peer status collection rejects inconsistent live and configuration versions" do
    Agent.update(Provider, &Map.put(&1, :live, {:ok, %{version: 4, items: []}}))
    assert peer_request(:get, "/v1/peers/status").status == 409
  end

  test "every peer mutation uses registered administrator-only audited routes" do
    peer = Map.put(@public_peer, "id", "new")
    headers = [{"if-match", ~s("5")}]
    add = peer_request(:post, "/v1/peers", @admin, peer, headers)
    assert add.status == 201
    assert JSON.decode!(add.resp_body)["persisted"] == false
    assert is_binary(JSON.decode!(add.resp_body)["operation_id"])

    toggle =
      peer_request(
        :patch,
        "/v1/peers/new",
        @admin,
        %{"validation_mode" => "non_strict"},
        [
          {"if-match", ~s("6")}
        ]
      )

    assert toggle.status == 200

    remove =
      peer_request(:delete, "/v1/peers/new", @admin, nil, [{"if-match", ~s("7")}])

    assert remove.status == 200
    assert Agent.get(Provider, & &1.document["peers"]) == @document["peers"]
    assert_received {:journal, "audit.intent", %{operation: "createPeerConfiguration"}}
    assert_received {:journal, "audit.intent", %{operation: "patchPeerConfiguration"}}
    assert_received {:journal, "audit.intent", %{operation: "removePeer"}}
  end

  test "peer configuration and status are separate resources" do
    response = peer_request(:get, "/v1/peers")
    assert response.status == 200

    assert [configured] =
             JSON.decode!(response.resp_body)["items"]

    assert configured == @public_peer
    assert_receive :history
    assert_receive {:export, 5}
    assert get_resp_header(response, "etag") == []

    single = peer_request(:get, "/v1/peers/existing/status")

    assert JSON.decode!(single.resp_body) == %{
             "administrative_state" => "disabled",
             "state" => "disconnected"
           }

    assert get_resp_header(single, "etag") == []
    assert peer_request(:get, "/v1/peers/missing/status").status == 404
  end

  test "removed peer GET routes return not found without fetching peer state" do
    for path <- ["/v1/peers/status/existing", "/v1/peers/configuration/existing"],
        token <- [@viewer, @operator, @admin] do
      assert peer_request(:get, path, token).status == 404
    end

    refute_received :peer_views
    refute_received :history
    refute_received {:export, _}
  end

  @tag :peer_collection_read_only
  test "removed peer mutations and administrative-state endpoints cannot submit changes" do
    for {methods, path} <- [
          {[:put, :delete], "/v1/peers"},
          {[:post, :put], "/v1/peers/configuration"},
          {[:post, :put], "/v1/peers/existing"},
          {[:put], "/v1/peers/existing/administrative-state"},
          {[:put], "/v1/peers/configuration/existing/administrative-state"}
        ],
        method <- methods,
        token <- [@viewer, @operator, @admin] do
      assert peer_request(method, path, token, %{}, [{"if-match", ~s("5")}]).status == 404
    end

    refute_received {:update, _, _, _}
    refute_received :history
    refute_received {:export, _}
  end

  test "peer configuration reads need no live peer owner" do
    Agent.update(Provider, &Map.put(&1, :live, {:error, :not_started}))
    response = peer_request(:get, "/v1/peers")
    assert response.status == 200
    assert JSON.decode!(response.resp_body)["items"] == [@public_peer]
    single = peer_request(:get, "/v1/peers/existing")
    assert JSON.decode!(single.resp_body) == @public_peer
    assert get_resp_header(single, "etag") == [~s("5")]
    assert peer_request(:get, "/v1/peers/missing").status == 404
    assert peer_request(:get, "/v1/peers?limit=1").status == 200
    refute_received :peer_views
  end

  test "peer HTTP denials, stale versions and invalid inputs never bypass the common boundary" do
    for {method, path, body} <- [
          {:post, "/v1/peers", []},
          {:delete, "/v1/peers/existing", nil},
          {:patch, "/v1/peers/existing/status", %{"administrative_state" => "enabled"}}
        ] do
      for token <- [@viewer, @operator] do
        assert peer_request(method, path, token, body).status == 403
      end

      assert peer_request(method, path, @admin, body).status == 428
    end

    refute_received {:update, _, _, _}

    for {method, path, body} <- [
          {:post, "/v1/peers", @public_peer},
          {:delete, "/v1/peers/existing", nil},
          {:patch, "/v1/peers/existing/status", %{"administrative_state" => "enabled"}}
        ] do
      assert peer_request(method, path, @admin, body, [{"if-match", ~s("4")}]).status == 412
    end

    assert peer_request(:post, "/v1/peers", @admin, [], [{"if-match", ~s("5")}]).status ==
             400

    assert peer_request(
             :patch,
             "/v1/peers/existing",
             @admin,
             %{"enabled" => "true"},
             [{"if-match", ~s("5")}]
           ).status == 400
  end

  test "peer continuations reject malformed structured cursors and out-of-range offsets" do
    for bytes <- [
          "{}",
          ~s({"version":5,"offset":0}),
          ~s({"version":5,"offset":1,"extra":true}),
          ~s({"version":5,"offset":1,"offset":2}),
          ~s({"version":5,"offset":[1]}),
          ~s({"version":5,"offset":999}),
          <<255>>
        ] do
      cursor = Base.url_encode64(bytes, padding: false)
      reply = peer_request(:get, "/v1/peers?cursor=" <> cursor)
      assert reply.status == 400
      refute JSON.decode!(reply.resp_body)["items"]
    end
  end

  test "connected peer views project only the negotiated Application-Id lists" do
    applications = %{
      local: [<<"relay">>],
      remote: [
        <<"cx">>,
        <<"sh">>,
        <<"s6a">>,
        <<"s13">>,
        <<"slg">>,
        16_777_291,
        16_777_312,
        16_777_313,
        10_415
      ],
      common: [16_777_251, 16_777_291, 10_415]
    }

    view = %{
      configured: %{id: "existing"},
      administrative_state: :enabled,
      state: :connected,
      negotiated_applications: applications
    }

    Agent.update(Provider, &Map.put(&1, :live, {:ok, %{version: 5, items: [view]}}))
    reply = peer_request(:get, "/v1/peers/existing/status")
    assert reply.status == 200
    projected = JSON.decode!(reply.resp_body)

    assert projected["negotiated_applications"] == %{
             "local" => ["relay"],
             "remote" => ["cx", "sh", "s6a", "s13", "slg", "slh", "s6c", "sgd", 10_415],
             "common" => ["s6a", "slh", 10_415]
           }

    for invalid <- [
          %{view | state: :disconnected},
          %{view | negotiated_applications: Map.put(applications, :vendor_id, 10_415)},
          %{view | negotiated_applications: %{applications | remote: [-1]}},
          %{view | negotiated_applications: %{applications | common: "16777251"}},
          %{view | negotiated_applications: Map.delete(applications, :common)}
        ] do
      Agent.update(Provider, &Map.put(&1, :live, {:ok, %{version: 5, items: [invalid]}}))
      assert peer_request(:get, "/v1/peers/existing/status").status == 500
    end
  end

  test "peer joins reject malformed, duplicate or unmatched public observations" do
    view = %{
      configured: %{id: "existing"},
      administrative_state: :disabled,
      state: :disconnected
    }

    for live <- [
          :invalid,
          {:ok, %{version: 0, items: []}},
          {:ok, %{version: 5, items: [%{}]}},
          {:ok, %{version: 5, items: [view, view]}},
          {:ok, %{version: 5, items: [%{view | state: :unknown}]}},
          {:ok, %{version: 5, items: [%{view | configured: %{id: "other"}}]}}
        ] do
      Agent.update(Provider, &Map.put(&1, :live, live))
      assert peer_request(:get, "/v1/peers/existing/status").status == 500
    end

    Agent.update(Provider, fn state ->
      document = Map.put(state.document, "peers", List.duplicate(hd(@document["peers"]), 2))
      live = [view, %{view | configured: %{id: "other"}}]
      %{state | document: document, live: {:ok, %{version: 5, items: live}}}
    end)

    assert peer_request(:get, "/v1/peers/existing/status").status == 500
  end

  test "empty peer configuration is an empty page, not an outage" do
    Agent.update(Provider, &put_in(&1.document["peers"], []))
    reply = peer_request(:get, "/v1/peers")
    assert reply.status == 200

    assert JSON.decode!(reply.resp_body) == %{
             "version" => 5,
             "items" => [],
             "next_cursor" => nil
           }
  end

  test "peer route writes preserve native peer identifiers and reject malformed paths" do
    headers = [{"if-match", ~s("5")}]
    long_id = String.duplicate("x", 129)
    long_peer = Map.put(hd(@document["peers"]), "id", long_id)

    assert peer_request(
             :post,
             "/v1/peers?unexpected=yes",
             @admin,
             %{},
             headers
           ).status ==
             400

    assert peer_request(
             :delete,
             "/v1/peers/existing?unexpected=yes",
             @admin,
             nil,
             headers
           ).status ==
             400

    for body <- [%{"enabled" => true}, %{"administrative_state" => "invalid"}] do
      assert peer_request(
               :patch,
               "/v1/peers/existing/status",
               @admin,
               body,
               headers
             ).status == 400
    end

    for {method, path, body, operation} <- [
          {:delete, "/v1/peers/" <> long_id, nil, {:remove_peer, long_id}},
          {:patch, "/v1/peers/" <> long_id <> "/status", %{"administrative_state" => "enabled"},
           {:set_peer_enabled, long_id, true}},
          {:patch, "/v1/peers/" <> long_id <> "/status", %{"administrative_state" => "disabled"},
           {:set_peer_enabled, long_id, false}}
        ] do
      Agent.update(Provider, fn state ->
        %{state | version: 5, document: Map.put(state.document, "peers", [long_peer])}
      end)

      assert peer_request(method, path, @admin, body, headers, identifier_max_bytes: 3).status ==
               200

      assert_received {:update, 5, ^operation, @actor}
    end
  end

  test "peer route preserves native rejection and never publishes provider extras" do
    rejected =
      {:error,
       %{
         outcome: :rejected,
         version: 5,
         phase: :validating,
         reasons: [%{field: :peers, reason: :invalid_type}]
       }}

    Agent.update(Provider, &Map.put(&1, :result, rejected))

    reply =
      peer_request(
        :post,
        "/v1/peers",
        @admin,
        @public_peer,
        [{"if-match", ~s("5")}]
      )

    assert reply.status == 422
    assert JSON.decode!(reply.resp_body)["code"] == "invalid_input"
    assert JSON.decode!(reply.resp_body)["current_version"] == 5

    result =
      {:ok, %{outcome: :applied, version: 6, persisted: false, secret: "synthetic-private"}}

    Agent.update(Provider, &Map.put(&1, :result, result))

    reply =
      peer_request(
        :post,
        "/v1/peers",
        @admin,
        @public_peer,
        [{"if-match", ~s("5")}]
      )

    assert reply.status == 201

    assert Map.keys(JSON.decode!(reply.resp_body)) |> Enum.sort() ==
             ~w(operation_id outcome persisted version)

    refute reply.resp_body =~ "synthetic-private"
  end

  test "configuration mutations with unavailable audit cannot fetch or submit a candidate" do
    GenServer.stop(:opendsc_audit)

    for path <- [
          "/v1/peers/existing",
          "/v1/routes/example",
          "/v1/policies/screening/partners/example",
          "/v1/policies/screening/roles/example.net/s6a",
          "/v1/backend-bindings/example"
        ] do
      reply = peer_request(:delete, path, @admin, nil, [{"if-match", ~s("5")}])
      assert reply.status == 503
      assert JSON.decode!(reply.resp_body)["code"] == "audit_unavailable"
    end

    for method <- [:put, :post, :patch] do
      reply = peer_request(method, "/v1/configuration", @admin, %{}, [{"if-match", ~s("5")}])
      assert reply.status == 503
      assert JSON.decode!(reply.resp_body)["code"] == "audit_unavailable"
    end

    refute_received :history
    refute_received {:export, _}
    refute_received {:update, _, _, _}
  end

  test "whole configuration writes retain authentication authorization and precondition ordering" do
    for method <- [:put, :post, :patch] do
      assert peer_request(method, "/v1/configuration", nil, %{}).status == 401

      for token <- [@viewer, @operator] do
        assert peer_request(method, "/v1/configuration", token, %{}).status == 403
      end

      assert peer_request(method, "/v1/configuration", @admin, %{}).status == 428
    end

    refute_received :history
    refute_received {:export, _}
    refute_received {:update, _, _, _}
  end

  test "peer outages and inconsistent live/canonical versions are not disconnected successes" do
    for {live, status} <- [
          {{:error, :not_started}, 503},
          {{:error, :unavailable}, 503},
          {{:error, :configuration_changed}, 409},
          {{:ok, %{version: 4, items: []}}, 409},
          {{:ok, %{version: 5, items: []}}, 500}
        ] do
      Agent.update(Provider, &Map.put(&1, :live, live))
      reply = peer_request(:get, "/v1/peers/existing/status")
      assert reply.status == status
      refute JSON.decode!(reply.resp_body)["items"]
    end
  end

  test "unknown HTTPS routes conceal existence just like known peers before authentication" do
    for path <- ["/v1/peers", "/v1/peers/configuration/unknown", "/v1/not-an-operation"] do
      reply = peer_request(:get, path, nil)
      assert reply.status == 401
      assert JSON.decode!(reply.resp_body)["code"] == "authentication_failed"
    end

    assert peer_request(:get, "/v1/not-an-operation").status == 404
    refute_received :peer_views
    refute_received :history
  end

  property "malformed peer cursors and query keys reject without fetching core state" do
    check all(value <- binary(max_length: 128), max_runs: 200) do
      reply =
        peer_request(
          :get,
          "/v1/peers?unexpected=" <> URI.encode_www_form(value)
        )

      assert reply.status == 400

      reply =
        peer_request(
          :get,
          "/v1/peers?cursor=" <> URI.encode_www_form("!" <> value)
        )

      assert reply.status == 400
    end

    refute_received :peer_views
    refute_received :history
  end

  test "backend collection reads return bounded version-bound pages without exporting configuration" do
    items =
      for n <- 1..65,
          do: %{
            "id" => "backend-#{n}",
            "module" => "opendsc_app",
            "local_identity" => "backend-#{n}.example.net",
            "applications" => ["s6a"]
          }

    Agent.update(Provider, fn state ->
      state
      |> Map.put(:export, {:error, :response_too_large})
      |> put_in([:document, "backends"], items)
    end)

    reply = peer_request(:get, "/v1/backend-bindings")
    assert reply.status == 200
    assert get_resp_header(reply, "etag") == []
    page = JSON.decode!(reply.resp_body)
    assert page["version"] == 5
    assert page["items"] == Enum.take(items, 50)
    assert is_binary(page["next_cursor"])

    next =
      peer_request(
        :get,
        "/v1/backend-bindings?" <>
          URI.encode_query(%{"cursor" => page["next_cursor"], "limit" => 2})
      )

    assert JSON.decode!(next.resp_body)["items"] == Enum.slice(items, 50, 2)
    item = peer_request(:get, "/v1/backend-bindings/backend-51")
    assert item.status == 200
    assert get_resp_header(item, "etag") == [~s("5")]
    assert JSON.decode!(item.resp_body) == Enum.at(items, 50)
    assert peer_request(:get, "/v1/backend-bindings/missing").status == 404

    for query <- ["unexpected=yes", "limit=0", "limit=101", "cursor=invalid"] do
      assert peer_request(:get, "/v1/backend-bindings?" <> query).status == 400
    end

    assert_received {:screening_page, :backends}
    assert_received :backend_item
    refute_received :history
    refute_received {:export, _}
    refute_received {:journal, _, _}
    refute_received {:update, _, _, _}
  end

  test "backend creation frames definite success as 201 with an encoded Location" do
    backend = %{
      "id" => "hss.a/%",
      "module" => "opendsc_app",
      "local_identity" => "hss.example.net",
      "applications" => ["s6a"]
    }

    Agent.update(
      Provider,
      &Map.put(&1, :result, {:ok, %{outcome: :applied, version: 6, persisted: false}})
    )

    reply = peer_request(:post, "/v1/backend-bindings", @admin, backend, [{"if-match", ~s("5")}])
    assert reply.status == 201
    assert get_resp_header(reply, "location") == ["/v1/backend-bindings/hss%2Ea%2F%25"]
    assert get_resp_header(reply, "etag") == []
    assert JSON.decode!(reply.resp_body)["version"] == 6
    refute_received {:export, _}
  end

  test "route reads do not depend on complete configuration exports" do
    route = %{"id" => "example", "realm" => "example.net", "peer_id" => "existing"}

    Agent.update(Provider, fn state ->
      state
      |> Map.put(:export, {:error, :response_too_large})
      |> put_in([:document, "routes"], [route])
    end)

    reply = peer_request(:get, "/v1/routes")
    assert reply.status == 200

    assert %{"items" => [^route], "version" => 5, "default_route" => _} =
             JSON.decode!(reply.resp_body)

    item = peer_request(:get, "/v1/routes/example")
    assert item.status == 200
    assert JSON.decode!(item.resp_body) == route
    assert_received :route_page
    assert_received :route_item
    refute_received {:export, _}
  end

  test "screening collection and partner reads do not export unrelated configuration" do
    partner = %{"id" => "p1", "on_reject" => %{"action" => "discard"}}
    role = %{"realm" => "example.net", "application_id" => "s6a", "role" => "relay"}

    Agent.update(Provider, fn state ->
      state
      |> Map.put(:export, {:error, :response_too_large})
      |> put_in([:document, "partners"], [partner])
      |> put_in([:document, "roles"], [role])
    end)

    for {collection, item} <- [{"partners", partner}, {"roles", role}] do
      response = peer_request(:get, "/v1/policies/screening/" <> collection)
      assert response.status == 200

      assert JSON.decode!(response.resp_body) == %{
               "items" => [item],
               "version" => 5,
               "next_cursor" => nil
             }
    end

    response = peer_request(:get, "/v1/policies/screening/partners/p1")
    assert response.status == 200
    assert JSON.decode!(response.resp_body) == partner
    assert get_resp_header(response, "etag") == [~s("5")]
    refute_received {:export, _}
    refute_received :history
  end

  test "registered configuration replacements enforce roles, envelopes and F10 versions" do
    for {path, operation, fields} <- [
          {"/v1/backend-bindings", "replaceBackendBindings", %{"backends" => []}}
        ] do
      Agent.update(Provider, &%{&1 | version: 5})

      for token <- [@viewer, @operator] do
        assert peer_request(:put, path, token, fields).status == 403
      end

      assert peer_request(:put, path, @admin, fields).status == 428
      assert peer_request(:put, path, @admin, fields, [{"if-match", ~s("4")}]).status == 412
      assert peer_request(:put, path, @admin, %{}, [{"if-match", ~s("5")}]).status == 400

      assert peer_request(:put, path, @admin, Map.put(fields, "management_users", []), [
               {"if-match", ~s("5")}
             ]).status == 400

      reply = peer_request(:put, path, @admin, fields, [{"if-match", ~s("5")}])
      assert reply.status == 200

      assert %{"outcome" => "applied", "version" => 6, "persisted" => false, "operation_id" => id} =
               JSON.decode!(reply.resp_body)

      assert is_binary(id)
      assert_receive {:update, 5, {:replace, ^fields}, @actor}
      assert_received {:journal, "audit.intent", %{operation: ^operation}}
    end

    assert Agent.get(Provider, & &1.document["management_users"]) == @document["management_users"]
  end

  test "registered backend cold rejection, compensation and concurrent edits retain native results" do
    for {result, status, code} <- [
          {{:error, {:version_conflict, 6}}, 412, "stale_configuration_version"},
          {{:error,
            %{
              outcome: :rejected,
              version: 5,
              phase: :preparing,
              reasons: [%{field: :backends, reason: :cold_backend_change}]
            }}, 409, "restart_required"},
          {{:error, %{outcome: :rolled_back, version: 5}}, 409, "operation_failed"},
          {{:error, %{outcome: :restoration_failed, version: 5}}, 504, "operation_uncertain"}
        ] do
      Agent.update(Provider, &Map.put(&1, :result, result))

      reply =
        peer_request(:put, "/v1/backend-bindings", @admin, %{"backends" => []}, [
          {"if-match", ~s("5")}
        ])

      assert reply.status == status
      assert JSON.decode!(reply.resp_body)["code"] == code
      assert is_binary(JSON.decode!(reply.resp_body)["operation_id"])
    end
  end

  test "topology settings use narrow native reads and audited patches" do
    path = "/v1/policies/topology-hiding"
    assert peer_request(:get, path, nil).status == 401
    read = peer_request(:get, path)
    assert read.status == 200
    assert JSON.decode!(read.resp_body) == Map.drop(@document["topology_hiding"], ["partners"])
    assert get_resp_header(read, "etag") == [~s("5")]
    assert_received :topology_settings
    refute_received :history
    refute_received {:export, _}
    assert peer_request(:put, path, @admin).status == 404
    assert peer_request(:patch, path, @operator).status == 403
    assert peer_request(:patch, path, @admin).status == 428

    fields = %{"retention_days" => 40}
    write = peer_request(:patch, path, @admin, fields, [{"if-match", ~s("5")}])
    assert write.status == 200

    assert %{"outcome" => "applied", "version" => 6, "operation_id" => operation_id} =
             JSON.decode!(write.resp_body)

    assert is_binary(operation_id)
    assert_received {:update, 5, {:patch_topology_settings, ^fields}, @actor}
  end

  defp peer_request(method, path, token \\ @viewer, body \\ nil, headers \\ [], settings \\ []) do
    request =
      conn(
        method,
        "https://localhost" <> path,
        if(is_nil(body), do: "", else: JSON.encode!(body))
      )

    request =
      if token, do: put_req_header(request, "authorization", "Bearer " <> token), else: request

    request =
      if is_nil(body),
        do: request,
        else:
          put_req_header(
            request,
            "content-type",
            if(method == :patch, do: "application/merge-patch+json", else: "application/json")
          )

    request
    |> Map.update!(:req_headers, &(headers ++ &1))
    |> put_private(:management_settings, settings)
    |> Router.call(Router.init(provider: Provider))
  end

  # Non-peer resources still use trusted test bindings rather than registered routes.
  defp response(resource, token, body, precondition \\ [{"if-match", ~s("5")}]) do
    operation =
      %{
        routes: "patchConfiguration",
        screening: "patchConfiguration",
        backends: "replaceBackendBindings",
        topology: "replaceTopologyHidingPolicies"
      }[resource]

    conn(:put, "/fixture", JSON.encode!(body))
    |> put_req_header("content-type", "application/json")
    |> put_req_header("authorization", "Bearer " <> token)
    |> Map.update!(:req_headers, &(precondition ++ &1))
    |> Router.request(
      operation,
      fn actor, version, input ->
        Configuration.replace(resource, version, input, actor, Provider)
      end,
      fn {:ok, result}, id -> Map.put(result, :operation_id, id) end,
      body: :json,
      provider: Provider
    )
  end
end
