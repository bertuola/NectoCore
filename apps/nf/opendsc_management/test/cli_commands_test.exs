defmodule OpenDSC.Management.CLICommandsTest do
  use ExUnit.Case, async: true
  use ExUnitProperties
  alias OpenDSC.Management.CLICommands
  @document Path.expand("../openapi.json", __DIR__) |> File.read!() |> JSON.decode!()

  test "every REST operation has a CLI mapping with explicit peer read and state aliases" do
    expected =
      for {_, item} <- @document["paths"],
          {method, operation} <- item,
          method in ~w(get post put patch delete),
          operation["x-cli-available"] != false,
          do: operation["operationId"]

    actual = Enum.map(CLICommands.inventory(), & &1.operation)
    assert Enum.sort(Enum.uniq(actual)) == Enum.sort(expected)

    assert Enum.filter(Enum.frequencies(actual), fn {_, count} -> count > 1 end) |> Map.new() ==
             %{
               "getPeerConfigurations" => 2,
               "getPeerConfiguration" => 2,
               "getPeerStatus" => 2,
               "patchPeerConfiguration" => 2,
               "setPeerAdministrativeState" => 2
             }

    for entry <- CLICommands.inventory() do
      assert entry.minimum_role in ["viewer", "operator", "administrator"]
      assert is_boolean(entry.audited)
      assert is_boolean(entry.versioned)
    end
  end

  test "commands preserve fixed methods, paths, body policies and version semantics" do
    assert CLICommands.resolve(~w(routes migrate-ids)) == {:error, :invalid_arguments}
    assert CLICommands.resolve(~w(routes replace)) == {:error, :invalid_arguments}
    assert CLICommands.resolve(~w(routes clear)) == {:error, :invalid_arguments}

    for command <- [
          ~w(screening show),
          ~w(screening replace),
          ~w(screening clear),
          ~w(partners replace),
          ~w(partners clear),
          ~w(roles replace),
          ~w(roles clear)
        ] do
      assert CLICommands.resolve(command) == {:error, :invalid_arguments}
    end

    assert {:ok, %{method: :patch, body: :stdin, versioned: true}} =
             CLICommands.resolve(~w(partners update p1))

    assert {:ok, %{method: :patch, body: :stdin, versioned: true}} =
             CLICommands.resolve(~w(roles update example.net s6a))

    for command <- [~w(peers list), ~w(peers configuration)] do
      assert {:ok, %{method: :get, path: "/v1/peers", operation: "getPeerConfigurations"}} =
               CLICommands.resolve(command)
    end

    for command <- [~w(peers status out), ~w(peers status-one out)] do
      assert {:ok, %{method: :get, path: "/v1/peers/out/status", operation: "getPeerStatus"}} =
               CLICommands.resolve(command)
    end

    assert {:ok, %{method: :get, path: "/v1/backups/id", body: nil}} =
             CLICommands.resolve(~w(backup view id))

    assert {:ok,
            %{
              method: :patch,
              path: "/v1/peers/out/status",
              body: %{"administrative_state" => "disabled"},
              versioned: true
            }} = CLICommands.resolve(~w(peers disable out))

    assert {:ok, %{method: :patch, path: "/v1/configuration", body: :stdin, versioned: true}} =
             CLICommands.resolve(~w(config patch))

    assert {:ok,
            %{
              method: :patch,
              path: "/v1/policies/topology-hiding",
              body: :stdin,
              versioned: true,
              audited: true
            }} = CLICommands.resolve(~w(topology patch))

    assert CLICommands.resolve(~w(topology replace)) == {:error, :invalid_arguments}

    assert {:ok, %{method: :get, path: "/v1/policies/topology-hiding/peers"}} =
             CLICommands.resolve(~w(topology list))

    assert {:ok, %{method: :post, path: "/v1/policies/topology-hiding/peers", body: :stdin}} =
             CLICommands.resolve(~w(topology add))

    assert {:ok, %{method: :patch, path: "/v1/policies/topology-hiding/peers/p%2E1"}} =
             CLICommands.resolve(~w(topology update p.1))

    assert {:ok,
            %{method: :get, path: "/v1/policies/topology-hiding", body: nil, versioned: false}} =
             CLICommands.resolve(~w(topology show))

    assert {:ok, %{method: :patch, path: "/v1/peers/out", body: :stdin, versioned: true}} =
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

      segment =
        path |> String.replace_prefix("/v1/peers/", "") |> String.replace_suffix("/status", "")

      assert URI.decode(segment) == long_peer_id
    end

    assert {:ok, %{path: "/v1/peers/" <> _}} =
             CLICommands.resolve(["peers", "update", long_peer_id])

    assert {:ok, %{path: "/v1/users/%C3%BC", body: %{"role" => "viewer"}}} =
             CLICommands.resolve(["users", "set-role", <<0xC3, 0xBC>>, "viewer"])
  end

  test "removed peer collection mutations are not CLI commands" do
    for command <- ~w(add replace patch clear) do
      assert CLICommands.resolve(["peers", command]) == {:error, :invalid_arguments}
    end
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
