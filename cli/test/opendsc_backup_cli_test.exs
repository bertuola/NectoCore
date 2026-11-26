defmodule OpenDSCBackupCLITest do
  use ExUnit.Case, async: true

  test "offline create arguments require a key and output" do
    assert {:error, "Missing required option: --output."} =
             OpenDSCBackupCLI.parse(["create", "--mode", "offline", "--key-file", "/tmp/key"])
  end

  test "online create requires a loopback node" do
    assert {:error, "Online create requires --node NAME@LOOPBACK_HOST."} =
             OpenDSCBackupCLI.parse([
               "create",
               "--mode",
               "online",
               "--output",
               "/tmp/backup",
               "--key-file",
               "/tmp/key",
               "--release-root",
               "/tmp"
             ])

    assert {:error, "Online node must resolve to a loopback address."} =
             OpenDSCBackupCLI.parse([
               "create",
               "--mode",
               "online",
               "--node",
               "opendsc@example.com",
               "--output",
               "/tmp/backup",
               "--key-file",
               "/tmp/key",
               "--release-root",
               "/tmp",
               "--bootstrap-file",
               "/tmp/missing"
             ])
  end

  test "loopback node validation accepts only loopback literal addresses" do
    assert OpenDSCBackupCLI.loopback_node?("opendsc@127.0.0.1")
    refute OpenDSCBackupCLI.loopback_node?("opendsc@localhost")
    refute OpenDSCBackupCLI.loopback_node?("opendsc@::1")
    refute OpenDSCBackupCLI.loopback_node?("opendsc@example.com")
    refute OpenDSCBackupCLI.loopback_node?("opendsc@127.0.0.1@attacker")
  end

  test "verify accepts only backup and credential paths" do
    assert {:ok, :verify, %{options: options}} =
             OpenDSCBackupCLI.parse([
               "verify",
               "--input",
               "/tmp/backup",
               "--key-file",
               "/tmp/key",
               "--release-root",
               "/tmp"
             ])

    assert options[:release_root] == "/tmp"
  end

  test "invalid command diagnostic lists all supported actions" do
    assert {:error,
            "Expected `create`, `restore`, `verify`, `migrate-globals`, `repair-listener-globals`, or `fresh-reset`."} =
             OpenDSCBackupCLI.parse(["unsupported"])
  end

  test "listener global repair requires a token and rejects unrelated options" do
    assert {:error, "Missing required option: --token-file."} =
             OpenDSCBackupCLI.parse(["repair-listener-globals", "--output", "/tmp/new"])

    assert {:error, "Option is not valid for this command."} =
             OpenDSCBackupCLI.parse([
               "repair-listener-globals",
               "--output",
               "/tmp/new",
               "--token-file",
               "/protected/token",
               "--global-file",
               "/tmp/global.json"
             ])
  end

  test "listener global repair accepts explicit source paths" do
    directory =
      Path.join(System.tmp_dir!(), "opendsc-repair-#{System.unique_integer([:positive])}")

    File.mkdir!(directory)
    on_exit(fn -> File.rm_rf!(directory) end)
    bootstrap = Path.join(directory, "sys.config")
    File.write!(bootstrap, "not read when store paths are supplied")

    assert {:ok, :repair_listener_globals, %{options: options}} =
             OpenDSCBackupCLI.parse([
               "repair-listener-globals",
               "--output",
               "/protected/new",
               "--token-file",
               "/protected/token",
               "--bootstrap-file",
               bootstrap,
               "--diameter-file",
               "/protected/diameter.json",
               "--config-state-dir",
               "/protected/state",
               "--release-root",
               directory
             ])

    assert options[:output] == "/protected/new"
  end

  test "migration requires explicit globals and rejects online options" do
    assert {:error, "Missing required option: --global-file."} =
             OpenDSCBackupCLI.parse(["migrate-globals", "--output", "/tmp/new"])

    assert {:error, "Option is not valid for this command."} =
             OpenDSCBackupCLI.parse([
               "migrate-globals",
               "--global-file",
               "/tmp/global.json",
               "--output",
               "/tmp/new",
               "--token-file",
               "/protected/token",
               "--node",
               "opendsc@127.0.0.1"
             ])
  end

  test "migration accepts explicit source paths without reading global contents" do
    directory =
      Path.join(System.tmp_dir!(), "opendsc-migrate-#{System.unique_integer([:positive])}")

    File.mkdir!(directory)
    on_exit(fn -> File.rm_rf!(directory) end)
    bootstrap = Path.join(directory, "sys.config")
    File.write!(bootstrap, "not read when store paths are supplied")

    assert {:ok, :migrate_globals, %{options: options}} =
             OpenDSCBackupCLI.parse([
               "migrate-globals",
               "--global-file",
               "/protected/global.json",
               "--output",
               "/protected/new",
               "--token-file",
               "/protected/token",
               "--bootstrap-file",
               bootstrap,
               "--diameter-file",
               "/protected/diameter.json",
               "--config-state-dir",
               "/protected/state",
               "--release-root",
               directory
             ])

    assert options[:global_file] == "/protected/global.json"
    assert options[:output] == "/protected/new"
    assert options[:token_file] == "/protected/token"
  end

  test "migration requires a protected credential path, never a raw-token argument" do
    assert {:error, "Missing required option: --token-file."} =
             OpenDSCBackupCLI.parse([
               "migrate-globals",
               "--global-file",
               "/protected/global.json",
               "--output",
               "/protected/new"
             ])

    assert {:error, _} =
             OpenDSCBackupCLI.parse([
               "migrate-globals",
               "--global-file",
               "/protected/global.json",
               "--output",
               "/protected/new",
               "--token",
               "not-an-argument"
             ])
  end

  test "fresh reset requires a credential file and rejects migration options" do
    directory =
      Path.join(System.tmp_dir!(), "opendsc-reset-#{System.unique_integer([:positive])}")

    File.mkdir!(directory)
    on_exit(fn -> File.rm_rf!(directory) end)
    bootstrap = Path.join(directory, "sys.config")
    File.write!(bootstrap, "not read when store paths are supplied")

    options = [
      "--output",
      "/protected/new",
      "--token-file",
      "/protected/token",
      "--bootstrap-file",
      bootstrap,
      "--diameter-file",
      "/protected/diameter.json",
      "--config-state-dir",
      "/protected/state",
      "--release-root",
      directory
    ]

    assert {:ok, :fresh_reset, _} = OpenDSCBackupCLI.parse(["fresh-reset" | options])
    assert {:error, _} = OpenDSCBackupCLI.parse(["fresh-reset", "--output", "/protected/new"])

    assert {:error, _} =
             OpenDSCBackupCLI.parse([
               "fresh-reset" | options ++ ["--global-file", "/tmp/globals"]
             ])
  end

  test "external mappings are parsed without touching file contents" do
    directory = Path.join(System.tmp_dir!(), "opendsc-cli-#{System.unique_integer([:positive])}")
    File.mkdir!(directory)
    bootstrap = Path.join(directory, "sys.config")
    File.write!(bootstrap, "not read when store paths are supplied")

    assert {:ok, :restore, %{external_files: [external]}} =
             OpenDSCBackupCLI.parse([
               "restore",
               "--input",
               "/tmp/backup",
               "--key-file",
               "/tmp/key",
               "--release-root",
               directory,
               "--bootstrap-file",
               bootstrap,
               "--diameter-file",
               "/etc/opendsc/diameter.json",
               "--config-state-dir",
               "/var/lib/opendsc/config",
               "--external",
               "external/server.pem=/etc/opendsc/server.pem"
             ])

    assert external == %{
             relative_path: "external/server.pem",
             path: ~c"/etc/opendsc/server.pem"
           }

    File.rm_rf!(directory)
  end
end
