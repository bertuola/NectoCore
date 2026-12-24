defmodule OpenDSC.Management.CLIArgumentsTest do
  use ExUnit.Case, async: true
  use ExUnitProperties
  alias OpenDSC.Management.{CLIArguments, CLICommands, CLI}

  test "every inventoried command parses its positional arguments and delivery requirements" do
    for entry <- CLICommands.inventory() do
      arguments =
        Enum.map(entry.arguments, fn
          :version -> "12"
          :role -> "viewer"
          _ -> "example"
        end)

      delivery = if entry.token_delivery, do: ["--token-output", "/private/new"], else: []
      interval = if entry.history_bounded, do: ~w(--from 0 --until 1), else: []

      argv =
        ["--base-url", "https://localhost"] ++ delivery ++ interval ++ entry.command ++ arguments

      assert {:ok, _, command} = CLIArguments.parse(argv)
      assert command.operation == entry.operation
      assert command.method == entry.method
      assert command.versioned == entry.versioned
      assert command.audited == entry.audited
    end
  end

  test "stdin deadlines are explicit and cannot be mistaken for submitted mutation uncertainty" do
    input =
      spawn(fn ->
        receive do
          {:io_request, reader, reference, _} ->
            Process.sleep(1000)
            send(reader, {:io_reply, reference, :eof})
        after
          2000 -> :ok
        end
      end)

    on_exit(fn -> Process.exit(input, :kill) end)
    argv = ~w(--base-url https://localhost --timeout-ms 100 --format json config patch)
    assert {1, "", output} = CLI.run(argv, input: input, environment_token: nil)

    assert JSON.decode!(IO.iodata_to_binary(output)) ==
             %{"code" => "invalid_input", "status" => 408, "outcome" => "not_applied"}
  end

  test "help lists every command and available option without loading credentials" do
    assert CLIArguments.parse(["--help"]) == :help
    help = CLIArguments.help()

    for option <-
          ~w(base-url token-file ca-cert expected-version format timeout-ms token-output help limit cursor from until) do
      assert help =~ "--" <> option
    end

    for command <- ["backup view", "tokens rotate", "peers disable", "audit history"] do
      assert help =~ command
    end

    assert help =~ "alarms history [--from <FROM> [--until <UNTIL>]]"
  end

  test "global options and command pagination preserve request semantics" do
    assert {:ok, config, command} = CLIArguments.parse(~w(
      --base-url https://localhost:8443 --expected-version 12 --format json
      --timeout-ms 1000 --token-file /private/token peers list --limit 2 --cursor opaque))
    assert config.expected_version == 12
    assert config.format == :json
    assert config.timeout_ms == 1000
    assert command.path == "/v1/peers?limit=2&cursor=opaque"
    assert command.operation == "getPeerConfigurations"
  end

  test "capture start reads its bounded request from stdin" do
    assert {:ok, _, command} =
             CLIArguments.parse(~w(--base-url https://localhost capture start))

    assert command.operation == "startCapture"
    assert command.body == :stdin
    assert command.path == "/v1/captures"
  end

  test "backend listing and runtime patch map to their paginated and merge-patch operations" do
    assert {:ok, _, command} =
             CLIArguments.parse(
               ~w(--base-url https://localhost backends show --limit 2 --cursor opaque)
             )

    assert command.path == "/v1/backend-bindings?limit=2&cursor=opaque"
    assert command.paginated

    assert {:ok, _, patch} =
             CLIArguments.parse(
               ~w(--base-url https://localhost --expected-version 5 backends patch hss)
             )

    assert patch.operation == "patchBackendBinding"
    assert patch.method == :patch
    assert patch.body == :stdin
    assert patch.versioned and patch.audited
  end

  test "alarm history accepts latest, from-only and human-readable interval queries" do
    assert {:ok, _, %{path: "/v1/alarms/history"}} =
             CLIArguments.parse(~w(--base-url https://localhost alarms history))

    assert {:ok, _, %{path: "/v1/alarms/history?limit=7"}} =
             CLIArguments.parse(~w(--base-url https://localhost alarms history --limit 7))

    assert {:ok, _, command} =
             CLIArguments.parse(
               ~w(--base-url https://localhost alarms history --from 2026-11-27T09:00:00Z)
             )

    assert URI.decode_query(URI.parse(command.path).query) == %{
             "from" => "2026-11-27T09:00:00Z"
           }

    assert {:ok, _, command} =
             CLIArguments.parse(~w(
               --base-url https://localhost --from 100 --until 200 --limit 10
               alarms history --cursor opaque))

    assert command.path == "/v1/alarms/history?from=100&until=200&limit=10&cursor=opaque"

    for argv <- [
          ~w(--base-url https://localhost --until 200 alarms history),
          ~w(--base-url https://localhost --from 200 --until 100 alarms history),
          ~w(--base-url https://localhost --from -1 --until 100 alarms history),
          ~w(--base-url https://localhost --from 0 --until 1 peers list)
        ] do
      assert CLIArguments.parse(argv) == {:error, :invalid_arguments}
    end
  end

  test "an alarm identifier beginning with a hyphen is positional after the option separator" do
    id = "-" <> String.duplicate("a", 42)

    assert {:ok, _, %{operation: "acknowledgeAlarm", path: path}} =
             CLIArguments.parse(~w(--base-url https://localhost alarms acknowledge -- #{id}))

    assert path == "/v1/alarms/#{id}/acknowledge"
  end

  test "token issuance requires a dedicated output and accepts no raw token switch" do
    assert {:error, :token_output_required} =
             CLIArguments.parse(~w(--base-url https://localhost tokens create alice viewer))

    assert {:ok, %{token_output: "/private/new"}, %{token_delivery: true}} =
             CLIArguments.parse(
               ~w(--base-url https://localhost --token-output /private/new tokens create alice viewer)
             )

    assert {:error, :invalid_arguments} =
             CLIArguments.parse(~w(--base-url https://localhost --token secret health live))
  end

  test "invalid transport, ranges, conflicting switches and unsupported flags fail explicitly" do
    for argv <- [
          ~w(--base-url ftp://localhost health live),
          ~w(--base-url https://user:pass@localhost health live),
          ~w(--base-url https://localhost?x=1 health live),
          ~w(--base-url https://localhost --format yaml health live),
          ~w(--base-url https://localhost --timeout-ms 99 health live),
          ~w(--base-url https://localhost --expected-version 0 config patch),
          ~w(--base-url https://localhost --base-url https://elsewhere health live),
          ~w(--base-url https://localhost health live --limit 2),
          ~w(--base-url https://localhost peers list --limit 101),
          ~w(--base-url https://localhost --token-output /private/new health live)
        ] do
      assert CLIArguments.parse(argv) == {:error, :invalid_arguments}
    end
  end

  property "arbitrary malformed arguments produce only fixed nonsecret errors" do
    check all(bytes <- binary(max_length: 128), max_runs: 200) do
      assert CLIArguments.parse([<<0>> <> bytes]) == {:error, :invalid_arguments}
      assert CLIArguments.parse(["--unknown-option", bytes]) == {:error, :invalid_arguments}
    end
  end
end
