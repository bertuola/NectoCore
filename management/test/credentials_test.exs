defmodule OpenDSC.Management.CredentialsTest do
  use ExUnit.Case, async: true
  use ExUnitProperties
  alias OpenDSC.Management.Credentials

  defmodule Forbidden do
    def update_configuration(_, _, _), do: raise("unexpected credential effect")
  end

  defmodule Recorder do
    def update_configuration(version, operation, actor) do
      send(Process.get(:credential_test_observer), {:update, version, operation, actor})
      {:ok, :applied}
    end
  end

  property "malformed credential identifiers and roles never reach F10" do
    check all(bytes <- binary(max_length: 128), max_runs: 200) do
      assert Credentials.create(1, %{"user_id" => <<0>> <> bytes, "role" => "viewer"}, %{},
               provider: Forbidden
             ) == {:error, :invalid_request}

      assert Credentials.create(
               1,
               %{"user_id" => "viewer", "role" => "unsupported-" <> bytes},
               %{},
               provider: Forbidden
             ) == {:error, :invalid_request}

      assert Credentials.token(:revoke_token, 1, <<0>> <> bytes, %{}, provider: Forbidden) ==
               {:error, :invalid_request}

      assert Credentials.set_role(1, <<0>> <> bytes, %{"role" => "viewer"}, %{},
               provider: Forbidden
             ) ==
               {:error, :invalid_request}

      assert Credentials.set_role(1, "user", %{"role" => "unsupported-" <> bytes}, %{},
               provider: Forbidden
             ) == {:error, :invalid_request}
    end
  end

  test "credential envelopes and server-owned identifier limits are enforced before native calls" do
    for fields <- [%{}, %{"user_id" => "viewer", "role" => "viewer", "actor" => "admin"}] do
      assert Credentials.create(1, fields, %{}, provider: Forbidden) == {:error, :invalid_request}
    end

    assert Credentials.create(1, %{"user_id" => "viewer", "role" => "viewer"}, %{},
             provider: Forbidden,
             identifier_max_bytes: 3
           ) == {:error, :invalid_request}

    assert_raise ArgumentError, fn ->
      Credentials.token(:rotate_token, 1, "id", %{}, identifier_max_bytes: 0)
    end
  end

  test "server token identifier limits do not reject native-generated token IDs" do
    token_id = String.duplicate("a", 32)
    Process.put(:credential_test_observer, self())
    actor = %{user_id: "admin", token_id: "admin-token", role: :administrator}

    for operation <- [:rotate_token, :revoke_token] do
      assert Credentials.token(operation, 1, token_id, actor,
               provider: Recorder,
               identifier_max_bytes: 3
             ) == {:ok, :applied}

      assert_received {:update, 1, {^operation, ^token_id}, ^actor}
    end

    issued =
      Credentials.issued(
        {:ok,
         %{
           outcome: :applied,
           version: 2,
           persisted: true,
           token: String.duplicate("A", 43),
           token_id: token_id,
           user_id: "admin"
         }},
        "operation"
      )

    assert issued.token_id == token_id
  end

  property "malformed issuance responses cannot deliver a secret or enter an exception message" do
    check all(bytes <- binary(max_length: 128), max_runs: 200) do
      result = %{
        outcome: :applied,
        version: 1,
        persisted: false,
        token_id: "id",
        user_id: "user",
        token: "!" <> bytes
      }

      assert_raise ArgumentError, "invalid issued credential response", fn ->
        Credentials.issued({:ok, result}, "operation")
      end
    end
  end

  test "one-time delivery preserves persistence uncertainty and removes private provider fields" do
    result = %{
      outcome: :applied,
      version: 3,
      persisted: false,
      token_id: "id",
      user_id: "user",
      token: String.duplicate("A", 43),
      token_digest: "private",
      authority: %{internal: "private"}
    }

    issued = Credentials.issued({:ok, result}, "operation")
    assert issued.persisted == false

    assert Map.keys(issued) |> Enum.sort() ==
             [:operation_id, :outcome, :persisted, :token, :token_id, :user_id, :version]
  end
end
