defmodule OpenDSC.Management.InputTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias OpenDSC.Management.Input

  defmodule BodyAdapter do
    def read_req_body({failure, observer}, _options) when failure in [:crash, :exit, :throw] do
      send(observer, :body_read_error)

      case failure do
        :crash -> raise "private-adapter-payload"
        :exit -> exit({:closed, "private-adapter-payload"})
        :throw -> throw({:closed, "private-adapter-payload"})
      end
    end

    def read_req_body({:late, observer}, _options) do
      Process.sleep(120)
      {:ok, "{}", {[], observer}}
    end

    def read_req_body({[chunk | rest], observer}, options) do
      send(observer, {:body_read, options})
      tag = if rest == [], do: :ok, else: :more
      {tag, chunk, {rest, observer}}
    end

    def read_req_body({reason, observer}, _options) when is_atom(reason) do
      send(observer, :body_read_error)
      {:error, reason}
    end
  end

  test "decodes only bounded UTF-8 JSON objects" do
    assert Input.json(~s({"peer":{"id":"a"},"enabled":true})) ==
             {:ok, %{"peer" => %{"id" => "a"}, "enabled" => true}}

    for data <- [
          "",
          "{",
          <<255>>,
          ~s({"a":"\n"}),
          "{} {}",
          "{} trailing",
          "{}" <> <<194, 160>>,
          ~s({"value":1e9999}),
          ~s({"value":) <> String.duplicate("9", 311) <> "}"
        ] do
      assert Input.json(data) == {:error, :invalid_json}
    end

    assert Input.json("{} \r\n\t") == {:ok, %{}}

    for data <- ["null", "true", "1", ~s("string"), "[]"] do
      assert Input.json(data) == {:error, :invalid_request}
    end

    assert Input.json("{}", request_max_bytes: 1) == {:error, :request_too_large}
  end

  test "bounds nesting before decoding and ignores quoted or escaped delimiters" do
    body = ~S({"text":"[[[{{{\\\"","nested":{}})
    assert {:ok, _} = Input.json(body, json_max_depth: 2)
    assert Input.json(body, json_max_depth: 1) == {:error, :json_too_deep}

    for depth <- 1..32 do
      body = String.duplicate(~s({"a":), depth) <> "0" <> String.duplicate("}", depth)
      assert {:ok, _} = Input.json(body, json_max_depth: depth)

      assert Input.json(~s({"a":) <> body <> "}", json_max_depth: depth) ==
               {:error, :json_too_deep}
    end
  end

  test "rejects duplicate decoded object keys at every nesting level" do
    for data <- [
          ~s({"a":1,"a":2}),
          ~S({"a":1,"\u0061":2}),
          ~s({"nested":{"a":1,"a":2}}),
          ~s({"nested":[{"a":1,"a":2}]})
        ] do
      assert Input.json(data) == {:error, :invalid_json}
    end

    assert Input.json(~s({"left":{"a":null},"right":{"a":2}})) ==
             {:ok, %{"left" => %{"a" => nil}, "right" => %{"a" => 2}}}
  end

  test "optional request bodies distinguish absence from invalid or untyped JSON" do
    empty = body_conn([""]) |> Plug.Conn.delete_req_header("content-type")
    assert {:ok, nil, _} = Input.request_body(empty)
    assert {:ok, %{}, _} = Input.request_body(body_conn(["{}"]))
    assert {:error, :invalid_request, _} = Input.request_body(body_conn(["null"]))

    untyped = body_conn(["{}"]) |> Plug.Conn.delete_req_header("content-type")
    assert {:error, :unsupported_media_type, _} = Input.request_body(untyped)

    assert {:error, :request_too_large, _} =
             Input.request_body(body_conn(["12345"]), request_max_bytes: 4)
  end

  test "adapter exceptions become explicit input errors without exposing exception payloads" do
    for failure <- [:crash, :exit, :throw] do
      conn = %{body_conn(["{}"]) | adapter: {BodyAdapter, {failure, self()}}}
      assert {:error, :invalid_request, ^conn} = Input.body(conn)
      assert_received :body_read_error
    end
  end

  test "rejects invalid limits instead of silently clamping configuration" do
    for options <- [
          [request_max_bytes: 0],
          [request_max_bytes: 1_048_577],
          [json_max_depth: 33],
          [timeout_ms: 0],
          [unrecognized: 1]
        ] do
      assert_raise ArgumentError, fn -> Input.json("{}", options) end
    end
  end

  test "reads chunked bodies with one deadline and rejects actual bytes above the limit" do
    conn = body_conn(["{\"a\":", "1", "}"])
    assert {:ok, %{"a" => 1}, updated} = Input.body(conn, request_max_bytes: 7)
    assert updated.adapter == {BodyAdapter, {[], self()}}

    timeouts =
      for _ <- 1..3 do
        assert_receive {:body_read, options}
        assert options[:length] > 0
        assert options[:read_length] > 0
        options[:read_timeout]
      end

    assert Enum.all?(timeouts, &(&1 > 0 and &1 <= 5000))
    assert Enum.sort(timeouts, :desc) == timeouts

    assert {:error, :request_too_large, _} =
             Input.body(body_conn(["{", String.duplicate(" ", 8)]), request_max_bytes: 8)

    assert {:error, :invalid_request, _} = Input.body(body_conn(["", "{}"]))
  end

  test "rejects unsupported media and encoding before reading and exposes read failures" do
    for {header, value} <- [
          {"content-type", "text/plain"},
          {"content-type", "application/json, text/plain"},
          {"content-encoding", "gzip"}
        ] do
      conn = body_conn(["{}"]) |> Plug.Conn.put_req_header(header, value)
      assert {:error, :unsupported_media_type, _} = Input.body(conn)
      refute_received {:body_read, _}
    end

    for {reason, expected} <- [timeout: :request_timeout, closed: :invalid_request] do
      conn = %{body_conn(["{}"]) | adapter: {BodyAdapter, {reason, self()}}}
      assert {:error, ^expected, _} = Input.body(conn)
      assert_received :body_read_error
    end
  end

  test "does not accept a last chunk arriving beyond the shared deadline" do
    conn = %{body_conn(["{}"]) | adapter: {BodyAdapter, {:late, self()}}}
    assert {:error, :request_timeout, _} = Input.body(conn, timeout_ms: 100)
  end

  test "requires exactly one bounded strong version precondition" do
    assert Input.if_match([{"if-match", ~s("12")}]) == {:ok, 12}
    assert Input.if_match([]) == {:error, :precondition_required}

    for values <- [
          [~s(W/"1")],
          ["*"],
          ["1"],
          [~s("0")],
          [~s("01")],
          [~s("1"), ~s("2")],
          [~s("1", "2")],
          ["\"" <> String.duplicate("1", 127) <> "\""],
          [<<255>>]
        ] do
      assert Input.if_match(Enum.map(values, &{"if-match", &1})) == {:error, :invalid_request}
    end
  end

  test "management identifiers honor byte and UTF-8 boundaries without changing peer rules" do
    valid = String.duplicate(<<195, 169>>, 64)
    assert Input.identifier(valid) == {:ok, valid}
    assert Input.peer_identifier("peer\n") == {:ok, "peer\n"}
    assert Input.peer_identifier("peer\0") == {:error, :invalid_request}

    for value <- ["", valid <> "a", <<255>>, "user\n", "user\0", "user" <> <<127>>] do
      assert Input.identifier(value) == {:error, :invalid_request}
    end
  end

  test "pagination rejects duplicate or unknown parameters and bounds cursors and limits" do
    assert Input.page("") == {:ok, %{limit: 50, cursor: nil}}

    assert Input.page("limit=100&cursor=opaque%3Bvalue") ==
             {:ok, %{limit: 100, cursor: "opaque;value"}}

    cursor = String.duplicate("!", 4096)

    assert Input.page(URI.encode_query(%{"cursor" => cursor})) ==
             {:ok, %{limit: 50, cursor: cursor}}

    for query <- [
          "limit=0",
          "limit=101",
          "limit=01",
          "limit=1&limit=2",
          "cursor=a&cursor=b",
          "actor=alice",
          "cursor=",
          "cursor=%FF",
          "cursor=%00",
          "cursor=%",
          "cursor=%0",
          "cursor=%GG",
          "cursor=" <> String.duplicate("x", 4097),
          String.duplicate("x", 8193)
        ] do
      assert Input.page(query) == {:error, :invalid_request}
    end
  end

  property "arbitrary binary JSON is bounded and returns only explicit errors or object data" do
    check all(bytes <- binary(max_length: 128), max_runs: 200) do
      case Input.json(bytes, request_max_bytes: 64, json_max_depth: 4) do
        {:ok, value} ->
          assert is_map(value)

        {:error, reason} ->
          assert reason in [:invalid_json, :invalid_request, :request_too_large, :json_too_deep]
      end
    end
  end

  property "header, identifier and cursor decoding safely handles arbitrary bytes" do
    check all(value <- binary(max_length: 160), max_runs: 200) do
      case Input.identifier(value) do
        {:ok, ^value} -> assert String.valid?(value) and byte_size(value) in 1..128
        {:error, :invalid_request} -> :ok
      end

      case Input.if_match([{"if-match", value}]) do
        {:ok, version} -> assert version > 0
        {:error, :invalid_request} -> :ok
      end

      case Input.page(URI.encode_query(%{"cursor" => value})) do
        {:ok, %{cursor: ^value}} -> assert String.valid?(value)
        {:error, :invalid_request} -> :ok
      end
    end
  end

  property "generated duplicate object keys are rejected rather than silently replaced" do
    check all(key <- string(:utf8, max_length: 24), max_runs: 200) do
      encoded = JSON.encode!(key)
      assert Input.json("{" <> encoded <> ":1," <> encoded <> ":2}") == {:error, :invalid_json}
    end
  end

  defp body_conn(chunks) do
    conn = Plug.Test.conn(:post, "/", "")
    conn = %{conn | adapter: {BodyAdapter, {chunks, self()}}}
    Plug.Conn.put_req_header(conn, "content-type", "application/json")
  end
end
