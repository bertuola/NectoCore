defmodule OpenDSC.Management.InputPropertyTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias OpenDSC.Management.{Auth, Input}

  defmodule Provider do
    def authenticate(token) do
      send(self(), {:authenticated, token})
      {:error, :authentication_failed}
    end
  end

  property "generated JSON nesting beyond the configured bound is rejected" do
    check all(depth <- integer(5..32), max_runs: 128) do
      body =
        ~s({"nested":) <>
          String.duplicate("[", depth) <>
          "0" <>
          String.duplicate("]", depth) <> "}"

      assert Input.json(body, request_max_bytes: 256, json_max_depth: 4) ==
               {:error, :json_too_deep}
    end
  end

  property "generated If-Match values are either canonical strong versions or explicit errors" do
    check all(value <- binary(max_length: 160), max_runs: 200) do
      case Input.if_match([{"if-match", value}]) do
        {:ok, version} ->
          assert version > 0
          assert value == ~s("#{version}")

        {:error, :invalid_request} ->
          :ok
      end
    end
  end

  property "generated bearer headers reach the provider only with exact token framing" do
    check all(token <- binary(max_length: 42), max_runs: 200) do
      assert Auth.authenticate([{"authorization", "Bearer " <> token}], Provider) ==
               {:error, :unauthenticated}

      refute_received {:authenticated, _}
    end
  end
end
