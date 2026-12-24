defmodule OpenDSC.Management.PrivacyTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias OpenDSC.Management.CLIOutput

  @contract Path.expand("../openapi.json", __DIR__) |> File.read!() |> JSON.decode!()
  @private_fields ~w(
    token_digest digest private_key key_material authentication_vector subscriber_data
    imsi msisdn imei imeisv ue_ip_address location payload avps
  )

  test "OpenAPI schemas never expose credentials, key material, subscriber data or payloads" do
    keys = collect_keys(@contract)
    refute Enum.any?(@private_fields, &(&1 in keys))
  end

  property "arbitrary provider validation values never appear in CLI errors" do
    check all(value <- binary(min_length: 1, max_length: 128), max_runs: 128) do
      value = "private-" <> Base.encode16(value, case: :lower)

      problem = %{
        "code" => "invalid_input",
        "status" => 422,
        "detail" => value,
        "reasons" => [
          %{"field" => "peers", "reason" => value, "value" => value}
        ]
      }

      for format <- [:json, :text] do
        {exit, stdout, stderr} = CLIOutput.render({:error, problem}, format)
        assert exit != 0
        refute IO.iodata_to_binary([stdout, stderr]) =~ value
      end
    end
  end

  defp collect_keys(map) when is_map(map) do
    Enum.flat_map(map, fn {key, value} -> [to_string(key) | collect_keys(value)] end)
  end

  defp collect_keys(list) when is_list(list), do: Enum.flat_map(list, &collect_keys/1)
  defp collect_keys(_), do: []
end
