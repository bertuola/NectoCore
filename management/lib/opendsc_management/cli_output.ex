defmodule OpenDSC.Management.CLIOutput do
  @moduledoc """
  Bounded, secret-rejecting CLI rendering without inspecting native errors.

  JSON preserves the public result/problem document; text adds a short result
  label. Definite success goes to stdout, all failures/unconfirmed results to
  stderr. Exit codes are 0 (definite success), 1 (API rejection), 2 (usage or
  local setup), and 3 (pending/uncertain result or unsafe response).
  One-time credentials must be removed after protected delivery, never redacted
  into a misleading successful issuance response.

  ## Configuration

  `render/3` accepts `:json` or `:text`, optional forbidden secret strings and a
  fixed local cleanup warning (the `cli_warning` extension).
  These strings are checked against the entire encoded output. No configuration
  or credentials are loaded by this module.
  """
  alias OpenDSC.Management.{CLIArguments, Output}
  alias OpenDSC.Management.Client.Problem
  @external_resource Path.expand("../../openapi.json", __DIR__)
  @codes @external_resource
         |> File.read!()
         |> JSON.decode!()
         |> get_in(["components", "schemas", "Problem", "properties", "code", "enum"])
  @private ~w(token token_digest digest secret password private_key key_material authorization avps payload)
  @fallback %{"code" => "operation_uncertain", "status" => 502, "outcome" => "uncertain"}

  @doc "Return an exit code, stdout and stderr, rejecting secret-bearing or non-JSON results."
  def render(result, format, options \\ []) do
    config = Keyword.validate!(options, forbidden: [], warning: nil)

    with {:ok, document, exit} <- document(result),
         {:ok, document} <- warning(document, config[:warning]),
         false <- private?(document),
         {:ok, encoded} <- Output.encode(document),
         encoded = IO.iodata_to_binary(encoded),
         false <- Enum.any?(config[:forbidden], &String.contains?(encoded, &1)) do
      output = printable(encoded, format, exit)

      if IO.iodata_length(output) <= 1_048_576,
        do: streams(exit, output),
        else: rejected(format)
    else
      _ -> rejected(format)
    end
  end

  @doc "Render fixed local setup errors and optionally the complete available-option help."
  def local(reason, help? \\ false, format \\ :text) do
    code =
      if reason in [:token_output_required, :token_output_exists, :token_output_unavailable],
        do: Atom.to_string(reason),
        else: "invalid_arguments"

    output =
      if format == :json,
        do: JSON.encode!(%{"code" => code, "outcome" => "not_applied"}),
        else: code

    {2, "", output <> "\n" <> if(help?, do: "\n" <> CLIArguments.help(), else: "")}
  end

  defp document({:ok, %{status: status, body: body}}) when status in 200..299 and is_map(body) do
    exit =
      cond do
        body["outcome"] in ["pending", "uncertain"] -> 3
        body["outcome"] in ["rejected", "not_applied"] or body["code"] in @codes -> 1
        true -> 0
      end

    {:ok, body, exit}
  end

  defp document({:error, %{"code" => code, "status" => status} = problem})
       when code in @codes and status in 400..599 do
    exit =
      if problem["outcome"] in ["pending", "uncertain"] or code == "operation_uncertain",
        do: 3,
        else: 1

    with {:ok, safe} <- Problem.project(status, problem), do: {:ok, safe, exit}
  end

  defp document(_), do: {:error, :invalid_response}

  defp warning(document, nil), do: {:ok, document}

  defp warning(document, :token_output_cleanup_failed),
    do: {:ok, Map.put(document, "cli_warning", "token_output_cleanup_failed")}

  defp warning(_, _), do: {:error, :invalid_response}

  defp private?(map) when is_map(map),
    do:
      Enum.any?(map, fn {key, value} ->
        not is_binary(key) or String.downcase(key) in @private or private?(value)
      end)

  defp private?(list) when is_list(list), do: Enum.any?(list, &private?/1)
  defp private?(_), do: false

  defp printable(encoded, :json, _), do: [encoded, "\n"]
  defp printable(encoded, :text, 0), do: ["result: ", encoded, "\n"]
  defp printable(encoded, :text, 1), do: ["error: ", encoded, "\n"]
  defp printable(encoded, :text, 3), do: ["unconfirmed: ", encoded, "\n"]

  defp rejected(format), do: streams(3, printable(JSON.encode!(@fallback), format, 3))
  defp streams(0, output), do: {0, output, ""}
  defp streams(exit, output), do: {exit, "", output}
end
