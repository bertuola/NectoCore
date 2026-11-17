defmodule OpenDSC.Management.Output do
  @moduledoc """
  Bounded JSON encoding for explicitly projected management results.

  Resource adapters must first select their documented public fields. This is
  not a projection of arbitrary core state. Encoding uses the built-in JSON
  encoder recursively, accounting for escaped strings, keys and separators
  before a complete response is allocated. Core `:null` values become JSON
  null; structs and non-JSON runtime values are rejected, not inspected.
  The built-in checked map encoder rejects atom/string key collisions.
  Failures contain no provider values or exception payloads.

  ## Configuration

  Trusted callers supply `response_max_bytes` (1..1048576, default 1048576).
  Response nesting is limited to 32 containers by the public JSON contract.
  Fixed problem envelopes have their own bounded shape so an undersized
  success budget can still produce a complete RFC 9457 error.
  """

  @doc "Encode projected JSON to iodata within its exact byte budget, or return an explicit failure."
  def encode(value, options \\ []) do
    config = Keyword.validate!(options, response_max_bytes: 1_048_576)
    maximum = config[:response_max_bytes]

    unless is_integer(maximum) and maximum >= 1 and maximum <= 1_048_576,
      do: raise(ArgumentError, "invalid management response limit")

    budget = :atomics.new(1, [])
    :atomics.put(budget, 1, maximum + 1)

    try do
      {:ok, JSON.encode_to_iodata!(value, fn item, _ -> encode_value(item, budget, 0) end)}
    rescue
      _ -> {:error, :invalid_response}
    catch
      {:management_encoding, reason} -> {:error, reason}
    end
  end

  defp encode_value(value, budget, depth) do
    charge(budget, 1)

    cond do
      is_struct(value) ->
        throw({:management_encoding, :invalid_response})

      is_map(value) ->
        if depth >= 32, do: throw({:management_encoding, :response_too_deep})
        charge(budget, if(value == %{}, do: 2, else: 1))
        :json.encode_map_checked(value, fn child, _ -> encode_value(child, budget, depth + 1) end)

      is_list(value) ->
        if depth >= 32, do: throw({:management_encoding, :response_too_deep})
        charge(budget, if(value == [], do: 2, else: 1))
        JSON.protocol_encode(value, fn child, _ -> encode_value(child, budget, depth + 1) end)

      is_binary(value) or is_integer(value) or is_float(value) or is_atom(value) ->
        primitive(value, budget)

      true ->
        throw({:management_encoding, :invalid_response})
    end
  end

  defp primitive(value, budget) do
    remaining = :atomics.get(budget, 1)

    cond do
      is_binary(value) and byte_size(value) + 2 > remaining ->
        throw({:management_encoding, :response_too_large})

      is_binary(value) and not String.valid?(value) ->
        throw({:management_encoding, :invalid_response})

      is_integer(value) and :erlang.external_size(value) - 6 > remaining ->
        throw({:management_encoding, :response_too_large})

      true ->
        json =
          JSON.protocol_encode(if(value == :null, do: nil, else: value), &JSON.protocol_encode/2)

        charge(budget, IO.iodata_length(json))
        json
    end
  end

  # Every recursive call accounts for a separator; nonempty containers offset
  # the final separator, and the initial extra byte offsets the root call.
  defp charge(budget, bytes) do
    if :atomics.sub_get(budget, 1, bytes) < 0,
      do: throw({:management_encoding, :response_too_large})
  end
end
