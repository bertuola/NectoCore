defmodule OpenDSC.Management.OutputTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias OpenDSC.Management.Output

  test "counts escaped keys, values and separators against the exact byte budget" do
    for value <- [
          %{},
          [],
          %{"\"\u2603" => ["\n", %{nested: true}, nil]},
          %{nil => 0, true => 1, false => 2},
          [0, [], %{}]
        ] do
      expected = JSON.encode!(value)
      size = byte_size(expected)
      assert {:ok, encoded} = Output.encode(value, response_max_bytes: size)
      assert IO.iodata_to_binary(encoded) == expected

      assert Output.encode(value, response_max_bytes: size - 1) ==
               {:error, :response_too_large}
    end
  end

  test "projects core nulls as JSON null without enabling arbitrary struct encoders" do
    assert {:ok, encoded} = Output.encode(%{value: :null, outcome: :applied})
    assert JSON.decode!(IO.iodata_to_binary(encoded)) == %{"value" => nil, "outcome" => "applied"}

    for value <- [
          %{value: <<255>>},
          %{value: self()},
          Date.utc_today(),
          %{a: fn -> :secret end},
          %{"a" => 1, a: 2}
        ] do
      assert Output.encode(value) == {:error, :invalid_response}
    end
  end

  test "bounds deeply nested and very large values before serializing the whole result" do
    nested = Enum.reduce(1..33, 0, fn _, value -> [value] end)
    assert Output.encode(nested) == {:error, :response_too_deep}

    for value <- [String.duplicate("x", 4096), Integer.pow(2, 32_768), List.duplicate(0, 4096)] do
      assert Output.encode(value, response_max_bytes: 32) == {:error, :response_too_large}
    end
  end

  test "invalid trusted byte limits are configuration errors" do
    for limit <- [0, -1, 1_048_577, nil, "100"] do
      assert_raise ArgumentError, fn -> Output.encode(%{}, response_max_bytes: limit) end
    end
  end

  property "generated JSON values preserve encoding and reject an insufficient byte budget" do
    check all(value <- json_value(3), max_runs: 200) do
      expected = JSON.encode!(value)
      size = byte_size(expected)
      assert {:ok, encoded} = Output.encode(value, response_max_bytes: size)
      assert IO.iodata_to_binary(encoded) == expected

      if size > 1 do
        assert Output.encode(value, response_max_bytes: size - 1) ==
                 {:error, :response_too_large}
      end
    end
  end

  defp json_value(0),
    do:
      one_of([
        integer(-1000..1000),
        float(),
        boolean(),
        constant(nil),
        string(:utf8, max_length: 12)
      ])

  defp json_value(depth) do
    one_of([
      json_value(0),
      list_of(json_value(depth - 1), max_length: 3),
      map_of(string(:utf8, max_length: 8), json_value(depth - 1), max_length: 3)
    ])
  end
end
