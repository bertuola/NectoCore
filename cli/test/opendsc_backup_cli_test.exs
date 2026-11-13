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
    assert {:error, "Expected `create`, `restore`, or `verify`."} =
             OpenDSCBackupCLI.parse(["unsupported"])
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
               "--peers-file",
               "/etc/opendsc/peers.json",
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
