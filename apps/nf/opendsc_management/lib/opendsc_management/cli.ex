defmodule OpenDSC.Management.CLI do
  @moduledoc """
  Thin REST (HTTP or HTTPS) escript entry point; never starts or dispatches to the core.

  All mutations remain REST requests subject to server-owned authentication,
  authorization, version checks, audit and F10 validation. Input, credential
  delivery and output use bounded shared helpers. No mutation is replayed.

  ## Configuration

  See `CLIArguments.help/0` for the reviewed command/options inventory. Resource
  bodies are JSON objects on stdin, bounded to 1 MiB and the selected timeout.
  `run/2` accepts a trusted input device and optional explicit environment token
  for isolated tests; production reads stdin and the approved credential source.
  """
  alias OpenDSC.Management.{CLIArguments, CLIOutput, Client, Input, TokenOutput}

  @doc "Execute the escript, writing only sanitized output and returning the documented exit code."
  def main(argv) do
    {exit, stdout, stderr} = run(argv)
    IO.binwrite(:stdio, stdout)
    IO.binwrite(:stderr, stderr)
    if exit != 0, do: System.halt(exit)
  end

  @doc "Execute one CLI operation and return its exit code, stdout and stderr."
  def run(argv, options \\ []) do
    options = Keyword.validate!(options, [:environment_token, input: :stdio])

    case CLIArguments.parse(argv) do
      :help ->
        {0, CLIArguments.help(), ""}

      {:error, reason} ->
        CLIOutput.local(reason, true)

      {:ok, config, command} ->
        with {:ok, command} <- body(command, config.timeout_ms, options[:input]),
             {:ok, reservation} <- reserve(command, config) do
          result = Client.request(config, command, Keyword.take(options, [:environment_token]))
          finish(result, reservation, config.format)
        else
          {:error, {:input, reason}} ->
            {code, status} =
              case reason do
                :request_too_large -> {"body_too_large", 413}
                :request_timeout -> {"invalid_input", 408}
                _ -> {"invalid_input", 400}
              end

            CLIOutput.render(
              {:error, %{"code" => code, "status" => status, "outcome" => "not_applied"}},
              config.format
            )

          {:error, reason} ->
            CLIOutput.local(reason, false, config.format)
        end
    end
  end

  defp body(%{body: :stdin} = command, timeout, input) do
    reader =
      Task.async(fn ->
        try do
          IO.binread(input, 1_048_577)
        catch
          _, _ -> {:error, :input_unavailable}
        end
      end)

    bytes =
      case Task.yield(reader, timeout) do
        {:ok, bytes} ->
          bytes

        nil ->
          Task.shutdown(reader, :brutal_kill)
          {:error, :request_timeout}
      end

    case bytes do
      {:error, reason} ->
        {:error, {:input, reason}}

      value when is_binary(value) ->
        case Input.json(value) do
          {:ok, document} -> {:ok, %{command | body: document}}
          {:error, reason} -> {:error, {:input, reason}}
        end

      _ ->
        {:error, {:input, :invalid_request}}
    end
  end

  defp body(command, _, _), do: {:ok, command}
  defp reserve(%{token_delivery: true}, config), do: TokenOutput.reserve(config.token_output)
  defp reserve(_, _), do: {:ok, nil}
  defp finish(result, nil, format), do: CLIOutput.render(result, format)

  defp finish({:ok, %{body: body} = response}, reservation, format) do
    token = body["token"]
    result = TokenOutput.complete(reservation, token)
    forbidden = if is_binary(token) and token != "", do: [token], else: []

    case result do
      :ok ->
        CLIOutput.render({:ok, %{response | body: Map.delete(body, "token")}}, format,
          forbidden: forbidden
        )

      {:error, :token_delivery_failed} ->
        problem =
          body
          |> Map.take(~w(operation_id))
          |> Map.put("current_version", body["version"])
          |> Map.merge(%{
            "code" => "operation_uncertain",
            "status" => 502,
            "outcome" => "uncertain"
          })

        CLIOutput.render({:error, problem}, format, forbidden: forbidden)
    end
  end

  defp finish({:error, _} = result, reservation, format) do
    rendered = CLIOutput.render(result, format)

    case TokenOutput.abort(reservation) do
      :ok ->
        rendered

      {:error, _} ->
        CLIOutput.render(result, format, warning: :token_output_cleanup_failed)
    end
  end
end
