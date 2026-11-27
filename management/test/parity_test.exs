defmodule OpenDSC.Management.ParityTest do
  use ExUnit.Case, async: false
  import Plug.Conn
  import Plug.Test
  import OpenDSC.Management.TestCertificates, only: [certificate: 5]

  alias OpenDSC.Management.{CLI, CLICommands, Router}

  @moduletag timeout: 180_000
  @moduletag capture_log: true

  @admin_token String.duplicate("a", 43)
  @operator_token String.duplicate("o", 43)
  @viewer_token String.duplicate("v", 43)
  @version 5
  @backup_id "0123456789abcdef0123456789abcdef"
  @peer %{
    "id" => "matrix-peer",
    "diameter_host" => "peer.example.net",
    "diameter_realm" => "example.net",
    "direction" => "outbound",
    "address" => "127.0.0.2",
    "local_address" => "127.0.0.1",
    "local_port" => 0,
    "port" => 3868,
    "administrative_state" => "enabled"
  }
  @alarm_key {:peer_down, {:peer, "matrix-peer"}}

  defmodule Provider do
    @admin_token String.duplicate("a", 43)
    @operator_token String.duplicate("o", 43)
    @viewer_token String.duplicate("v", 43)
    @version 5
    @backup_id "0123456789abcdef0123456789abcdef"
    @peer %{
      "id" => "matrix-peer",
      "diameter_host" => "peer.example.net",
      "diameter_realm" => "example.net",
      "direction" => "outbound",
      "address" => "127.0.0.2",
      "local_address" => "127.0.0.1",
      "local_port" => 0,
      "port" => 3868,
      "enabled" => false
    }
    @alarm_key {:peer_down, {:peer, "matrix-peer"}}
    @initial_configuration %{
      "schema_version" => 1,
      "peers" => [@peer],
      "routes" => [],
      "partners" => [],
      "roles" => [],
      "backends" => [],
      "sctp_parameter_sets" => %{}
    }

    def start_link(observer),
      do: Agent.start_link(fn -> initial_state(observer) end, name: __MODULE__)

    def reset do
      Agent.update(__MODULE__, fn %{observer: observer} -> initial_state(observer) end)
    end

    def snapshot do
      Agent.get(__MODULE__, fn state ->
        Map.take(state, [:version, :configuration, :changes, :acknowledged, :actions])
      end)
    end

    def authenticate(@admin_token),
      do: observe({:authenticate, :administrator}, {:ok, actor("admin", :administrator)})

    def authenticate(@operator_token),
      do: observe({:authenticate, :operator}, {:ok, actor("operator", :operator)})

    def authenticate(@viewer_token),
      do: observe({:authenticate, :viewer}, {:ok, actor("viewer", :viewer)})

    def authenticate(_), do: {:error, :authentication_failed}

    def emit_event(name, fields),
      do: observe({:event, name, fields}, :ok)

    def execute_audit(context, effect, timeout),
      do: :opendsc_audit.execute(context, effect, timeout)

    def status,
      do:
        observe(
          :status,
          {:ok, %{liveness: :alive, readiness: :ready, phase: :ready, reasons: []}}
        )

    def peers do
      state_result(:peers, fn state ->
        items =
          Enum.map(state.configuration["peers"], fn peer ->
            %{
              configured: %{id: peer["id"]},
              administrative_state:
                if(Map.get(peer, "enabled", true), do: :enabled, else: :disabled),
              state: :disconnected
            }
          end)

        {{:ok, %{version: state.version, items: items}}, state}
      end)
    end

    def configuration_history do
      state_result(:configuration_history, fn state ->
        versions =
          state.history
          |> Map.keys()
          |> Enum.sort()
          |> Enum.map(fn version ->
            %{version: version, active: version == state.version, persisted: true}
          end)

        {{:ok, %{versions: versions}}, state}
      end)
    end

    def configuration_export(version) do
      state_result({:configuration_export, version}, fn state ->
        case Map.fetch(state.history, version) do
          {:ok, configuration} -> {{:ok, JSON.encode!(configuration)}, state}
          :error -> {{:error, :not_found}, state}
        end
      end)
    end

    def management_role(realm, application) do
      observe(
        {:management_role, realm, application},
        {:ok,
         %{
           version: @version,
           role: %{"realm" => realm, "application_id" => application, "role" => "relay"}
         }}
      )
    end

    def management_routes(limit, cursor) do
      state_result({:management_routes, limit, cursor}, fn state ->
        {:ok,
         %{
           version: state.version,
           items: state.configuration["routes"],
           next_offset: :undefined,
           fields: Map.take(state.configuration, ["default_route"])
         }}
        |> then(&{&1, state})
      end)
    end

    def management_route(id) do
      state_result({:management_route, id}, fn state ->
        reply =
          case Enum.find(state.configuration["routes"], &(&1["id"] == id)) do
            nil -> {:error, :not_found}
            route -> {:ok, %{version: state.version, route: route}}
          end

        {reply, state}
      end)
    end

    def management_screening_items(collection, limit, cursor) do
      state_result({:management_screening_items, collection, limit, cursor}, fn state ->
        items = state.configuration[Atom.to_string(collection)]
        {{:ok, %{version: state.version, items: items, next_offset: :undefined}}, state}
      end)
    end

    def management_partner(id) do
      state_result({:management_partner, id}, fn state ->
        reply =
          case Enum.find(state.configuration["partners"], &(&1["id"] == id)) do
            nil -> {:error, :not_found}
            item -> {:ok, %{version: state.version, item: item}}
          end

        {reply, state}
      end)
    end

    def management_backends(limit, cursor),
      do: management_screening_items(:backends, limit, cursor)

    def management_backend(id) do
      state_result({:management_backend, id}, fn state ->
        reply =
          case Enum.find(state.configuration["backends"], &(&1["id"] == id)) do
            nil -> {:error, :not_found}
            item -> {:ok, %{version: state.version, item: item}}
          end

        {reply, state}
      end)
    end

    def management_topology(query) do
      state_result({:management_topology, query}, fn state ->
        result =
          case query do
            :settings -> {:ok, %{version: state.version, item: %{"retention_days" => 30}}}
            {:peers, _, _} -> {:ok, %{version: state.version, items: [], next_offset: :undefined}}
            {:peer, _} -> {:error, :not_found}
          end

        {result, state}
      end)
    end

    def update_configuration(version, operation, actor) do
      state_result({:update_configuration, version, operation, actor}, fn state ->
        if match?({:replace, %{"backends" => [_ | _]}}, operation) do
          {{:error,
            %{
              outcome: :rejected,
              version: version,
              phase: :preparing,
              reasons: [%{field: :backends, reason: :cold_backend_change}]
            }}, state}
        else
          next_version = version + 1
          configuration = apply_operation(state.configuration, operation)

          next_state =
            state
            |> Map.put(:version, next_version)
            |> Map.put(:configuration, configuration)
            |> Map.put(:history, Map.put(state.history, next_version, configuration))
            |> Map.update!(:changes, &[{operation, actor.user_id} | &1])

          result =
            case operation do
              {:create_token, user_id, _role} ->
                issued(version, user_id, "matrix-created-token")

              {:rotate_token, _token_id} ->
                issued(version, "matrix-user", "matrix-rotated-token")

              {:add_role, role} ->
                {:ok, result} = applied(version)

                {:ok,
                 Map.merge(result, %{role_realm: role["realm"], role_application_id: 16_777_251})}

              {:add_topology_peer, policy} ->
                {:ok, result} = applied(version)
                {:ok, Map.put(result, :topology_peer_id, policy["peer_id"])}

              _ ->
                applied(version)
            end

          {result, next_state}
        end
      end)
    end

    def rollback_configuration(version, target, actor),
      do:
        state_result({:rollback_configuration, version, target, actor}, fn state ->
          case Map.fetch(state.history, target) do
            {:ok, configuration} ->
              next_version = version + 1

              next_state =
                state
                |> Map.put(:version, next_version)
                |> Map.put(:configuration, configuration)
                |> Map.put(:history, Map.put(state.history, next_version, configuration))
                |> Map.update!(:changes, &[{{:rollback, target}, actor.user_id} | &1])

              {applied(version), next_state}

            :error ->
              {{:error, :not_found}, state}
          end
        end)

    def active_alarms, do: observe(:active_alarms, [alarm()])

    def alarm_history(options) do
      observe(
        {:alarm_history, options},
        {:ok,
         %{
           items: [],
           next_cursor: nil,
           history_incomplete: false,
           gaps: [],
           gaps_truncated: false
         }}
      )
    end

    def acknowledge_alarm(key, operator),
      do:
        state_result({:acknowledge_alarm, key, operator}, fn state ->
          {:ok, Map.update!(state, :acknowledged, &[{key, operator} | &1])}
        end)

    def backups(options) do
      observe(
        {:backups, options},
        {:ok, %{items: [backup()], next_cursor: nil}}
      )
    end

    def backup_metadata(@backup_id), do: observe({:backup_metadata, @backup_id}, {:ok, backup()})
    def backup_metadata(_), do: {:error, :not_found}

    def create_backup,
      do:
        state_result(
          :create_backup,
          fn state ->
            result =
              {:ok,
               %{
                 backup_id: @backup_id,
                 created_at: "2026-11-18T00:00:00Z",
                 generation: state.version
               }}

            {result, Map.update!(state, :actions, &[:create_backup | &1])}
          end
        )

    def restore_backup(_backup_id, _version),
      do: observe(:restore_backup, {:error, :incompatible_state})

    def management_users do
      observe(
        :management_users,
        {:ok,
         %{
           version: @version,
           users: [%{user_id: "admin", role: :administrator, enabled: true}]
         }}
      )
    end

    def audit_history(options),
      do: observe({:audit_history, options}, {:ok, %{items: [], next_cursor: nil}})

    defp observe(call, result) do
      Agent.get(__MODULE__, fn %{observer: observer} ->
        send(observer, {:parity_core, call})
        result
      end)
    end

    defp state_result(call, fun) do
      Agent.get_and_update(__MODULE__, fn state ->
        {result, next_state} = fun.(state)
        send(state.observer, {:parity_core, call})
        {result, next_state}
      end)
    end

    defp initial_state(observer) do
      %{
        observer: observer,
        version: @version,
        configuration: @initial_configuration,
        history: %{4 => @initial_configuration, @version => @initial_configuration},
        changes: [],
        acknowledged: [],
        actions: []
      }
    end

    defp apply_operation(configuration, {:replace, fields}),
      do: Map.merge(configuration, fields)

    defp apply_operation(configuration, {:create_peer, _id, peer}),
      do: Map.update!(configuration, "peers", &(&1 ++ [peer]))

    defp apply_operation(configuration, {:remove_peer, id}),
      do: Map.update!(configuration, "peers", &Enum.reject(&1, fn peer -> peer["id"] == id end))

    defp apply_operation(configuration, {:patch_peers, fields}),
      do: Map.merge(configuration, fields)

    defp apply_operation(configuration, {:replace_peer, id, fields}) do
      Map.update!(configuration, "peers", fn peers ->
        Enum.map(peers, fn
          %{"id" => ^id} -> fields
          peer -> peer
        end)
      end)
    end

    defp apply_operation(configuration, {:patch_peer, id, fields}) do
      Map.update!(configuration, "peers", fn peers ->
        Enum.map(peers, fn
          %{"id" => ^id} = peer -> Map.merge(peer, fields)
          peer -> peer
        end)
      end)
    end

    defp apply_operation(configuration, {:set_peer_enabled, id, enabled}) do
      peers =
        Enum.map(configuration["peers"], fn
          %{"id" => ^id} = peer -> Map.put(peer, "enabled", enabled)
          peer -> peer
        end)

      Map.put(configuration, "peers", peers)
    end

    defp apply_operation(configuration, _operation), do: configuration

    defp actor(user_id, role),
      do: %{user_id: user_id, token_id: user_id <> "-token", role: role}

    defp applied(version),
      do: {:ok, %{outcome: :applied, version: version + 1, persisted: true}}

    defp issued(version, user_id, token_id) do
      {:ok,
       %{
         outcome: :applied,
         version: version + 1,
         persisted: true,
         token: String.duplicate("t", 43),
         token_id: token_id,
         user_id: user_id
       }}
    end

    defp alarm do
      %{
        key: @alarm_key,
        severity: :major,
        event_type: :communicationsAlarm,
        probable_cause: :peer_unavailable,
        specific_problem: "Peer down",
        details: %{},
        first_raised: 100,
        last_changed: 200,
        cleared_at: nil,
        acknowledged: false
      }
    end

    defp backup do
      %{
        backup_id: @backup_id,
        created_at: "2026-11-18T00:00:00Z",
        configuration_version: @version,
        verified: true
      }
    end
  end

  @curve {:namedCurve, {1, 2, 840, 10_045, 3, 1, 7}}

  setup do
    directory =
      Path.join(
        System.tmp_dir!(),
        "f15-parity-" <> Base.encode16(:crypto.strong_rand_bytes(16), case: :lower)
      )

    File.mkdir!(directory)
    File.chmod!(directory, 0o700)
    on_exit(fn -> File.rm_rf!(directory) end)

    {:ok, _} = Application.ensure_all_started(:ssl)
    {:ok, _} = Application.ensure_all_started(:bandit)

    {:ok, provider} = Provider.start_link(self())
    on_exit(fn -> if Process.alive?(provider), do: Agent.stop(provider) end)

    observer = self()

    start_supervised!(%{
      id: :opendsc_audit,
      restart: :temporary,
      start:
        {:opendsc_audit, :start_link,
         [
           %{
             write: fn name, fields, _ ->
               {:ok, _packet, message} =
                 :opendsc_audit_codec.encode(name, fields, System.system_time(:microsecond))

               timestamp = JSON.decode!(message)["ts"]
               send(observer, {:audit_write, name, Map.put(fields, :timestamp, timestamp)})
               :ok
             end,
             recover: fn _ -> {:ok, []} end,
             sequence: OpenDSC.Management.TestServices.audit_sequence()
           }
         ]}
    })

    root = :public_key.pkix_test_root_cert(~c"OpenDSC parity CA", key: @curve)
    today = Date.utc_today()
    files = certificate(directory, "management", root, Date.add(today, -1), Date.add(today, 30))
    ca_file = Path.join(directory, "ca.pem")
    File.write!(ca_file, :public_key.pem_encode([{:Certificate, root.cert, :not_encrypted}]))
    on_exit(fn -> File.rm(ca_file) end)

    options =
      Keyword.merge(files,
        scheme: :https,
        plug: {Router, provider: Provider},
        ip: {127, 0, 0, 1},
        port: 0,
        startup_log: false
      )

    listener = start_supervised!({Bandit, options})
    {:ok, {_, port}} = ThousandIsland.listener_info(listener)

    {:ok,
     %{
       base_url: "https://localhost:#{port}",
       ca_file: ca_file,
       directory: directory
     }}
  end

  test "all inventoried operations match REST and HTTPS CLI with an explicitly substituted provider",
       %{base_url: base_url, ca_file: ca_file, directory: directory} do
    roles = [
      {"viewer", @viewer_token, 0},
      {"operator", @operator_token, 1},
      {"administrator", @admin_token, 2}
    ]

    ranks = %{"viewer" => 0, "operator" => 1, "administrator" => 2}

    for entry <- CLICommands.inventory(),
        {role, token, _rank} <- roles do
      arguments = arguments(entry.arguments)

      command = entry.command ++ arguments
      {:ok, resolved} = CLICommands.resolve(command)
      request_body = request_body(entry.operation, resolved.body)
      :ok = Provider.reset()

      path =
        if entry.history_bounded,
          do: resolved.path <> "?from=0&until=9223372036854775807",
          else: resolved.path

      rest_reply = rest(resolved.method, path, request_body, token, entry.versioned)
      rest_state = Provider.snapshot()
      rest_trace = trace()

      token_path =
        if entry.token_delivery,
          do: Path.join(directory, "#{entry.operation}-#{role}"),
          else: nil

      switches =
        ["--base-url", base_url, "--ca-cert", ca_file, "--format", "json"] ++
          if(entry.versioned, do: ["--expected-version", Integer.to_string(@version)], else: []) ++
          if(token_path, do: ["--token-output", token_path], else: [])

      cli_command =
        command ++
          if(entry.history_bounded, do: ~w(--from 0 --until 9223372036854775807), else: [])

      input =
        if resolved.body == :stdin do
          {:ok, device} = StringIO.open(JSON.encode!(request_body))
          device
        else
          :stdio
        end

      :ok = Provider.reset()

      cli_result =
        try do
          CLI.run(switches ++ cli_command, environment_token: token, input: input)
        after
          if is_pid(input), do: StringIO.close(input)
        end

      cli_trace = trace()
      cli_state = Provider.snapshot()
      {cli_exit, cli_body} = cli_json(cli_result)
      rest_body = JSON.decode!(rest_reply.resp_body)

      assert cli_exit == if(rest_reply.status in 200..299, do: 0, else: 1),
             "#{entry.operation} as #{role}: CLI exit differs from REST status #{rest_reply.status}"

      assert comparable(cli_body) == comparable(rest_body),
             "#{entry.operation} as #{role}: REST/CLI result mismatch: " <>
               "CLI #{inspect(cli_body)}, REST #{inspect(rest_body)}"

      assert normalize_trace(cli_trace) == normalize_trace(rest_trace),
             "#{entry.operation} as #{role}: core calls or audit outcome differ"

      assert cli_state == rest_state,
             "#{entry.operation} as #{role}: effective provider state differs"

      expected_version =
        if entry.versioned and rest_reply.status in 200..299, do: @version + 1, else: @version

      assert rest_state.version == expected_version,
             "#{entry.operation} as #{role}: unexpected effective configuration version"

      if entry.versioned and rest_reply.status in 200..299 do
        assert rest_body["version"] == expected_version
        assert length(rest_state.changes) == 1
      else
        assert rest_state.changes == []
      end

      if entry.operation == "replaceBackendBindings" and role == "administrator" do
        assert rest_reply.status == 409
        assert rest_body["code"] == "restart_required"
      end

      if ranks[role] < ranks[entry.minimum_role] do
        assert rest_reply.status == 403
        assert rest_body["code"] == "authorization_denied"
        assert no_domain_effect?(rest_trace)
        assert rest_state.changes == []
        assert rest_state.acknowledged == []
        assert rest_state.actions == []
      end

      assert_audit(rest_trace, entry, role, rest_reply.status)

      if token_path do
        if rest_reply.status in 200..299 do
          assert File.read!(token_path) |> String.trim_trailing() ==
                   rest_body["token"]
        else
          refute File.exists?(token_path)
        end

        File.rm(token_path)
      end
    end
  end

  defp arguments(names) do
    Enum.map(names, fn
      :peer_id -> "matrix-peer"
      :route_id -> "matrix-route"
      :partner_id -> "matrix-partner"
      :backend_id -> "matrix-backend"
      :realm -> "example.net"
      :application_id -> "s6a"
      :version -> "4"
      :user_id -> "matrix-user"
      :role -> "viewer"
      :backup_id -> @backup_id
      :alarm_id -> alarm_id(@alarm_key)
      :capture_id -> "matrix-capture"
      :token_id -> "matrix-token"
    end)
  end

  defp request_body("replacePeerConfiguration", :stdin), do: @peer

  defp request_body("createPeerConfiguration", :stdin),
    do: Map.merge(@peer, %{"id" => "matrix-created-peer", "administrative_state" => "disabled"})

  defp request_body("patchPeerConfiguration", :stdin), do: %{"administrative_state" => "disabled"}

  defp request_body(operation, :stdin)
       when operation in ~w(replaceConfiguration applyConfiguration),
       do: %{"schema_version" => 1, "peers" => [@peer]}

  defp request_body("patchConfiguration", :stdin), do: %{"roles" => []}

  defp request_body(operation, :stdin) when operation in ~w(addRoute updateRoute),
    do: %{"id" => "matrix-route", "realm" => "example.net", "peers" => ["matrix-peer"]}

  defp request_body(operation, :stdin)
       when operation in ~w(addScreeningPartner updateScreeningPartner),
       do: %{"id" => "matrix-partner", "origin_host" => "peer.example.net"}

  defp request_body("addScreeningRole", :stdin),
    do: %{"realm" => "example.net", "application_id" => "s6a", "role" => "relay"}

  defp request_body("updateScreeningRole", :stdin), do: %{"role" => "relay"}

  defp request_body("addTopologyHidingPeer", :stdin),
    do: %{
      "peer_id" => "matrix-peer",
      "partner_facing_realm" => "partner.example",
      "max_host_retention_days" => 7
    }

  defp request_body("replaceBackendBindings", :stdin) do
    %{
      "backends" => [
        %{
          "id" => "matrix-backend",
          "module" => "opendsc_app",
          "local_identity" => "backend.example.net",
          "applications" => [16_777_251]
        }
      ]
    }
  end

  defp request_body(_operation, :stdin), do: %{}
  defp request_body(_operation, body), do: body

  defp rest(method, path, body, token, versioned) do
    has_body = is_map(body)
    body = if is_map(body), do: JSON.encode!(body), else: ""

    request =
      conn(method, "https://localhost" <> path, body)
      |> put_req_header("authorization", "Bearer " <> token)

    request =
      if has_body,
        do:
          put_req_header(
            request,
            "content-type",
            if(method == :patch, do: "application/merge-patch+json", else: "application/json")
          ),
        else: request

    request =
      if versioned,
        do: put_req_header(request, "if-match", ~s("#{@version}")),
        else: request

    Router.call(request, Router.init(provider: Provider))
  end

  defp cli_json({exit, stdout, stderr}) do
    output = if IO.iodata_length(stdout) > 0, do: stdout, else: stderr
    {exit, output |> IO.iodata_to_binary() |> JSON.decode!()}
  end

  defp comparable(%{"code" => _, "status" => _} = body) do
    body
    |> Map.take(~w(code status outcome operation_id current_version restart_required reasons))
    |> Map.drop(["operation_id"])
  end

  defp comparable(body), do: Map.drop(body, ["operation_id", "token"])

  defp trace, do: trace(%{core: [], audit: []})

  defp trace(acc) do
    receive do
      {:parity_core, call} -> trace(%{acc | core: [call | acc.core]})
      {:audit_write, name, fields} -> trace(%{acc | audit: [{name, fields} | acc.audit]})
    after
      0 -> %{core: Enum.reverse(acc.core), audit: Enum.reverse(acc.audit)}
    end
  end

  defp normalize_trace(trace) do
    %{
      core:
        Enum.map(trace.core, fn
          {:event, name, fields} -> {:event, name, Map.drop(fields, [:operation_id])}
          call -> call
        end),
      audit:
        Enum.map(trace.audit, fn {name, fields} ->
          {name, Map.drop(fields, [:event_id, :operation_id, :timestamp, :sequence])}
        end)
    }
  end

  defp no_domain_effect?(trace) do
    Enum.all?(trace.core, fn
      {:authenticate, _role} -> true
      {:event, _name, _fields} -> true
      _ -> false
    end)
  end

  defp assert_audit(trace, entry, role, status) do
    if entry.audited do
      assert length(trace.audit) == 2,
             "#{entry.operation} as #{role}: audit intent/outcome missing"

      [{intent_name, intent}, {outcome_name, outcome}] = trace.audit
      role_atom = String.to_existing_atom(role)
      actor_id = if role == "administrator", do: "admin", else: role

      assert intent_name == "audit.intent"
      assert intent.actor_id == actor_id
      assert intent.actor_role == role_atom
      assert intent.operation == entry.operation
      assert intent.version == if(entry.versioned, do: @version, else: :null)
      assert intent.result == :pending
      assert is_binary(intent.operation_id)
      assert is_binary(intent.event_id)
      assert is_integer(intent.sequence) and intent.sequence > 0
      assert {:ok, _, 0} = DateTime.from_iso8601(intent.timestamp)

      assert outcome_name == "audit.outcome"
      assert outcome.operation_id == intent.operation_id
      assert outcome.sequence > intent.sequence
      assert outcome.actor_id == actor_id
      assert outcome.actor_role == role_atom
      assert outcome.operation == entry.operation
      assert outcome.result == outcome_class(status)
      assert is_binary(outcome.event_id)
      assert {:ok, _, 0} = DateTime.from_iso8601(outcome.timestamp)

      expected_version =
        cond do
          entry.versioned and status in 200..299 -> @version + 1
          entry.versioned -> @version
          true -> :null
        end

      if entry.versioned do
        assert outcome.version == expected_version
      else
        assert outcome.version in [:null, @version]
      end
    else
      assert trace.audit == [],
             "#{entry.operation} as #{role}: read unexpectedly wrote audit data"
    end
  end

  defp outcome_class(status) when status == 403, do: :denied
  defp outcome_class(status) when status in 200..299, do: :success
  defp outcome_class(_), do: :failed

  defp alarm_id(key) do
    key
    |> :erlang.term_to_binary([:deterministic])
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.url_encode64(padding: false)
  end
end
