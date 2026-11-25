defmodule OpenDSC.Management.CLICommandsTest do
  use ExUnit.Case, async: true
  use ExUnitProperties
  alias OpenDSC.Management.CLICommands
  @document Path.expand("../openapi.json", __DIR__) |> File.read!() |> JSON.decode!()

  test "every REST operation has exactly one CLI mapping except the two explicit peer-state commands" do
    expected =
      for {_, item} <- @document["paths"],
          {method, operation} <- item,
          method in ~w(get post put delete),
          operation["x-cli-available"] != false,
          do: operation["operationId"]

    actual = Enum.map(CLICommands.inventory(), & &1.operation)
    assert Enum.sort(Enum.uniq(actual)) == Enum.sort(expected)
    assert length(actual) == length(expected) + 1

    for entry <- CLICommands.inventory() do
      assert entry.minimum_role in ["viewer", "operator", "administrator"]
      assert is_boolean(entry.audited)
      assert is_boolean(entry.versioned)
    end
  end

  test "commands preserve fixed methods, paths, body policies and version semantics" do
    assert {:ok, %{method: :get, path: "/v1/backups/id", body: nil}} =
             CLICommands.resolve(~w(backup view id))

    assert {:ok,
            %{
              method: :put,
              path: "/v1/peers/out/administrative-state",
              body: %{"enabled" => false},
              versioned: true
            }} = CLICommands.resolve(~w(peers disable out))

    assert {:ok, %{method: :put, path: "/v1/routes", body: :stdin, versioned: true}} =
             CLICommands.resolve(~w(routes replace))

    assert {:ok, %{method: :put, path: "/v1/peers/out", body: :stdin, versioned: true}} =
             CLICommands.resolve(~w(peers update out))

    assert {:ok, %{method: :post, path: "/v1/configuration/rollback", body: %{"version" => 12}}} =
             CLICommands.resolve(~w(config rollback 12))

    assert {:ok, %{body: %{"user_id" => "alice", "role" => "viewer"}, token_delivery: true}} =
             CLICommands.resolve(~w(tokens create alice viewer))

    assert {:ok, %{body: %{"role" => "operator"}, token_delivery: false}} =
             CLICommands.resolve(~w(users set-role alice operator))

    assert {:ok, %{method: :post, path: "/v1/captures", body: :stdin}} =
             CLICommands.resolve(~w(capture start))
  end

  test "dynamic path identifiers cannot inject another route, query or fragment" do
    assert {:ok, %{path: "/v1/peers/%2E%2E%2Fother%3Fx%23y"}} =
             CLICommands.resolve(["peers", "remove", "../other?x#y"])

    long_peer_id = String.duplicate("p", 129)

    for command <- ["remove", "enable", "disable"] do
      assert {:ok, %{path: path}} = CLICommands.resolve(["peers", command, long_peer_id])

      suffix = if command == "remove", do: "", else: "/administrative-state"

      segment =
        path |> String.replace_prefix("/v1/peers/", "") |> String.replace_suffix(suffix, "")

      assert URI.decode(segment) == long_peer_id
    end

    assert {:ok, %{path: "/v1/peers/" <> _}} =
             CLICommands.resolve(["peers", "update", long_peer_id])

    assert {:ok, %{path: "/v1/users/%C3%BC", body: %{"role" => "viewer"}}} =
             CLICommands.resolve(["users", "set-role", <<0xC3, 0xBC>>, "viewer"])
  end

  property "malformed arguments never become an operation, authority or raw diagnostic" do
    check all(bytes <- binary(max_length: 128), max_runs: 200) do
      assert CLICommands.resolve(["peers", "remove", <<0>> <> bytes]) ==
               {:error, :invalid_arguments}

      assert CLICommands.resolve(["tokens", "create", "user", "unsupported-" <> bytes]) ==
               {:error, :invalid_arguments}

      assert CLICommands.resolve(["config", "view", "invalid-" <> bytes]) ==
               {:error, :invalid_arguments}
    end

    for argv <- [
          [],
          ~w(peers),
          ~w(peers list extra),
          ~w(tokens create user),
          ~w(config rollback 0)
        ] do
      assert CLICommands.resolve(argv) == {:error, :invalid_arguments}
    end
  end
end
