defmodule OpenDSC.Management.AuthTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias OpenDSC.Management.Auth

  @token String.duplicate("x", 43)
  @actor %{user_id: "alice", token_id: "token-a", role: :viewer}

  defmodule Provider do
    def authenticate(token) do
      send(self(), {:authenticated, token})
      Process.get(:authentication_result, {:error, :authentication_failed})
    end
  end

  test "authenticates case-insensitive bearer schemes without caching authority" do
    for role <- [:viewer, :operator, :administrator] do
      actor = %{@actor | role: role}
      Process.put(:authentication_result, {:ok, Map.put(actor, :unexpected_secret, "omit")})

      assert Auth.authenticate([{"authorization", "bEaReR  " <> @token}], Provider) ==
               {:ok, actor}

      assert_received {:authenticated, @token}
    end

    Process.put(:authentication_result, {:error, :authentication_failed})

    assert Auth.authenticate([{"authorization", "Bearer " <> @token}], Provider) ==
             {:error, :unauthenticated}
  end

  test "rejects missing, duplicate, malformed and oversized credentials before the provider" do
    for headers <- [
          [],
          [{"authorization", "Basic " <> @token}],
          [{"authorization", "Bearer\t" <> @token}],
          [{"authorization", "Bearer " <> @token <> "\r\n"}],
          [{"authorization", "Bearer " <> String.duplicate("x", 42) <> "+"}],
          [{"authorization", "Bearer " <> String.duplicate(" ", 4096) <> @token}],
          [{"authorization", "Bearer " <> @token}, {"authorization", "Bearer " <> @token}],
          [{"authorization", <<255, 254>>}]
        ] do
      assert Auth.authenticate(headers, Provider) == {:error, :unauthenticated}
      refute_received {:authenticated, _}
    end
  end

  test "distinguishes unavailable authority without exposing unexpected provider data" do
    for result <- [
          {:error, :not_ready},
          {:error, {:internal_failure, @token}},
          {:ok, %{user_id: "alice", token_id: @token, role: :superuser}},
          {:ok, %{user_id: "", token_id: "id", role: :administrator}},
          {:ok, %{user_id: "alice", role: :administrator}}
        ] do
      Process.put(:authentication_result, result)

      assert Auth.authenticate([{"authorization", "Bearer " <> @token}], Provider) ==
               {:error, :unavailable}
    end
  end

  property "malformed bearer values never reach the provider" do
    check all(value <- binary(max_length: 40), max_runs: 200) do
      assert Auth.authenticate([{"authorization", "Bearer " <> value}], Provider) ==
               {:error, :unauthenticated}

      refute_received {:authenticated, _}
    end
  end

  test "malformed provider identity identifiers are never promoted to trusted actors" do
    for field <- [:user_id, :token_id], value <- [<<255>>, "id\n", "id" <> <<127>>] do
      Process.put(:authentication_result, {:ok, Map.put(@actor, field, value)})

      assert Auth.authenticate([{"authorization", "Bearer " <> @token}], Provider) ==
               {:error, :unavailable}
    end
  end
end
