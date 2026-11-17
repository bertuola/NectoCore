defmodule OpenDSC.Management.OpenAPITest do
  use ExUnit.Case, async: true

  @canonical Path.expand("../openapi.json", __DIR__)
  @inventory Path.expand("../../specs/015-management-api-cli/contracts/operations.md", __DIR__)
  @contract Path.expand(
              "../../specs/015-management-api-cli/contracts/management.openapi.json",
              __DIR__
            )

  setup_all do
    {:ok, document: @canonical |> File.read!() |> JSON.decode!()}
  end

  test "every inventoried operation has exactly one canonical contract entry", %{
    document: document
  } do
    inventory_ids =
      Regex.scan(~r/^\| (\w+) \| (?:GET|PUT|POST|DELETE) /m, File.read!(@inventory))
      |> Enum.map(fn [_, id] -> id end)

    contract_ids = Enum.map(operations(document), & &1["operationId"])

    assert length(inventory_ids) == length(Enum.uniq(inventory_ids))
    assert length(contract_ids) == length(Enum.uniq(contract_ids))
    assert Enum.sort(contract_ids) == Enum.sort(inventory_ids)
    assert File.read!(@canonical) == File.read!(@contract)
  end

  test "supported successes are typed and absent providers cannot promise success", %{
    document: document
  } do
    for operation <- operations(document) do
      assert operation["x-required-role"] in ["viewer", "operator", "administrator"]
      assert is_boolean(operation["x-audit-required"])

      successes =
        Enum.filter(operation["responses"], fn {status, _} -> String.starts_with?(status, "2") end)

      if operation["x-provider-state"] == "unavailable" do
        assert successes == []
        assert operation["responses"]["503"]
      else
        refute successes == []

        for {_, response} <- successes do
          assert response["content"]["application/json"]["schema"]["$ref"]
        end
      end

      assert operation["responses"]["401"]
      assert operation["responses"]["403"]
      assert operation["responses"]["default"]
    end
  end

  test "all local references resolve, including request and error schemas", %{document: document} do
    verify_references(document, document)
  end

  test "every advertised operation survives the shared audit envelope allowlist", %{
    document: document
  } do
    for operation <- operations(document) do
      id = operation["operationId"]
      event = :opendsc_log.event("audit.intent", %{operation: id})
      assert event.details.operation == id
    end
  end

  defp operations(document) do
    for {_, path} <- document["paths"],
        {method, operation} <- path,
        method in ["get", "put", "post", "delete"],
        do: operation
  end

  defp verify_references(value, document) when is_map(value) do
    if reference = value["$ref"] do
      assert String.starts_with?(reference, "#/")

      reference
      |> String.trim_leading("#/")
      |> String.split("/")
      |> Enum.reduce(document, fn key, current -> Map.fetch!(current, key) end)
    end

    Enum.each(value, fn {_, nested} -> verify_references(nested, document) end)
  end

  defp verify_references(value, document) when is_list(value) do
    Enum.each(value, &verify_references(&1, document))
  end

  defp verify_references(_, _), do: :ok
end
