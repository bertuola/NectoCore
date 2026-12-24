defmodule OpenDSC.Management.OperationsTest do
  use ExUnit.Case, async: false
  use ExUnitProperties

  import ExUnit.CaptureLog

  alias OpenDSC.Management.{Operations, Router}

  @moduletag :capture_log

  @admin String.duplicate("a", 43)
  @operator String.duplicate("o", 43)
  @viewer String.duplicate("v", 43)
  @contract Path.expand("../openapi.json", __DIR__) |> File.read!() |> JSON.decode!()

  defmodule Provider do
    @admin String.duplicate("a", 43)
    @operator String.duplicate("o", 43)
    @viewer String.duplicate("v", 43)

    def authenticate(token) do
      role =
        case token do
          @admin -> :administrator
          @operator -> :operator
          @viewer -> :viewer
          _ -> nil
        end

      if role,
        do: {:ok, %{user_id: "alice", token_id: "credential-id", role: role}},
        else: {:error, :authentication_failed}
    end

    def execute_audit(context, effect, timeout),
      do: :necto_audit.execute(context, effect, timeout)

    def emit_event(name, fields), do: :necto_core_log.emit(name, fields)
  end

  defmodule BodyAdapter do
    def read_req_body({inner, observer, mode}, options) do
      send(observer, {:request_body_process, self()})

      case mode do
        :normal ->
          {tag, bytes, next} = Plug.Adapters.Test.Conn.read_req_body(inner, options)
          {tag, bytes, {next, observer, mode}}

        :timeout ->
          {:error, :timeout}

        :crash ->
          raise "private-request-adapter-payload"
      end
    end

    def send_resp({inner, observer, mode}, status, headers, body) do
      {:ok, sent, next} = Plug.Adapters.Test.Conn.send_resp(inner, status, headers, body)
      {:ok, sent, {next, observer, mode}}
    end
  end

  defmodule ChangingAuthority do
    def authenticate(_) do
      case :ets.lookup(__MODULE__, :actor) do
        [{:actor, actor}] -> {:ok, actor}
        [] -> {:error, :authentication_failed}
      end
    end

    defdelegate execute_audit(context, effect, timeout),
      to: OpenDSC.Management.OperationsTest.Provider

    defdelegate emit_event(name, fields), to: OpenDSC.Management.OperationsTest.Provider
  end

  setup do
    caller = self()

    writer = fn name, fields, _ ->
      send(caller, {:journal, name, fields})
      :ok
    end

    owner =
      start_supervised!(%{
        id: :audit,
        start:
          {:necto_audit, :start_link,
           [
             %{
               write: writer,
               recover: fn _ -> {:ok, []} end,
               sequence: OpenDSC.Management.TestServices.audit_sequence()
             }
           ]},
        restart: :temporary
      })

    %{owner: owner}
  end

  test "authenticates before unknown-operation lookup and never invokes an unregistered effect" do
    effect = fn _, _ -> flunk("unregistered effect ran") end

    assert {:audited, {:error, :unauthenticated}, id} =
             Operations.execute("not-an-operation", [], effect, provider: Provider)

    assert_receive {:journal, "audit.intent",
                    %{operation_id: ^id, actor_id: :null, actor_role: :null}}

    assert_receive {:journal, "audit.outcome", %{operation_id: ^id, result: :denied}}

    assert Operations.execute("not-an-operation", headers(@admin), effect, provider: Provider) ==
             {:error, :not_found}

    refute_receive {:journal, _, _}
  end

  test "unauthenticated health and protected operations disclose no state or route distinction" do
    for operation <- ["getLiveness", "getReadiness", "getPeerConfigurations", "listAuditHistory"] do
      assert {:audited, {:error, :unauthenticated}, id} =
               Operations.execute(operation, [], fn _, _ -> flunk("unauthenticated effect") end,
                 provider: Provider
               )

      assert_receive {:journal, "audit.intent", %{operation_id: ^id, actor_id: :null}}
      assert_receive {:journal, "audit.outcome", %{operation_id: ^id, result: :denied}}
    end

    refute_receive {:journal, _, _}
  end

  test "auth none runs tokenless viewer reads unaudited and still guards privileged operations",
       %{owner: owner} do
    effect = fn actor, version -> {:ok, {actor, version}} end

    assert Operations.execute("getPeerConfigurations", [], effect,
             provider: Provider,
             anonymous: true
           ) ==
             {:ok, {%{user_id: "anonymous", token_id: "anonymous", role: :viewer}, :null}}

    refute_receive {:journal, _, _}

    for operation <- ["createBackup", "listAuditHistory", "not-an-operation"] do
      assert {:audited, {:error, :unauthenticated}, id} =
               Operations.execute(operation, [], fn _, _ -> flunk("anonymous effect") end,
                 provider: Provider,
                 anonymous: true
               )

      assert_receive {:journal, "audit.intent", %{operation_id: ^id, actor_id: :null}}
      assert_receive {:journal, "audit.outcome", %{operation_id: ^id, result: :denied}}
    end

    assert {:audited, {:error, :unauthenticated}, _} =
             Operations.execute(
               "getPeerConfigurations",
               headers(String.duplicate("x", 43)),
               effect,
               provider: Provider,
               anonymous: true
             )

    assert {:audited, {:ok, {%{role: :administrator}, :null}}, _} =
             Operations.execute("createBackup", headers(@admin), effect,
               provider: Provider,
               anonymous: true
             )

    GenServer.stop(owner)

    assert {:ok, {%{user_id: "anonymous"}, :null}} =
             Operations.execute("getMetrics", [], effect, provider: Provider, anonymous: true)
  end

  test "anonymous audit failures have the same response for known and unknown operations",
       %{owner: owner} do
    GenServer.stop(owner)

    log =
      capture_log([formatter: {:necto_json_formatter, %{}}], fn ->
        for operation <- ["not-an-operation", "getLiveness", "listAuditHistory"] do
          assert Operations.execute(operation, [], fn _, _ -> flunk("anonymous effect") end,
                   provider: Provider
                 ) == {:error, %{reason: :audit_failure}}
        end
      end)

    events = log |> String.split("\n", trim: true) |> Enum.map(&JSON.decode!/1)
    denials = Enum.filter(events, &(&1["event"] == "authorization.denied"))
    requests = Enum.filter(events, &(&1["event"] == "management.request"))
    assert length(denials) == 3
    assert length(requests) == 3
    assert Enum.all?(denials, &(&1["details"]["result"] == "denied"))
    assert Enum.all?(requests, &(&1["details"]["result"] == "failed"))
  end

  test "authenticated role denials are durable and emit safe shared-format events" do
    log =
      capture_log([formatter: {:necto_json_formatter, %{}}], fn ->
        assert {:audited, {:error, :forbidden}, id} =
                 Operations.execute(
                   "removePeer",
                   headers(@viewer),
                   fn _, _ -> flunk("forbidden effect ran") end,
                   provider: Provider
                 )

        assert_receive {:journal, "audit.intent", %{operation_id: ^id, actor_role: :viewer}}
        assert_receive {:journal, "audit.outcome", %{operation_id: ^id, result: :denied}}
      end)

    events = log |> String.split("\n", trim: true) |> Enum.map(&JSON.decode!/1)
    assert Enum.any?(events, &(&1["event"] == "authorization.denied"))
    assert Enum.any?(events, &(&1["event"] == "management.request"))
    assert Enum.all?(events, &(&1["details"]["actor_id"] == "alice"))
    refute log =~ @viewer
    refute log =~ "credential-id"
  end

  test "DOIC ledger provisioning is administrator-only and requires audit", %{owner: owner} do
    caller = self()

    effect = fn _, :null ->
      send(caller, :ledger_effect)
      :ok
    end

    for token <- [@viewer, @operator] do
      assert {:audited, {:error, :forbidden}, id} =
               Operations.execute("provisionDoicSequenceLedger", headers(token), effect,
                 provider: Provider
               )

      assert_receive {:journal, "audit.intent", %{operation_id: ^id}}
      assert_receive {:journal, "audit.outcome", %{operation_id: ^id, result: :denied}}
      refute_received :ledger_effect
    end

    assert {:audited, :ok, id} =
             Operations.execute("provisionDoicSequenceLedger", headers(@admin), effect,
               provider: Provider
             )

    assert_receive first
    assert {:journal, "audit.intent", %{operation_id: ^id}} = first
    assert_receive second
    assert second == :ledger_effect
    assert_receive third
    assert {:journal, "audit.outcome", %{operation_id: ^id, result: :success}} = third

    GenServer.stop(owner)

    assert {:error, %{reason: :audit_failure}} =
             Operations.execute("provisionDoicSequenceLedger", headers(@admin), effect,
               provider: Provider
             )

    assert {:error, %{reason: :audit_failure}} =
             Operations.execute("provisionDoicSequenceLedger", headers(@admin), effect,
               provider: Provider,
               native_command: true
             )

    refute_received :ledger_effect
  end

  test "DOIC provisioning never reports success when audit outcome is uncertain", %{owner: owner} do
    GenServer.stop(owner)
    caller = self()

    writer = fn
      "audit.intent", _, _ -> :ok
      "audit.outcome", _, _ -> {:error, :audit_failure}
    end

    {:ok, failing_owner} =
      :necto_audit.start_link(%{
        write: writer,
        recover: fn _ -> {:ok, []} end,
        sequence: OpenDSC.Management.TestServices.audit_sequence()
      })

    try do
      assert {:error, %{reason: :uncertain, operation_id: id}} =
               Operations.execute(
                 "provisionDoicSequenceLedger",
                 headers(@admin),
                 fn _, _ ->
                   send(caller, :ledger_effect)
                   :ok
                 end,
                 provider: Provider
               )

      assert is_binary(id)
      assert_receive :ledger_effect
    after
      GenServer.stop(failing_owner)
    end
  end

  test "all contract operations enforce roles, audit policy and version preconditions before effects" do
    ranks = %{"viewer" => 0, "operator" => 1, "administrator" => 2}
    caller = self()

    for {_path, item} <- @contract["paths"],
        {_method, %{"operationId" => operation} = contract} <- item,
        {role, token} <- [{"viewer", @viewer}, {"operator", @operator}, {"administrator", @admin}] do
      allowed =
        if operation == "getMetrics",
          do: role == "viewer",
          else: ranks[role] >= ranks[contract["x-required-role"]]

      versioned =
        Enum.any?(Map.get(contract, "parameters", []), fn parameter ->
          parameter["$ref"] == "#/components/parameters/IfMatch"
        end)

      expected_version = if versioned, do: 5, else: :null

      effect = fn actor, version ->
        send(caller, {:effect, operation, Atom.to_string(actor.role), version})
        {:ok, :provider_result}
      end

      result =
        Operations.execute(
          operation,
          headers(token) ++ [{"if-match", ~s("5")}],
          effect,
          provider: Provider,
          context: %{owner_id: "alice", capture_mode: :masked}
        )

      original = if allowed, do: {:ok, :provider_result}, else: {:error, :forbidden}

      if contract["x-audit-required"] do
        assert {:audited, ^original, id} = result
        assert_receive {:journal, "audit.intent", %{operation_id: ^id}}
        assert_receive {:journal, "audit.outcome", %{operation_id: ^id}}
      else
        assert result == original
        refute_received {:journal, _, _}
      end

      if allowed do
        assert_receive {:effect, ^operation, ^role, ^expected_version}
      else
        refute_received {:effect, _, _, _}
      end
    end
  end

  test "valid preconditions and authenticated context reach the effect only after intent" do
    caller = self()

    assert {:audited, {:ok, %{version: 6, persisted: false}}, _} =
             Operations.execute(
               "createPeerConfiguration",
               headers(@admin) ++ [{"if-match", ~s("5")}],
               fn actor, version ->
                 send(caller, {:effect, actor, version})
                 {:ok, %{version: 6, persisted: false}}
               end,
               provider: Provider
             )

    assert_receive first
    assert {:journal, "audit.intent", %{version: 5}} = first
    assert_receive {:effect, %{user_id: "alice", role: :administrator}, 5}
    assert_receive {:journal, "audit.outcome", %{version: 6, result: :success}}
  end

  test "missing preconditions are audited failures and never reach providers" do
    assert {:audited, {:error, :precondition_required}, _} =
             Operations.execute(
               "createPeerConfiguration",
               headers(@admin),
               fn _, _ -> flunk("effect without precondition") end,
               provider: Provider
             )

    assert_receive {:journal, "audit.intent", %{version: :null}}
    assert_receive {:journal, "audit.outcome", %{result: :failed}}
  end

  property "generated malformed If-Match values never reach protected effects" do
    caller = self()

    check all(value <- binary(max_length: 128), max_runs: 128) do
      malformed = "invalid-" <> Base.encode16(value, case: :lower)

      assert {:audited, {:error, :invalid_request}, id} =
               Operations.execute(
                 "patchConfiguration",
                 headers(@admin) ++ [{"if-match", malformed}],
                 fn _, _ ->
                   send(caller, :protected_effect)
                   {:ok, :applied}
                 end,
                 provider: Provider
               )

      assert_receive {:journal, "audit.intent", %{operation_id: ^id, version: :null}}
      assert_receive {:journal, "audit.outcome", %{operation_id: ^id, result: :failed}}
      refute_received :protected_effect
    end
  end

  test "request body I/O stays on the HTTP process while admitted effects receive verified context" do
    caller = self()

    response =
      Router.request(
        request_conn(~s({"actor":"forged-user","provider":"forged-provider","value":1}), @admin),
        "patchConfiguration",
        fn actor, 5, input ->
          assert actor.user_id == "alice"
          assert actor.role == :administrator
          assert input["actor"] == "forged-user"
          send(caller, {:request_effect_process, self()})
          {:ok, %{version: 6, persisted: false}}
        end,
        fn {:ok, result}, id -> Map.put(result, :operation_id, id) end,
        provider: Provider,
        body: :json
      )

    assert response.status == 200
    assert JSON.decode!(response.resp_body)["persisted"] == false
    assert_receive {:request_body_process, ^caller}
    assert_receive {:request_effect_process, worker}
    refute worker == caller
    assert_receive {:journal, "audit.intent", %{}}
    assert_receive {:journal, "audit.outcome", %{result: :success}}
  end

  test "malformed body errors cannot bypass authentication, role checks or unknown-operation concealment" do
    caller = self()

    log =
      capture_log([formatter: {:necto_json_formatter, %{}}], fn ->
        for {token, operation, status} <- [
              {@admin, "patchConfiguration", 400},
              {@viewer, "patchConfiguration", 403},
              {"invalid", "patchConfiguration", 401},
              {@admin, "not-an-operation", 404},
              {@viewer, "not-an-operation", 404},
              {"invalid", "not-an-operation", 401}
            ] do
          response =
            Router.request(
              request_conn(~s({"private-request-body":), token),
              operation,
              fn _, _, _ -> flunk("invalid or forbidden request reached a provider") end,
              fn _, _ -> flunk("invalid request reached a success projection") end,
              provider: Provider,
              body: :json
            )

          assert response.status == status
          assert_receive {:request_body_process, ^caller}
          refute response.resp_body =~ "private-request-body"

          assert Plug.Conn.get_resp_header(response, "content-type") == [
                   "application/problem+json; charset=utf-8"
                 ]

          if status != 404 do
            id = JSON.decode!(response.resp_body)["operation_id"]
            assert_receive {:journal, "audit.intent", %{operation_id: ^id}}
            assert_receive {:journal, "audit.outcome", %{operation_id: ^id}}
          else
            refute_received {:journal, _, _}
          end
        end
      end)

    refute log =~ "private-request-body"
    refute log =~ @admin
    refute log =~ @viewer
    events = log |> String.split("\n", trim: true) |> Enum.map(&JSON.decode!/1)
    assert Enum.count(events, &(&1["event"] == "management.request")) == 6
    assert Enum.count(events, &(&1["event"] == "authorization.denied")) == 3
  end

  test "body failures are audited without resource effects or leaked adapter exceptions" do
    log =
      capture_log([formatter: {:necto_json_formatter, %{}}], fn ->
        for {body, mode, options, status} <- [
              {~s({"a":1,"a":2}), :normal, [], 400},
              {~s({"nested":{}}), :normal, [json_max_depth: 1], 400},
              {~s({"large":true}), :normal, [request_max_bytes: 4], 413},
              {"", :normal, [], 400},
              {"{}", :timeout, [], 408},
              {"{}", :crash, [], 400}
            ] do
          response =
            Router.request(
              request_conn(body, @admin, mode),
              "patchConfiguration",
              fn _, _, _ -> flunk("invalid body reached a resource provider") end,
              fn _, _ -> flunk("invalid body was projected") end,
              [provider: Provider, body: :json] ++ options
            )

          assert response.status == status
          id = JSON.decode!(response.resp_body)["operation_id"]
          assert_receive {:journal, "audit.intent", %{operation_id: ^id}}
          assert_receive {:journal, "audit.outcome", %{operation_id: ^id, result: :failed}}
        end
      end)

    refute log =~ "private-request-adapter-payload"
  end

  test "invalid media and missing preconditions stay inside the audited request boundary" do
    for {header, status} <- [{"content-type", 415}, {"if-match", 428}] do
      connection =
        if header == "content-type",
          do: request_conn("{}", @admin) |> Plug.Conn.put_req_header(header, "text/plain"),
          else: request_conn("{", @admin) |> Plug.Conn.delete_req_header(header)

      response =
        Router.request(
          connection,
          "patchConfiguration",
          fn _, _, _ -> flunk("invalid request reached the provider") end,
          fn _, _ -> flunk("invalid request was projected") end,
          provider: Provider,
          body: :json
        )

      assert response.status == status
      assert_receive {:journal, "audit.intent", %{}}
      assert_receive {:journal, "audit.outcome", %{result: :failed}}
    end
  end

  test "bodyless operations reject representations and accept genuinely absent input" do
    for {body, status} <- [{"", 200}, {"{}", 400}, {"null", 400}] do
      response =
        Router.request(
          request_conn(body, @viewer),
          "getRoutes",
          fn _, :null, nil -> {:ok, %{routes: []}} end,
          fn {:ok, result}, nil -> result end,
          provider: Provider
        )

      assert response.status == status
      refute_received {:journal, _, _}
    end
  end

  test "request input failures do not bypass anonymous audit unavailability", %{owner: owner} do
    GenServer.stop(owner)

    for operation <- ["not-an-operation", "patchConfiguration", "getLiveness"] do
      response =
        Router.request(
          request_conn("{", "invalid"),
          operation,
          fn _, _, _ -> flunk("anonymous request ran an effect") end,
          fn _, _ -> flunk("anonymous request was projected") end,
          provider: Provider,
          body: :json
        )

      assert response.status == 503
      assert JSON.decode!(response.resp_body)["code"] == "audit_unavailable"
    end
  end

  test "the HTTP boundary preserves original results and prevents forbidden controller effects" do
    caller = self()

    for {token, status} <- [{@admin, 200}, {@viewer, 403}, {"invalid", 401}] do
      connection =
        Plug.Test.conn(:put, "/v1/routes")
        |> Plug.Conn.put_req_header("authorization", "Bearer " <> token)
        |> Plug.Conn.put_req_header("if-match", ~s("5"))

      response =
        Router.operation(
          connection,
          "patchConfiguration",
          fn _, _ ->
            send(caller, :controller_effect)
            {:ok, %{version: 6, persisted: false}}
          end,
          fn {:ok, result}, id -> Map.put(result, :operation_id, id) end,
          provider: Provider
        )

      assert response.status == status
      body = JSON.decode!(response.resp_body)
      id = body["operation_id"]
      assert is_binary(id)
      assert_receive {:journal, "audit.intent", %{operation_id: ^id}}
      assert_receive {:journal, "audit.outcome", %{operation_id: ^id}}

      if status == 200 do
        assert_receive :controller_effect
        assert body["version"] == 6
        assert body["persisted"] == false
      else
        refute_received :controller_effect
      end
    end
  end

  test "an undeliverable successful mutation retains its applied outcome and audit correlation" do
    connection =
      Plug.Test.conn(:put, "/v1/routes")
      |> Plug.Conn.put_req_header("authorization", "Bearer " <> @admin)
      |> Plug.Conn.put_req_header("if-match", ~s("5"))

    response =
      Router.operation(
        connection,
        "patchConfiguration",
        fn _, _ -> {:ok, %{data: String.duplicate("x", 100), persisted: false}} end,
        fn {:ok, result}, _ -> result end,
        provider: Provider,
        response_max_bytes: 32
      )

    assert response.status == 502
    body = JSON.decode!(response.resp_body)
    assert body["code"] == "result_too_large"
    assert body["outcome"] == "applied"
    id = body["operation_id"]
    assert_receive {:journal, "audit.outcome", %{operation_id: ^id, result: :success}}
  end

  test "HTTP core failures bypass projection and ordinary reads do not need audit admission" do
    connection =
      Plug.Test.conn(:put, "/v1/routes")
      |> Plug.Conn.put_req_header("authorization", "Bearer " <> @admin)
      |> Plug.Conn.put_req_header("if-match", ~s("5"))

    response =
      Router.operation(
        connection,
        "patchConfiguration",
        fn _, _ -> {:error, {:version_conflict, 6}} end,
        fn _, _ -> flunk("core failure was projected as a success") end,
        provider: Provider
      )

    assert response.status == 412
    assert JSON.decode!(response.resp_body)["current_version"] == 6
    assert_receive {:journal, "audit.intent", %{}}
    assert_receive {:journal, "audit.outcome", %{result: :failed}}

    connection =
      Plug.Test.conn(:get, "/v1/routes")
      |> Plug.Conn.put_req_header("authorization", "Bearer " <> @viewer)

    response =
      Router.operation(
        connection,
        "getRoutes",
        fn _, _ -> {:ok, %{version: 6, routes: []}} end,
        fn {:ok, result}, nil -> result end,
        provider: Provider
      )

    assert response.status == 200
    assert JSON.decode!(response.resp_body) == %{"version" => 6, "routes" => []}
    refute_received {:journal, _, _}
  end

  test "invalid response configuration is rejected before a controller effect" do
    for options <- [[status: 204], [response_max_bytes: 0]] do
      assert_raise ArgumentError, fn ->
        Router.operation(
          Plug.Test.conn(:put, "/v1/routes"),
          "patchConfiguration",
          fn _, _ -> flunk("invalid server configuration reached an effect") end,
          fn _, _ -> flunk("invalid server configuration reached projection") end,
          options
        )
      end

      refute_received {:journal, _, _}
    end
  end

  test "cold endpoint limits govern common input, output and core deadlines" do
    settings = [request_max_bytes: 8, response_max_bytes: 32, core_timeout_ms: 100]
    limits = OpenDSC.Management.Endpoint.init(Keyword.put(settings, :keyfile, "/private/key"))
    refute Keyword.has_key?(limits, :keyfile)
    endpoint = OpenDSC.Management.Endpoint.call(Plug.Test.conn(:get, "/"), limits)

    for {body, effect, expected} <- [
          {~s({"long":"body"}), fn _, _, _ -> flunk("oversized input reached core") end, 413},
          {"", fn _, _, _ -> {:ok, String.duplicate("x", 100)} end, 502},
          {"", fn _, _, _ -> Process.sleep(1000) end, 504}
        ] do
      connection =
        request_conn(body, @viewer)
        |> Plug.Conn.put_private(:management_settings, endpoint.private.management_settings)

      response =
        Router.request(
          connection,
          "getRoutes",
          effect,
          fn {:ok, value}, _ -> %{value: value} end,
          provider: Provider,
          request_max_bytes: 1_048_576,
          response_max_bytes: 1_048_576,
          timeout_ms: 1000
        )

      assert response.status == expected
    end
  end

  test "bare successful core acknowledgements retain their audit envelope" do
    for {operation, token} <- [{"acknowledgeAlarm", @operator}, {"getLiveness", @viewer}] do
      connection =
        Plug.Test.conn(:post, "/")
        |> Plug.Conn.put_req_header("authorization", "Bearer " <> token)

      response =
        Router.operation(
          connection,
          operation,
          fn _, _ -> :ok end,
          fn :ok, id -> %{operation_id: id} end,
          provider: Provider
        )

      assert response.status == 200
      id = JSON.decode!(response.resp_body)["operation_id"]

      if operation == "acknowledgeAlarm" do
        assert is_binary(id)
        assert_receive {:journal, "audit.intent", %{operation_id: ^id}}
        assert_receive {:journal, "audit.outcome", %{operation_id: ^id, result: :success}}
      else
        assert is_nil(id)
        refute_received {:journal, _, _}
      end
    end
  end

  test "HTTP projection exceptions cannot expose provider payloads or imply no effect" do
    connection =
      Plug.Test.conn(:put, "/v1/routes")
      |> Plug.Conn.put_req_header("authorization", "Bearer " <> @admin)
      |> Plug.Conn.put_req_header("if-match", ~s("5"))

    log =
      capture_log([formatter: {:necto_json_formatter, %{}}], fn ->
        for projection <- [
              fn _, _ -> raise "private-projection-payload" end,
              fn _, _ -> exit({:private, "private-projection-payload"}) end,
              fn _, _ -> throw({:private, "private-projection-payload"}) end
            ] do
          response =
            Router.operation(
              connection,
              "patchConfiguration",
              fn _, _ -> {:ok, :changed} end,
              projection,
              provider: Provider
            )

          assert response.status == 500
          assert JSON.decode!(response.resp_body)["outcome"] == "applied"
          refute response.resp_body =~ "private-projection-payload"
        end
      end)

    refute log =~ "private-projection-payload"
    assert log =~ "core_failure"
  end

  test "audit failure prevents privileged reads as well as mutations", %{owner: owner} do
    GenServer.stop(owner)

    for operation <- ["listAuditHistory", "listManagementUsers", "createBackup"] do
      assert Operations.execute(
               operation,
               headers(@admin),
               fn _, _ -> flunk("unaudited privileged effect") end,
               provider: Provider
             ) == {:error, %{reason: :audit_failure}}
    end
  end

  test "ordinary reads remain available without audit and contain provider exceptions",
       %{owner: owner} do
    GenServer.stop(owner)

    assert Operations.execute(
             "getRoutes",
             headers(@viewer),
             fn %{role: :viewer}, :null -> {:ok, %{routes: []}} end,
             provider: Provider
           ) == {:ok, %{routes: []}}

    for failure <- [
          fn -> raise "synthetic-provider-secret" end,
          fn -> exit({:synthetic_exit, "synthetic-provider-secret"}) end,
          fn -> throw({:synthetic_throw, "synthetic-provider-secret"}) end
        ] do
      log =
        capture_log([formatter: {:necto_json_formatter, %{}}], fn ->
          assert Operations.execute(
                   "getRoutes",
                   headers(@viewer),
                   fn _, _ -> failure.() end,
                   provider: Provider
                 ) == {:error, :uncertain}
        end)

      refute log =~ "synthetic-provider-secret"

      line =
        log
        |> String.split("\n", trim: true)
        |> Enum.find(
          &(String.contains?(&1, ~s("event":"management.request")) and
              String.contains?(&1, ~s("operation":"getRoutes")) and
              String.contains?(&1, ~s("result":"uncertain")))
        )

      assert JSON.decode!(line)["details"]["result"] == "uncertain"
    end
  end

  test "ordinary core reads obey the bounded call deadline" do
    caller = self()

    assert Operations.execute(
             "getRoutes",
             headers(@viewer),
             fn _, _ ->
               send(caller, {:worker, self()})
               receive do: (:never -> :ok)
             end,
             provider: Provider,
             timeout_ms: 100
           ) == {:error, :core_timeout}

    assert_receive {:worker, worker}
    refute Process.alive?(worker)
  end

  test "revocation or role change during admission never retains the earlier permission",
       %{owner: owner} do
    GenServer.stop(owner)
    table = :ets.new(ChangingAuthority, [:named_table, :public])
    actor = %{user_id: "alice", token_id: "credential-id", role: :administrator}

    try do
      for change <- [:revoked, :demoted] do
        :ets.insert(table, {:actor, actor})

        writer = fn name, _, _ ->
          if name == "audit.intent" do
            case change do
              :revoked -> :ets.delete(table, :actor)
              :demoted -> :ets.insert(table, {:actor, %{actor | role: :viewer}})
            end
          end

          :ok
        end

        {:ok, admitted} =
          :necto_audit.start_link(%{
            write: writer,
            recover: fn _ -> {:ok, []} end,
            sequence: OpenDSC.Management.TestServices.audit_sequence()
          })

        try do
          expected = if change == :revoked, do: :unauthenticated, else: :forbidden

          assert {:audited, {:error, ^expected}, _} =
                   Operations.execute(
                     "listAuditHistory",
                     headers(@admin),
                     fn _, _ -> flunk("stale authority reached provider") end,
                     provider: ChangingAuthority
                   )
        after
          GenServer.stop(admitted)
        end
      end
    after
      :ets.delete(table)
    end
  end

  defp request_conn(body, token, mode \\ :normal) do
    connection =
      Plug.Test.conn(:put, "/v1/routes", body)
      |> Plug.Conn.put_req_header("content-type", "application/json")
      |> Plug.Conn.put_req_header("authorization", "Bearer " <> token)
      |> Plug.Conn.put_req_header("if-match", ~s("5"))

    {Plug.Adapters.Test.Conn, inner} = connection.adapter
    %{connection | adapter: {BodyAdapter, {inner, self(), mode}}}
  end

  defp headers(token), do: [{"authorization", "Bearer " <> token}]
end
