defmodule OpenDSC.Management.ConfigurationResourcesTest do
  use ExUnit.Case, async: false
  use ExUnitProperties

  import Plug.Conn
  import Plug.Test

  alias OpenDSC.Management.{Configuration, Router}

  @moduletag :capture_log
  @admin String.duplicate("a", 43)
  @viewer String.duplicate("v", 43)
  @actor %{user_id: "admin", token_id: "admin-token", role: :administrator}
  @document %{
    "schema_version" => 6,
    "peers" => [
      %{
        "id" => "existing",
        "diameter_host" => "peer.test",
        "diameter_realm" => "test",
        "enabled" => false,
        "local_identity" => "node.test"
      }
    ],
    "routes" => [],
    "default_route" => %{"peer_id" => "existing"},
    "partners" => [],
    "roles" => [],
    "backends" => [],
    "sctp_parameter_sets" => %{"set" => %{"rto_min" => 1000}},
    "management_users" => [%{"token_digest" => "synthetic-private-digest"}]
  }

  defmodule Provider do
    @admin String.duplicate("a", 43)
    @viewer String.duplicate("v", 43)

    def authenticate(@admin),
      do: {:ok, %{user_id: "admin", token_id: "admin-token", role: :administrator}}

    def authenticate(@viewer),
      do: {:ok, %{user_id: "viewer", token_id: "viewer-token", role: :viewer}}

    def authenticate(_), do: {:error, :authentication_failed}
    def emit_event(name, fields), do: :opendsc_log.emit(name, fields)

    def execute_audit(context, effect, timeout),
      do: :opendsc_audit.execute(context, effect, timeout)

    def configuration_history do
      Agent.get(__MODULE__, fn state ->
        send(state.observer, :history)
        Map.get(state, :history, {:ok, %{active_version: state.version}})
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

                {:set_peer_enabled, id, enabled} ->
                  peers =
                    Enum.map(state.document["peers"], fn
                      %{"id" => ^id} = peer -> Map.put(peer, "enabled", enabled)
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
             recover: fn _ -> {:ok, []} end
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
          backends: ~w(backends)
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
          backends: %{"backends" => []}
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
               "enabled" => true,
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

  test "absent topology schema never invokes or invents a core provider" do
    assert Configuration.read(:topology, Provider) == {:error, :unsupported}
    assert Configuration.replace(:topology, 5, %{}, @actor, Provider) == {:error, :unsupported}
    refute_received :history
    refute_received {:export, _}
    refute_received {:update, _, _, _}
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
    for history <- [{:error, :not_ready}, {:ok, %{active_version: 0}}, {:ok, %{}}] do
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
    end

    refute_received {:update, _, _, _}
  end

  # Production routes remain closed; these bindings exercise the existing HTTP
  # boundary with the real resource helper, not live endpoint/provider acceptance.
  defp response(resource, token, body, precondition \\ [{"if-match", ~s("5")}]) do
    operation =
      %{
        routes: "replaceRoutes",
        screening: "replaceScreeningPolicies",
        backends: "replaceBackendBindings"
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
