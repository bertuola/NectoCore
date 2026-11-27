defmodule OpenDSC.Management.Input do
  @moduledoc """
  Bounded management input decoding without core calls or atom creation.

  JSON uses the built-in decoder after byte, UTF-8 and nesting checks and
  rejects duplicate decoded object keys. Body
  reads share one monotonic deadline; compressed input is not decompressed.
  Management identifiers do not replace F10's peer/configuration validation.
  Strong `If-Match` framing follows RFC 9110 sections 8.8.3 and 13.1.1.

  ## Configuration

  This module reads no application environment. Trusted callers may supply
  `request_max_bytes` (1..1048576, default 1048576), `json_max_depth` (1..32,
  default 32), and `timeout_ms` (100..300000, default 5000) to JSON/body
  functions. Pagination accepts `page_size` and `page_max_size`, defaulting
  to 50 and 100 with `1 <= page_size <= page_max_size <= 100`.
  Invalid options raise an explicit configuration error, never a fallback.
  """

  @defaults [request_max_bytes: 1_048_576, json_max_depth: 32, timeout_ms: 5000]
  @controls ~r/[\x00-\x1f\x7f]/
  @version ~r/\A"([1-9][0-9]*)"\z/
  @page_limit ~r/\A[1-9][0-9]{0,2}\z/
  @query_max_bytes 3 * (4096 + byte_size("limit=100&cursor="))

  @doc "Decode a bounded UTF-8 JSON object, rejecting excessive nesting before decoding."
  def json(bytes, options \\ []) when is_binary(bytes) do
    decode(bytes, limits(options))
  end

  @doc "Read and decode an uncompressed JSON body, returning the latest connection on failure."
  def body(conn, options \\ []) do
    config = limits(options)

    if json_content?(conn) and identity_encoding?(conn) do
      deadline = System.monotonic_time(:millisecond) + config[:timeout_ms]

      with {:ok, bytes, updated} <- read_body(conn, config, deadline, [], 0) do
        decoded_body(bytes, updated, config)
      end
    else
      {:error, :unsupported_media_type, conn}
    end
  end

  @doc """
  Read an optional JSON object under the same byte/deadline limits as `body/2`.

  Empty input returns nil, distinct from a JSON null or other non-object value.
  Nonempty input requires an uncompressed application/json representation.
  Trusted callers may set `media_type: "merge-patch+json"` for RFC 7396 bodies.
  Callers defer input errors until authentication/authorization has run; neither
  body content nor errors select an operation or supply authenticated context.
  """
  def request_body(conn, options \\ []) do
    {media_type, options} = Keyword.pop(options, :media_type, "json")

    unless media_type in ["json", "merge-patch+json"],
      do: raise(ArgumentError, "invalid management media type")

    config = limits(options)

    if identity_encoding?(conn) and
         (json_content?(conn, media_type) or Plug.Conn.get_req_header(conn, "content-type") == []) do
      deadline = System.monotonic_time(:millisecond) + config[:timeout_ms]

      with {:ok, bytes, updated} <- read_body(conn, config, deadline, [], 0) do
        cond do
          bytes == "" -> {:ok, nil, updated}
          json_content?(conn, media_type) -> decoded_body(bytes, updated, config)
          true -> {:error, :unsupported_media_type, updated}
        end
      end
    else
      {:error, :unsupported_media_type, conn}
    end
  end

  defp decoded_body(bytes, conn, config) do
    case decode(bytes, config) do
      {:ok, value} -> {:ok, value, conn}
      {:error, reason} -> {:error, reason, conn}
    end
  end

  @doc "Parse exactly one strong, quoted, positive configuration version from normalized headers."
  def if_match(headers) do
    case for({"if-match", value} <- headers, do: value) do
      [] ->
        {:error, :precondition_required}

      [value] when is_binary(value) and byte_size(value) <= 128 ->
        case Regex.run(@version, value, capture: :all_but_first) do
          [digits] -> configuration_version(digits)
          _ -> {:error, :invalid_request}
        end

      _ ->
        {:error, :invalid_request}
    end
  end

  @doc "Parse a canonical positive F10 version of at most 126 decimal digits without atom creation."
  def configuration_version(value) when is_binary(value) and byte_size(value) in 1..126 do
    if Regex.match?(~r/\A[1-9][0-9]*\z/, value),
      do: {:ok, String.to_integer(value)},
      else: {:error, :invalid_request}
  end

  def configuration_version(_), do: {:error, :invalid_request}

  @doc "Validate a management-owned identifier of 1..128 UTF-8 bytes without ASCII controls."
  def identifier(value) do
    if safe_string?(value, 128), do: {:ok, value}, else: {:error, :invalid_request}
  end

  @doc "Validate a bounded UTF-8 peer identifier for URI and CLI transport."
  def peer_identifier(value) do
    if is_binary(value) and byte_size(value) in 1..4096 and String.valid?(value) and
         :binary.match(value, <<0>>) == :nomatch,
       do: {:ok, value},
       else: {:error, :invalid_request}
  end

  @doc "Validate only limit/cursor query parameters before duplicate keys can be collapsed."
  def page(query, options \\ []) when is_binary(query) do
    config = Keyword.validate!(options, page_size: 50, page_max_size: 100)
    default = config[:page_size]
    maximum = config[:page_max_size]

    unless is_integer(default) and is_integer(maximum) and
             default >= 1 and default <= maximum and maximum <= 100 do
      raise ArgumentError, "invalid management pagination limits"
    end

    with true <- byte_size(query) <= @query_max_bytes and valid_percent_encoding?(query),
         {:ok, parameters} <- query_parameters(query, ["limit", "cursor"]),
         {:ok, limit} <- page_limit(parameters["limit"], default, maximum),
         {:ok, cursor} <- cursor(parameters["cursor"]) do
      {:ok, %{limit: limit, cursor: cursor}}
    else
      _ -> {:error, :invalid_request}
    end
  end

  @doc """
  Parse duplicate-free alarm-history bounds, page size and continuation.

  Bounds accept RFC 3339 with a timezone and up to six fractional digits, or
  nonnegative Unix microseconds. No bounds selects latest history; `from` alone
  leaves the upper bound to the native history owner.
  """
  def alarm_history_page(query, options \\ []) when is_binary(query) do
    config = Keyword.validate!(options, page_size: 50, page_max_size: 100)
    default = config[:page_size]
    maximum = config[:page_max_size]

    unless is_integer(default) and is_integer(maximum) and
             default >= 1 and default <= maximum and maximum <= 100 do
      raise ArgumentError, "invalid management pagination limits"
    end

    with true <- byte_size(query) <= @query_max_bytes and valid_percent_encoding?(query),
         {:ok, parameters} <-
           query_parameters(query, ["from", "until", "limit", "cursor"]),
         {:ok, bounds} <- history_bounds(parameters),
         {:ok, limit} <- page_limit(parameters["limit"], default, maximum),
         {:ok, cursor} <- cursor(parameters["cursor"]) do
      {:ok, Map.merge(bounds, %{limit: limit, cursor: cursor})}
    else
      _ -> {:error, :invalid_request}
    end
  end

  defp limits(options) do
    config = Keyword.validate!(options, @defaults)

    for {key, minimum, maximum} <- [
          {:request_max_bytes, 1, 1_048_576},
          {:json_max_depth, 1, 32},
          {:timeout_ms, 100, 300_000}
        ] do
      value = config[key]

      unless is_integer(value) and value >= minimum and value <= maximum do
        raise ArgumentError, "invalid management input limit #{key}"
      end
    end

    config
  end

  defp decode(bytes, config) do
    cond do
      byte_size(bytes) > config[:request_max_bytes] ->
        {:error, :request_too_large}

      not String.valid?(bytes) ->
        {:error, :invalid_json}

      true ->
        with :ok <- depth(bytes, 0, false, config[:json_max_depth]) do
          decode_object(bytes)
        end
    end
  end

  defp decode_object(bytes) do
    decoders = [
      object_start: fn _ -> %{} end,
      object_push: fn key, value, acc ->
        if Map.has_key?(acc, key), do: throw(:management_duplicate_json_key)
        Map.put(acc, key, value)
      end,
      object_finish: fn acc, parent -> {acc, parent} end
    ]

    case JSON.decode(bytes, nil, decoders) do
      {value, _, rest} ->
        cond do
          not json_whitespace?(rest) -> {:error, :invalid_json}
          is_map(value) -> {:ok, value}
          true -> {:error, :invalid_request}
        end

      {:error, _} ->
        {:error, :invalid_json}
    end
  catch
    :management_duplicate_json_key -> {:error, :invalid_json}
  end

  defp json_whitespace?(<<>>), do: true

  defp json_whitespace?(<<byte, rest::binary>>) when byte in [?\s, ?\t, ?\r, ?\n],
    do: json_whitespace?(rest)

  defp json_whitespace?(_), do: false

  defp depth(<<>>, _, _, _), do: :ok

  defp depth(<<?\\, _, rest::binary>>, level, true, maximum),
    do: depth(rest, level, true, maximum)

  defp depth(<<?", rest::binary>>, level, quoted, maximum),
    do: depth(rest, level, not quoted, maximum)

  defp depth(<<byte, _::binary>>, level, false, maximum)
       when byte in [?{, ?[] and level >= maximum,
       do: {:error, :json_too_deep}

  defp depth(<<byte, rest::binary>>, level, false, maximum) when byte in [?{, ?[],
    do: depth(rest, level + 1, false, maximum)

  defp depth(<<byte, rest::binary>>, level, false, maximum) when byte in [?}, ?]],
    do: depth(rest, level - 1, false, maximum)

  defp depth(<<_, rest::binary>>, level, quoted, maximum),
    do: depth(rest, level, quoted, maximum)

  defp read_body(conn, config, deadline, chunks, size) do
    remaining = deadline - System.monotonic_time(:millisecond)

    if remaining <= 0 do
      {:error, :request_timeout, conn}
    else
      length = min(config[:request_max_bytes] - size + 1, 65_536)
      options = [length: length, read_length: length, read_timeout: remaining]

      case read_chunk(conn, options) do
        {tag, bytes, updated}
        when tag in [:ok, :more] and is_binary(bytes) and is_struct(updated, Plug.Conn) ->
          next_size = size + byte_size(bytes)

          cond do
            System.monotonic_time(:millisecond) >= deadline ->
              {:error, :request_timeout, updated}

            next_size > config[:request_max_bytes] ->
              {:error, :request_too_large, updated}

            tag == :more and bytes == "" ->
              {:error, :invalid_request, updated}

            tag == :more ->
              read_body(updated, config, deadline, [bytes | chunks], next_size)

            true ->
              {:ok, [bytes | chunks] |> Enum.reverse() |> IO.iodata_to_binary(), updated}
          end

        {:error, :timeout} ->
          {:error, :request_timeout, conn}

        _ ->
          {:error, :invalid_request, conn}
      end
    end
  end

  defp read_chunk(conn, options) do
    Plug.Conn.read_body(conn, options)
  rescue
    _ -> {:error, :invalid_request}
  catch
    :exit, _ -> {:error, :invalid_request}
    :throw, _ -> {:error, :invalid_request}
  end

  defp json_content?(conn, subtype \\ "json") do
    case Plug.Conn.get_req_header(conn, "content-type") do
      [value] when byte_size(value) <= 4096 ->
        case Plug.Conn.Utils.media_type(value) do
          {:ok, "application", ^subtype, _} -> true
          _ -> false
        end

      _ ->
        false
    end
  end

  defp identity_encoding?(conn) do
    case Plug.Conn.get_req_header(conn, "content-encoding") do
      [] -> true
      [value] when byte_size(value) == 8 -> Regex.match?(~r/\Aidentity\z/i, value)
      _ -> false
    end
  end

  defp query_parameters(query, allowed) do
    Enum.reduce_while(URI.query_decoder(query), {:ok, %{}}, fn {key, value}, {:ok, acc} ->
      if key in allowed and not Map.has_key?(acc, key) do
        {:cont, {:ok, Map.put(acc, key, value)}}
      else
        {:halt, {:error, :invalid_request}}
      end
    end)
  rescue
    ArgumentError -> {:error, :invalid_request}
  end

  defp valid_percent_encoding?(<<>>), do: true

  defp valid_percent_encoding?(<<?%, first, second, rest::binary>>)
       when first in ?0..?9 or first in ?a..?f or first in ?A..?F do
    (second in ?0..?9 or second in ?a..?f or second in ?A..?F) and
      valid_percent_encoding?(rest)
  end

  defp valid_percent_encoding?(<<?%, _::binary>>), do: false
  defp valid_percent_encoding?(<<_, rest::binary>>), do: valid_percent_encoding?(rest)

  defp page_limit(nil, default, _), do: {:ok, default}

  defp page_limit(value, _, maximum) do
    if byte_size(value) <= 3 and Regex.match?(@page_limit, value) do
      number = String.to_integer(value)
      if number <= maximum, do: {:ok, number}, else: {:error, :invalid_request}
    else
      {:error, :invalid_request}
    end
  end

  defp history_bounds(%{"from" => from, "until" => until}) do
    with {:ok, from} <- history_timestamp(from),
         {:ok, until} <- history_timestamp(until),
         true <- until > from do
      {:ok, %{from: from, until: until}}
    else
      _ -> :error
    end
  end

  defp history_bounds(%{"from" => from}) do
    with {:ok, from} <- history_timestamp(from), do: {:ok, %{from: from}}
  end

  defp history_bounds(parameters) do
    if Map.has_key?(parameters, "until"), do: :error, else: {:ok, %{}}
  end

  defp history_timestamp(value) when is_binary(value) and byte_size(value) in 1..32 do
    cond do
      Regex.match?(~r/\A(?:0|[1-9][0-9]*)\z/, value) ->
        history_microseconds(String.to_integer(value))

      Regex.match?(
        ~r/\A[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(?:\.[0-9]{1,6})?(?:Z|[+-][0-9]{2}:[0-9]{2})\z/i,
        value
      ) ->
        case DateTime.from_iso8601(String.upcase(value)) do
          {:ok, datetime, _offset} ->
            history_microseconds(DateTime.to_unix(datetime, :microsecond))

          _ ->
            :error
        end

      true ->
        :error
    end
  end

  defp history_timestamp(_), do: :error

  defp history_microseconds(value) when value in 0..9_223_372_036_854_775_807,
    do: {:ok, value}

  defp history_microseconds(_), do: :error

  defp cursor(nil), do: {:ok, nil}

  defp cursor(value) do
    if safe_string?(value, 4096), do: {:ok, value}, else: {:error, :invalid_request}
  end

  defp safe_string?(value, maximum)
       when is_binary(value) and byte_size(value) > 0 and byte_size(value) <= maximum,
       do: String.valid?(value) and not Regex.match?(@controls, value)

  defp safe_string?(_, _), do: false
end
