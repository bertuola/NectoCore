defmodule OpenDSC.Management.AuthorizationTest do
  use ExUnit.Case, async: true

  alias OpenDSC.Management.Authorization

  @contract Path.expand("../openapi.json", __DIR__) |> File.read!() |> JSON.decode!()
  @operations for {_path, item} <- @contract["paths"],
                  {_method, %{"operationId" => operation, "x-required-role" => role}} <- item,
                  do: {operation, role}

  for {operation, minimum} <- @operations, role <- [:viewer, :operator, :administrator] do
    test "#{role} access to #{operation} matches the reviewed contract" do
      ranks = %{"viewer" => 0, "operator" => 1, "administrator" => 2}
      actor = %{user_id: "alice", token_id: "token-a", role: unquote(role)}
      context = %{owner_id: "alice", capture_mode: :masked}

      expected =
        if unquote(operation) == "getMetrics" do
          if unquote(role) == :viewer, do: :ok, else: {:error, :forbidden}
        else
          if ranks[Atom.to_string(unquote(role))] >= ranks[unquote(minimum)],
            do: :ok,
            else: {:error, :forbidden}
        end

      assert Authorization.authorize(actor, unquote(operation), context) == expected
    end
  end

  test "unknown operations, roles and incomplete identities fail closed" do
    for actor <- [
          %{user_id: "alice", token_id: "id", role: :administrator},
          %{user_id: "alice", token_id: "id", role: :superuser},
          %{user_id: "alice", token_id: "id", role: "administrator"},
          %{role: :administrator},
          nil
        ] do
      assert Authorization.authorize(actor, "unregisteredOperation") == {:error, :forbidden}
    end

    assert Authorization.authorize(%{role: :administrator}, "listManagementUsers") ==
             {:error, :forbidden}

    assert Authorization.authorize(
             %{user_id: "alice", token_id: "id", role: :superuser},
             "getLiveness"
           ) == {:error, :forbidden}
  end

  test "operators cannot authorize unmasked capture or another user's capture" do
    actor = %{user_id: "alice", token_id: "id", role: :operator}

    assert Authorization.authorize(actor, "startCapture", %{capture_mode: :unmasked}) ==
             {:error, :forbidden}

    assert Authorization.authorize(actor, "startCapture", %{capture_mode: :unknown}) ==
             {:error, :forbidden}

    assert Authorization.authorize(actor, "stopCapture") == {:error, :forbidden}

    assert Authorization.authorize(actor, "stopCapture", %{
             owner_id: "bob",
             capture_mode: :masked
           }) == {:error, :forbidden}

    assert Authorization.authorize(actor, "stopCapture", %{
             owner_id: "alice",
             capture_mode: :unmasked
           }) == {:error, :forbidden}
  end

  test "malformed actor identifiers fail closed even for known roles and operations" do
    actor = %{user_id: "alice", token_id: "id", role: :administrator}

    for field <- [:user_id, :token_id], value <- [<<255>>, "id\n", "id" <> <<127>>] do
      assert Authorization.authorize(Map.put(actor, field, value), "listManagementUsers") ==
               {:error, :forbidden}
    end
  end

  test "administrators can authorize unmasked and non-owned capture operations" do
    actor = %{user_id: "alice", token_id: "id", role: :administrator}
    assert Authorization.authorize(actor, "startCapture", %{capture_mode: :unmasked}) == :ok

    assert Authorization.authorize(actor, "stopCapture", %{
             owner_id: "bob",
             capture_mode: :unmasked
           }) == :ok
  end
end
