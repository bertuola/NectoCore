defmodule OpenDSC.Management.CoreBoundaryTest do
  use ExUnit.Case, async: true

  @source_root Path.expand("../lib/opendsc_management", __DIR__)
  @cli_sources ~w(cli.ex cli_arguments.ex cli_commands.ex cli_output.ex client.ex)
  @core_adapter Path.join(@source_root, "core.ex")
  @direct_core_calls MapSet.new([
                       {"opendsc", "status"},
                       {"opendsc", "peers"},
                       {"opendsc", "audit_history"},
                       {"opendsc", "metrics_snapshot"},
                       {"opendsc", "capture_info"},
                       {"opendsc", "start_capture"},
                       {"opendsc", "stop_capture"},
                       {"opendsc_alarm", "active"},
                       {"opendsc_alarm", "history_query"},
                       {"opendsc_alarm", "ack"},
                       {"opendsc_backup", "list"},
                       {"opendsc_backup", "metadata"},
                       {"opendsc_backup", "create_managed"},
                       {"opendsc_backup", "restore_managed"},
                       {"opendsc_config", "management_users"},
                       {"opendsc_config", "management_role"},
                       {"opendsc_config", "management_route"},
                       {"opendsc_config", "management_routes"},
                       {"opendsc_config", "management_screening_items"},
                       {"opendsc_config", "management_partner"},
                       {"opendsc_config", "management_backends"},
                       {"opendsc_config", "management_backend"},
                       {"opendsc_config", "management_topology"},
                       {"opendsc_config", "authenticate"},
                       {"opendsc_config", "history"},
                       {"opendsc_config", "export"},
                       {"opendsc_config", "rollback"},
                       {"opendsc_config", "update"},
                       {"opendsc_config", "command"},
                       {"opendsc_config", "management_status"},
                       {"opendsc_audit_sup", "activate"},
                       {"opendsc_log", "emit"},
                       {"opendsc_audit", "execute"},
                       {"opendsc_audit", "timeout"},
                       {"opendsc_audit", "history"}
                     ])

  test "management resources do not reach private core owners or duplicate protocol engines" do
    sources = source_files()
    assert sources != []

    for path <- sources do
      source = File.read!(path)

      refute source =~
               ~r/\b(?:opendsc_registry|opendsc_config_store|opendsc_diameter|opendsc_socket|pcap|capture_engine|capture_writer|capture_decoder)\b/i

      refute source =~ ~r/:(?:ets)\.(?:lookup|insert|delete|tab2list)\s*\(/
      refute source =~ ~r/:(?:diameter)\.\w+\s*\(/
      refute source =~ ~r/\b(?:opendsc_config_schema|opendsc_config_store)\b/
    end
  end

  test "only the documented Erlang adapter dispatches the reviewed public core APIs" do
    dispatches =
      for path <- source_files(),
          [_, module, function] <-
            Regex.scan(
              ~r/:(opendsc(?:_[a-z0-9_]+)?)\.([a-z][a-z0-9_]*)\s*\(/,
              File.read!(path)
            ),
          do: {path, {module, function}}

    assert Enum.all?(dispatches, fn {path, _call} -> path == @core_adapter end)
    assert MapSet.new(Enum.map(dispatches, &elem(&1, 1))) == @direct_core_calls
  end

  test "management does not install Logger backends or handlers" do
    for path <- source_files() do
      source = File.read!(path)
      refute source =~ ~r/Logger\.(?:add_backend|configure_backend)\s*\(/
      refute source =~ ~r/:logger\.(?:add_handler|set_handler_config)\s*\(/
    end
  end

  test "the CLI remains an HTTPS adapter and never calls the core directly" do
    for filename <- @cli_sources do
      source = File.read!(Path.join(@source_root, filename))
      refute source =~ ~r/\b(?:OpenDSC\.Management\.Core|Core)\./
      refute source =~ ~r/:(?:opendsc|opendsc_config|opendsc_alarm|opendsc_backup)\.\w+\s*\(/
    end
  end

  defp source_files, do: Path.wildcard(Path.join(@source_root, "**/*.ex"))
end
