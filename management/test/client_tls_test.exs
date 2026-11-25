defmodule OpenDSC.Management.ClientTLSTest do
  use ExUnit.Case, async: false
  import OpenDSC.Management.TestCertificates
  alias OpenDSC.Management.{Client, CLICommands, CLI}
  @moduletag :tmp_dir
  @moduletag :capture_log
  @token String.duplicate("t", 43)
  @curve {:namedCurve, {1, 2, 840, 10_045, 3, 1, 7}}

  defmodule Server do
    import Plug.Conn
    def init(options), do: options

    def call(conn, {observer, mode}) do
      {:ok, body, conn} = read_body(conn, length: 1_048_576)
      send(observer, {:https_request, conn.method, conn.request_path, conn.req_headers, body})
      send(observer, {:https_query, conn.query_string})

      case mode do
        :ok ->
          conn |> put_resp_content_type("application/json") |> send_resp(200, ~s({"items":[]}))

        :issue ->
          issue(conn)

        {:failed_delivery, path} ->
          File.chmod!(path, 0o640)
          issue(conn)

        :problem ->
          conn
          |> put_resp_content_type("application/problem+json")
          |> send_resp(
            409,
            JSON.encode!(%{
              type: "about:blank",
              title: "Restart required",
              status: 409,
              code: "restart_required",
              restart_required: true,
              outcome: "not_applied",
              reasons: [%{field: "routes", reason: "cold_change", index: 0}],
              detail: "private-server-payload"
            })
          )

        :redirect ->
          conn |> put_resp_header("location", "/elsewhere") |> send_resp(302, "")

        :retry ->
          conn
          |> put_resp_header("retry-after", "0")
          |> put_resp_content_type("application/problem+json")
          |> send_resp(
            503,
            ~s({"type":"about:blank","title":"Unavailable","status":503,"code":"core_unavailable"})
          )

        :slow ->
          Process.sleep(1000)
          send_resp(conn, 200, "{}")

        :large ->
          conn
          |> put_resp_content_type("application/json")
          |> send_resp(200, String.duplicate("s", 1_048_577))

        :headers ->
          conn
          |> put_resp_header("x-oversized", String.duplicate("s", 10_241))
          |> put_resp_content_type("application/json")
          |> send_resp(200, "{}")

        :dribble ->
          conn = conn |> put_resp_content_type("application/json") |> send_chunked(200)

          Enum.reduce_while(1..10, conn, fn _, conn ->
            Process.sleep(40)

            case chunk(conn, " ") do
              {:ok, conn} -> {:cont, conn}
              {:error, _} -> {:halt, conn}
            end
          end)

        :chunked ->
          conn = conn |> put_resp_content_type("application/json") |> send_chunked(201)

          Enum.reduce_while(1..17, conn, fn _, conn ->
            case chunk(conn, String.duplicate("s", 65_536)) do
              {:ok, conn} -> {:cont, conn}
              {:error, _} -> {:halt, conn}
            end
          end)
      end
    end

    defp issue(conn) do
      conn
      |> put_resp_content_type("application/json")
      |> send_resp(
        201,
        JSON.encode!(%{
          operation_id: "issued-once",
          version: 12,
          token_id: "new-token",
          user_id: "alice",
          outcome: "applied",
          persisted: true,
          token: String.duplicate("n", 43)
        })
      )
    end
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:ssl)
    {:ok, _} = Application.ensure_all_started(:bandit)
    :ok
  end

  setup %{tmp_dir: directory} do
    root = :public_key.pkix_test_root_cert(~c"OpenDSC client test CA", key: @curve)
    today = Date.utc_today()
    files = certificate(directory, "server", root, Date.add(today, -1), Date.add(today, 30))
    ca = Path.join(directory, "ca.pem")
    File.write!(ca, :public_key.pem_encode([{:Certificate, root.cert, :not_encrypted}]))
    %{files: files, ca: ca}
  end

  test "verifies TLS and sends only the selected REST request with its bearer and precondition",
       context do
    config = server(context, :ok)
    {:ok, command} = CLICommands.resolve(~w(users set-role alice viewer))

    assert {:ok, %{status: 200, body: %{"items" => []}}} =
             Client.request(Map.put(config, :expected_version, 12), command,
               environment_token: @token
             )

    assert_receive {:https_request, "PUT", "/v1/users/alice", headers, body}
    assert List.keyfind(headers, "authorization", 0) == {"authorization", "Bearer " <> @token}
    assert List.keyfind(headers, "if-match", 0) == {"if-match", ~s("12")}
    assert JSON.decode!(body) == %{"role" => "viewer"}
  end

  test "CLI dispatch and bounded stdin use the same verified HTTPS path", context do
    config = server(context, :ok)
    {:ok, input} = StringIO.open(~s({"routes":[]}))
    argv = options(config) ++ ~w(--expected-version 12 routes replace)
    assert {0, output, ""} = CLI.run(argv, input: input, environment_token: @token)
    StringIO.close(input)
    assert JSON.decode!(IO.iodata_to_binary(output)) == %{"items" => []}
    assert_receive {:https_request, "PUT", "/v1/routes", _, ~s({"routes":[]})}
  end

  test "encoded identifiers remain a single unchanged segment on the actual HTTP wire", context do
    config = server(context, :ok)

    for {identifier, encoded} <- [{"..", "%2E%2E"}, {"../other?x#y", "%2E%2E%2Fother%3Fx%23y"}] do
      {:ok, command} = CLICommands.resolve(["users", "set-role", identifier, "viewer"])
      assert {:ok, _} = Client.request(config, command, environment_token: @token)
      assert_receive {:https_request, "PUT", path, _, _}
      assert path == "/v1/users/" <> encoded
    end
  end

  test "dot identifiers use their own route instead of a normalized parent route", context do
    config = server(context, :ok)

    for identifier <- [".", ".."] do
      {:ok, command} = CLICommands.resolve(["users", "set-role", identifier, "viewer"])

      assert {:ok, _} = Client.request(config, command, environment_token: @token)
      assert_receive {:https_request, "PUT", path, _, _}
      assert path == "/v1/users/" <> URI.encode(identifier, &(&1 != ?.))
    end
  end

  test "preserves encoded prefixes and queries without URI resolution", context do
    config = server(context, :ok)
    config = %{config | base_url: config.base_url <> "/gateway/%2E/"}
    {:ok, command} = CLICommands.resolve(~w(users list))
    command = %{command | path: command.path <> "?cursor=a%2Fb&limit=2"}
    assert {:ok, _} = Client.request(config, command, environment_token: @token)
    assert_receive {:https_request, "GET", "/gateway/%2E/v1/users", _, _}
    assert_receive {:https_query, "cursor=a%2Fb&limit=2"}
  end

  test "streaming response data does not reset the overall deadline", context do
    config = server(context, :dribble)
    {:ok, command} = CLICommands.resolve(~w(backup create))

    assert {:error, %{"code" => "operation_uncertain", "outcome" => "uncertain"}} =
             Client.request(%{config | timeout_ms: 100}, command, environment_token: @token)

    assert_receive {:https_request, "POST", "/v1/backups", _, _}
    refute_receive {:https_request, _, _, _, _}, 150
    refute_receive {:ssl, _, _}
  end

  test "oversized requests and conflicting credential sources never reach HTTPS", context do
    config = server(context, :ok)
    {:ok, command} = CLICommands.resolve(~w(routes replace))
    command = %{command | body: %{"routes" => String.duplicate("s", 1_048_577)}}

    assert {:error, %{"code" => "body_too_large", "outcome" => "not_applied"}} =
             Client.request(config, command, environment_token: @token)

    {:ok, command} = CLICommands.resolve(~w(health live))

    assert {:error, %{"code" => "invalid_input", "outcome" => "not_applied"}} =
             Client.request(Map.put(config, :token_file, "/not/read"), command,
               environment_token: @token
             )

    refute_receive {:https_request, _, _, _, _}
  end

  test "CLI reserves output before issuance and never prints the delivered secret", context do
    config = server(context, :issue)

    directory =
      Path.join(System.tmp_dir!(), "f15-cli-" <> Base.encode16(:crypto.strong_rand_bytes(16)))

    File.mkdir!(directory)
    File.chmod!(directory, 0o700)
    on_exit(fn -> File.rm_rf!(directory) end)
    path = Path.join(directory, "issued")
    argv = options(config) ++ ["--token-output", path] ++ ~w(tokens create alice viewer)
    File.write!(path, "original")
    assert {2, "", _} = CLI.run(argv, environment_token: @token)
    refute_receive {:https_request, _, _, _, _}
    assert File.read!(path) == "original"
    File.rm!(path)
    assert {0, output, ""} = CLI.run(argv, environment_token: @token)
    assert_receive {:https_request, "POST", "/v1/tokens", _, _}
    assert File.read!(path) == String.duplicate("n", 43) <> "\n"
    refute IO.iodata_to_binary(output) =~ String.duplicate("n", 43)
    refute JSON.decode!(IO.iodata_to_binary(output)) |> Map.has_key?("token")
  end

  test "CLI errors list options without reflecting arguments and cannot become success",
       context do
    assert {2, "", error} = CLI.run(["--unknown", @token])
    error = IO.iodata_to_binary(error)
    assert error =~ "--base-url"
    refute error =~ @token
    config = server(context, :problem)
    assert {1, "", error} = CLI.run(options(config) ++ ~w(health live), environment_token: @token)
    assert JSON.decode!(IO.iodata_to_binary(error))["code"] == "restart_required"
  end

  defp options(config),
    do: ["--base-url", config.base_url, "--ca-cert", config.ca_cert, "--format", "json"]

  test "failed post-issuance file delivery is uncertain, correlated and never replayed",
       context do
    directory =
      Path.join(
        System.tmp_dir!(),
        "f15-cli-failure-" <> Base.encode16(:crypto.strong_rand_bytes(16))
      )

    File.mkdir!(directory)
    File.chmod!(directory, 0o700)
    on_exit(fn -> File.rm_rf!(directory) end)
    path = Path.join(directory, "issued")
    config = server(context, {:failed_delivery, path})
    argv = options(config) ++ ["--token-output", path] ++ ~w(tokens create alice viewer)
    assert {3, "", error} = CLI.run(argv, environment_token: @token)

    assert %{
             "code" => "operation_uncertain",
             "outcome" => "uncertain",
             "operation_id" => "issued-once",
             "current_version" => 12
           } =
             JSON.decode!(IO.iodata_to_binary(error))

    refute IO.iodata_to_binary(error) =~ String.duplicate("n", 43)
    assert File.read!(path) == ""
    assert_receive {:https_request, "POST", "/v1/tokens", _, _}
    refute_receive {:https_request, _, _, _, _}
  end

  test "malformed and excessive stdin is rejected before HTTPS dispatch", context do
    config = server(context, :ok)

    for {bytes, code} <- [
          {~s({"routes":[],"routes":[]}), "invalid_input"},
          {<<255>>, "invalid_input"},
          {String.duplicate(" ", 1_048_577), "body_too_large"}
        ] do
      {:ok, input} = StringIO.open(bytes)

      assert {1, "", error} =
               CLI.run(options(config) ++ ~w(routes replace),
                 input: input,
                 environment_token: @token
               )

      StringIO.close(input)
      assert JSON.decode!(IO.iodata_to_binary(error))["code"] == code
      refute_receive {:https_request, _, _, _, _}
    end
  end

  test "plain HTTP permits tokenless reads but never sends bearer credentials" do
    pid =
      start_supervised!(
        Supervisor.child_spec(
          {Bandit,
           scheme: :http,
           plug: {Server, {self(), :ok}},
           ip: {127, 0, 0, 1},
           port: 0,
           startup_log: false},
          id: :plain_server
        )
      )

    {:ok, {_, port}} = ThousandIsland.listener_info(pid)
    config = %{base_url: "http://127.0.0.1:#{port}", ca_cert: nil, timeout_ms: 5000}
    {:ok, command} = CLICommands.resolve(~w(peers list))

    assert {:error, %{"code" => "invalid_input"}} =
             Client.request(config, command, environment_token: @token)

    refute_receive {:https_request, _, _, _, _}

    assert {1, "", cli_error} =
             CLI.run(
               ["--base-url", config.base_url, "--format", "json"] ++ ~w(peers list),
               environment_token: @token
             )

    assert JSON.decode!(IO.iodata_to_binary(cli_error))["code"] == "invalid_input"
    refute_receive {:https_request, _, _, _, _}

    assert {:ok, %{status: 200, body: %{"items" => []}}} =
             Client.request(config, command, environment_token: nil)

    assert_receive {:https_request, "GET", "/v1/peers/status", headers, _}
    refute List.keymember?(headers, "authorization", 0)

    assert {:error, %{"code" => "invalid_input"}} =
             Client.request(Map.put(config, :ca_cert, "/unused/ca.pem"), command,
               environment_token: nil
             )

    refute_receive {:https_request, _, _, _, _}
  end

  test "plaintext, untrusted CAs and hostname mismatch never reach the application", context do
    config = server(context, :ok)
    {:ok, command} = CLICommands.resolve(~w(health live))

    assert {:error, _} =
             Client.request(
               %{
                 config
                 | base_url: String.replace(config.base_url, "https:", "http:"),
                   ca_cert: nil
               },
               command,
               environment_token: @token
             )

    assert {:error, _} =
             Client.request(%{config | ca_cert: nil}, command, environment_token: @token)

    assert {:error, _} =
             Client.request(
               %{config | base_url: String.replace(config.base_url, "localhost", "127.0.0.1")},
               command,
               environment_token: @token
             )

    refute_receive {:https_request, _, _, _, _}
  end

  test "preserves problem code and cold outcome without reflecting arbitrary server diagnostics",
       context do
    config = server(context, :problem)
    {:ok, command} = CLICommands.resolve(~w(health live))

    assert {:error,
            %{
              "code" => "restart_required",
              "status" => 409,
              "restart_required" => true,
              "outcome" => "not_applied"
            } = problem} =
             Client.request(config, command, environment_token: @token)

    refute inspect(problem) =~ "private-server-payload"
    assert problem["reasons"] == [%{"field" => "routes", "reason" => "cold_change", "index" => 0}]
  end

  test "never follows redirects or automatically replays Retry-After responses", context do
    {:ok, command} = CLICommands.resolve(~w(backup create))

    for mode <- [:redirect, :retry] do
      config = server(context, mode, mode)
      assert {:error, _} = Client.request(config, command, environment_token: @token)
      assert_receive {:https_request, "POST", "/v1/backups", _, _}
      refute_receive {:https_request, _, _, _, _}
    end
  end

  test "timeouts are uncertain and oversized fixed/chunked/header responses cannot succeed",
       context do
    {:ok, command} = CLICommands.resolve(~w(backup create))
    config = server(context, :slow)

    assert {:error, %{"code" => "operation_uncertain", "outcome" => "uncertain"}} =
             Client.request(%{config | timeout_ms: 100}, command, environment_token: @token)

    assert_receive {:https_request, "POST", "/v1/backups", _, _}

    for mode <- [:large, :chunked, :headers] do
      config = server(context, mode, mode)

      assert {:error, %{"code" => "result_too_large"}} =
               Client.request(config, command, environment_token: @token)
    end
  end

  defp server(%{files: files, ca: ca}, mode, id \\ :server) do
    options =
      Keyword.merge(files,
        scheme: :https,
        plug: {Server, {self(), mode}},
        ip: {127, 0, 0, 1},
        port: 0,
        startup_log: false
      )

    pid = start_supervised!(Supervisor.child_spec({Bandit, options}, id: id))
    {:ok, {_, port}} = ThousandIsland.listener_info(pid)
    %{base_url: "https://localhost:#{port}", ca_cert: ca, timeout_ms: 5000}
  end
end
