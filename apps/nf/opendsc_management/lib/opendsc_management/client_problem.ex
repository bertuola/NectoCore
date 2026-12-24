defmodule OpenDSC.Management.Client.Problem do
  @moduledoc """
  Allowlisted RFC 9457 metadata shared by HTTPS decoding and CLI rendering.

  Arbitrary titles, details and extension payloads are not reflected. Validation
  reasons retain only bounded symbolic labels and optional nonnegative indexes,
  preserving F10 diagnostics without copying application values.
  """
  alias OpenDSC.Management.Input
  @external_resource Path.expand("../../openapi.json", __DIR__)
  @properties @external_resource
              |> File.read!()
              |> JSON.decode!()
              |> get_in(["components", "schemas", "Problem", "properties"])
  @codes @properties["code"]["enum"]
  @outcomes @properties["outcome"]["enum"]
  @fields ~w(code status outcome operation_id current_version restart_required reasons)

  @doc "Project validated public problem metadata for the exact HTTP error status."
  def project(status, %{"code" => code, "status" => status} = document)
      when status in 400..599 and code in @codes do
    result = Map.take(document, @fields)
    if Enum.all?(result, &valid?/1), do: {:ok, result}, else: {:error, :invalid_response}
  end

  def project(_, _), do: {:error, :invalid_response}

  defp valid?({"code", _}), do: true
  defp valid?({"status", _}), do: true
  defp valid?({"outcome", value}), do: value in @outcomes
  defp valid?({"operation_id", value}), do: match?({:ok, _}, Input.identifier(value))
  defp valid?({"current_version", value}), do: is_integer(value) and value > 0
  defp valid?({"restart_required", value}), do: is_boolean(value)
  defp valid?({"reasons", values}) when is_list(values), do: Enum.all?(values, &reason?/1)
  defp valid?(_), do: false

  defp reason?(%{"field" => field, "reason" => reason} = value) do
    Enum.all?(Map.keys(value), &(&1 in ~w(field reason index))) and
      label?(field) and label?(reason) and
      (not Map.has_key?(value, "index") or (is_integer(value["index"]) and value["index"] >= 0))
  end

  defp reason?(_), do: false

  defp label?(value) when is_binary(value) and byte_size(value) in 1..128,
    do: Regex.match?(~r/\A[a-z][a-z0-9_]*\z/, value)

  defp label?(_), do: false
end
