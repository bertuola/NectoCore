defmodule OpenDSC.Management.CLIReleaseTest do
  use ExUnit.Case, async: false
  import OpenDSC.Management.TestCertificates
  @moduletag :tmp_dir
  @moduletag timeout: 180_000
  @token String.duplicate("t", 43)
  @root Path.expand("../../../..", __DIR__)
  @curve {:namedCurve, {1, 2, 840, 10_045, 3, 1, 7}}

  defp release_build_root do
    case System.get_env("REBAR_BASE_DIR") do
      nil -> Path.join(@root, "_build")
      path -> Path.expand(path, @root)
    end
  end

  defmodule Server do
    import Plug.Conn
    def init(observer), do: observer

    def call(conn, observer) do
      send(observer, {:cli_request, conn.request_path, get_req_header(conn, "authorization")})

      conn
      |> put_resp_content_type("application/json")
      |> send_resp(200, ~s({"items":[],"version":12}))
    end
  end

  setup_all do
    {output, code} =
      System.cmd("bash", [Path.join(@root, "scripts/build_management.sh"), @root],
        stderr_to_stdout: true
      )

    assert code == 0, output
    {:ok, _} = Application.ensure_all_started(:ssl)
    {:ok, _} = Application.ensure_all_started(:bandit)
    :ok
  end

  test "production escript is a verified REST client without local core configuration", %{
    tmp_dir: directory
  } do
    root = :public_key.pkix_test_root_cert(~c"OpenDSC escript test CA", key: @curve)
    today = Date.utc_today()
    files = certificate(directory, "server", root, Date.add(today, -1), Date.add(today, 30))
    ca = Path.join(directory, "ca.pem")
    File.write!(ca, :public_key.pem_encode([{:Certificate, root.cert, :not_encrypted}]))

    options =
      Keyword.merge(files,
        scheme: :https,
        plug: {Server, self()},
        ip: {127, 0, 0, 1},
        port: 0,
        startup_log: false
      )

    pid = start_supervised!({Bandit, options})
    {:ok, {_, port}} = ThousandIsland.listener_info(pid)
    executable = Path.join([release_build_root(), "management", "opendsc-management"])

    argv = [
      "--base-url",
      "https://localhost:#{port}",
      "--ca-cert",
      ca,
      "--format",
      "json",
      "peers",
      "list"
    ]

    {output, code} =
      System.cmd(executable, argv,
        cd: directory,
        env: [{"OPENDSC_TOKEN", @token}],
        stderr_to_stdout: true
      )

    assert code == 0, output
    assert JSON.decode!(output) == %{"items" => [], "version" => 12}
    assert_receive {:cli_request, "/v1/peers", ["Bearer " <> @token]}
    refute output =~ @token

    {output, 0} =
      System.cmd(executable, Enum.take(argv, 6) ++ ["users", "set-role", "..", "viewer"],
        cd: directory,
        env: [{"OPENDSC_TOKEN", @token}],
        stderr_to_stdout: true
      )

    assert JSON.decode!(output) == %{"items" => [], "version" => 12}
    assert_receive {:cli_request, "/v1/users/%2E%2E", ["Bearer " <> @token]}
    refute output =~ @token
    {help, 0} = System.cmd(executable, ["--help"], cd: directory, env: [{"OPENDSC_TOKEN", nil}])
    assert help =~ "backup view"

    {error, 2} =
      System.cmd(executable, ["--unknown", @token], cd: directory, stderr_to_stdout: true)

    assert error =~ "--base-url"
    refute error =~ @token
    refute File.exists?(Path.join(directory, "config"))
  end

  test "F11 backup escript still builds and offers its independent command interface", %{
    tmp_dir: directory
  } do
    {output, code} =
      System.cmd("bash", [Path.join(@root, "scripts/build_backup_cli.sh"), @root],
        stderr_to_stdout: true
      )

    assert code == 0, output

    {help, 0} =
      System.cmd(Path.join([release_build_root(), "cli", "opendsc-backup"]), ["--help"],
        cd: directory,
        stderr_to_stdout: true
      )

    assert help =~ "opendsc-backup restore"
    refute help =~ "tokens create"
  end

  test "management and backup escripts honor a nondefault release build directory", %{
    tmp_dir: directory
  } do
    build_root = Path.join(directory, "release-build")
    env = [{"REBAR_BASE_DIR", build_root}]

    {management_output, 0} =
      System.cmd("bash", [Path.join(@root, "scripts/build_management.sh"), @root],
        env: env,
        stderr_to_stdout: true
      )

    management_escript = Path.join([build_root, "management", "opendsc-management"])
    runtime_apps = Path.join(build_root, "management-runtime")

    assert File.regular?(management_escript), management_output
    assert {:ok, %{mode: management_mode}} = File.stat(management_escript)
    assert Bitwise.band(management_mode, 0o777) == 0o755

    assert Enum.sort(Path.wildcard(Path.join(runtime_apps, "*"))) ==
             Enum.sort(
               Enum.map(
                 [
                   "bandit-1.15.0",
                   "eex-1.20.5",
                   "elixir-1.20.5",
                   "hpax-1.1.1",
                   "logger-1.20.5",
                   "mime-2.0.7",
                   "mint-1.12.1",
                   "opendsc_management-0.1.0",
                   "plug-1.21.0",
                   "plug_crypto-2.2.1",
                   "telemetry_metrics-1.2.0",
                   "telemetry_metrics_prometheus_core-1.2.1",
                   "thousand_island-1.6.0",
                   "websock-0.5.3"
                 ],
                 &Path.join(runtime_apps, &1)
               )
             )

    assert Path.wildcard(Path.join(runtime_apps, "opendsc-*")) == []

    {backup_output, 0} =
      System.cmd("bash", [Path.join(@root, "scripts/build_backup_cli.sh"), @root],
        env: env,
        stderr_to_stdout: true
      )

    backup_escript = Path.join([build_root, "cli", "opendsc-backup"])
    assert File.regular?(backup_escript), backup_output
    assert {:ok, %{mode: backup_mode}} = File.stat(backup_escript)
    assert Bitwise.band(backup_mode, 0o777) == 0o755

    {help, 0} =
      System.cmd(backup_escript, ["--help"], cd: directory, stderr_to_stdout: true)

    assert help =~ "opendsc-backup restore"
  end
end
