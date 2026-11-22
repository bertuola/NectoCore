defmodule OpenDSC.Management.CLIArguments do
  @moduledoc """
  Bounded CLI argument parsing without credential reads or network effects.

  Parse failures return fixed codes, never argument values. Help enumerates the
  complete reviewed command inventory and every accepted switch. Server roles,
  configuration validation and mutation preconditions remain authoritative.

  ## Configuration

  | Options | Input contract |
  | --- | --- |
  | `--base-url`, `--ca-cert` | HTTP (default listener) or HTTPS endpoint, and optional HTTPS trust bundle |
  | `--token-file`, `--token-output` | Protected input and exclusive output paths; no raw-token switch |
  | `--expected-version` | Positive F10 version |
  | `--format`, `--timeout-ms` | `text`/`json`, 100..300000 ms |
  | `--limit`, `--cursor` | Collection-only continuation, 1..100 and at most 4096 bytes |
  | `--from`, `--until` | Required alarm-history interval in Unix microseconds; half-open and bounded to signed 64-bit |
  | `--help` | No credentials, files or listener required |

  At most 32 UTF-8 arguments of 4096 bytes each are accepted; controls and
  conflicting/repeated switches are rejected. JSON payloads belong on stdin,
  not command-line arguments or a token-bearing command trace.
  """
  alias OpenDSC.Management.CLICommands

  @switches [
    base_url: :string,
    token_file: :string,
    ca_cert: :string,
    expected_version: :integer,
    format: :string,
    timeout_ms: :integer,
    token_output: :string,
    help: :boolean,
    limit: :integer,
    cursor: :string,
    from: :integer,
    until: :integer
  ]

  @doc "Parse options and exact command arguments without accessing credentials or invoking providers."
  def parse(argv) when is_list(argv) do
    if length(argv) <= 32 and Enum.all?(argv, &valid_argument?/1),
      do: parse_valid(argv),
      else: {:error, :invalid_arguments}
  end

  def parse(_), do: {:error, :invalid_arguments}

  @doc "List command arguments, standard-input bodies and every available option."
  def help do
    commands =
      Enum.map_join(CLICommands.inventory(), "\n", fn entry ->
        args = Enum.map_join(entry.arguments, "", &(" <" <> Atom.to_string(&1) <> ">"))
        input = if entry.body_policy == :stdin, do: " < JSON-on-stdin", else: ""
        interval = if entry.history_bounded, do: " --from <FROM> --until <UNTIL>", else: ""
        "  " <> Enum.join(entry.command, " ") <> args <> interval <> input
      end)

    switches =
      Enum.map_join(@switches, "\n", fn {name, type} ->
        "  --" <>
          String.replace(Atom.to_string(name), "_", "-") <>
          if(type == :boolean, do: "", else: " VALUE")
      end)

    "Usage: opendsc-management --base-url URL [options] COMMAND\n\nCommands:\n" <>
      commands <> "\n\nAvailable options:\n" <> switches <> "\n"
  end

  defp parse_valid(argv) do
    switches = Enum.map(@switches, fn {name, type} -> {name, [type, :keep]} end)

    case OptionParser.parse(argv, strict: switches) do
      {options, words, []} ->
        cond do
          length(Keyword.keys(options)) != length(Enum.uniq(Keyword.keys(options))) ->
            {:error, :invalid_arguments}

          options[:help] == true ->
            :help

          true ->
            with {:ok, config} <- options(options),
                 {:ok, command} <- CLICommands.resolve(words),
                 :ok <- delivery(command, config),
                 {:ok, command} <- pagination(command, options) do
              {:ok, config, command}
            end
        end

      _ ->
        {:error, :invalid_arguments}
    end
  end

  defp options(options) do
    timeout = Keyword.get(options, :timeout_ms, 5000)
    format = Keyword.get(options, :format, "text")
    version = options[:expected_version]

    with true <- valid_endpoint?(options[:base_url]),
         true <- is_integer(timeout) and timeout in 100..300_000,
         true <- format in ["text", "json"],
         true <-
           is_nil(version) or
             (is_integer(version) and version > 0 and byte_size(Integer.to_string(version)) <= 126) do
      {:ok,
       %{
         base_url: options[:base_url],
         token_file: options[:token_file],
         token_output: options[:token_output],
         ca_cert: options[:ca_cert],
         expected_version: version,
         timeout_ms: timeout,
         format: if(format == "json", do: :json, else: :text)
       }}
    else
      _ -> {:error, :invalid_arguments}
    end
  end

  defp valid_endpoint?(value) when is_binary(value) do
    match?({:ok, _}, OpenDSC.Management.Client.endpoint(value))
  end

  defp valid_endpoint?(_), do: false

  defp delivery(%{token_delivery: true}, %{token_output: nil}),
    do: {:error, :token_output_required}

  defp delivery(%{token_delivery: false}, %{token_output: path}) when not is_nil(path),
    do: {:error, :invalid_arguments}

  defp delivery(_, _), do: :ok

  defp pagination(command, options) do
    page_options = Keyword.take(options, [:limit, :cursor])
    interval_options = Keyword.take(options, [:from, :until])
    limit = options[:limit]
    cursor = options[:cursor]
    from = options[:from]
    until = options[:until]

    cond do
      command.history_bounded and (is_nil(from) or is_nil(until)) ->
        {:error, :invalid_arguments}

      not command.history_bounded and interval_options != [] ->
        {:error, :invalid_arguments}

      command.history_bounded and
          (not valid_history_timestamp?(from) or not valid_history_timestamp?(until) or
             until <= from) ->
        {:error, :invalid_arguments}

      page_options != [] and not command.paginated ->
        {:error, :invalid_arguments}

      not is_nil(limit) and (not is_integer(limit) or limit not in 1..100) ->
        {:error, :invalid_arguments}

      not is_nil(cursor) and (cursor == "" or byte_size(cursor) > 4096) ->
        {:error, :invalid_arguments}

      true ->
        query =
          for key <- [:from, :until, :limit, :cursor],
              Keyword.has_key?(options, key) do
            {Atom.to_string(key), to_string(Keyword.fetch!(options, key))}
          end

        if query == [],
          do: {:ok, command},
          else: {:ok, %{command | path: command.path <> "?" <> URI.encode_query(query)}}
    end
  end

  defp valid_history_timestamp?(value),
    do: is_integer(value) and value in 0..9_223_372_036_854_775_807

  defp valid_argument?(value) when is_binary(value) and byte_size(value) <= 4096 do
    String.valid?(value) and
      Enum.all?(String.to_charlist(value), &(&1 >= 32 and &1 not in 127..159))
  end

  defp valid_argument?(_), do: false
end
