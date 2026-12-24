defmodule OpenDSC.Management.OpenAPITest do
  use ExUnit.Case, async: true

  @canonical Path.expand("../openapi.json", __DIR__)
  @inventory Path.expand(
               "../../../../specs/015-management-api-cli/contracts/operations.md",
               __DIR__
             )
  @contract Path.expand(
              "../../../../specs/015-management-api-cli/contracts/management.openapi.json",
              __DIR__
            )
  @published Path.expand("../../../../docs/api/management.openapi.json", __DIR__)
  @router Path.expand("../lib/opendsc_management/router.ex", __DIR__)
  @cli_contract Path.expand(
                  "../../../../specs/015-management-api-cli/contracts/cli.md",
                  __DIR__
                )

  setup_all do
    {:ok, document: @canonical |> File.read!() |> JSON.decode!()}
  end

  test "every operation appears exactly once in the grouped API reference", %{document: document} do
    tags = Map.fetch!(document, "tags")
    tag_names = Enum.map(tags, & &1["name"])
    groups = Map.fetch!(document, "x-tagGroups")
    grouped_tags = Enum.flat_map(groups, & &1["tags"])

    assert tags != []
    assert Enum.all?(tags, &(is_binary(&1["description"]) and &1["description"] != ""))
    assert Enum.all?(groups, &(is_binary(&1["name"]) and &1["tags"] != []))
    assert length(tag_names) == length(Enum.uniq(tag_names))
    assert Enum.sort(grouped_tags) == Enum.sort(tag_names)

    used_tags =
      for operation <- operations(document) do
        assert [tag] = operation["tags"]
        assert tag in grouped_tags
        tag
      end

    assert Enum.sort(Enum.uniq(used_tags)) == Enum.sort(tag_names)
  end

  test "peer schema describes the peer-local port rather than a listener reference", %{
    document: document
  } do
    peer = document["components"]["schemas"]["Peer"]
    refute "local_port" in peer["required"]

    assert Map.drop(peer["properties"]["local_port"], ["description"]) == %{
             "type" => "integer",
             "minimum" => 0,
             "maximum" => 65_535
           }

    refute Map.has_key?(peer["properties"], "listener_id")
  end

  test "DOIC provisioning documents only bounded modes and unavailable provider", %{
    document: document
  } do
    operation = document["paths"]["/doic/sequence-ledger/provision"]["post"]
    schema = operation["requestBody"]["content"]["application/json"]["schema"]
    assert operation["operationId"] == "provisionDoicSequenceLedger"
    assert operation["x-required-role"] == "administrator"
    assert operation["x-audit-required"]
    assert operation["x-provider-state"] == "unavailable"
    assert schema["required"] == ["mode"]
    assert schema["additionalProperties"] == false
    assert schema["properties"]["mode"]["enum"] == ["fresh", "recover"]
    refute Map.has_key?(operation["responses"], "200")
  end

  test "backend resources document paging, runtime merge patches and definite creation", %{
    document: document
  } do
    collection = document["paths"]["/backend-bindings"]
    get = collection["get"]
    assert Enum.any?(get["parameters"], &(&1["$ref"] == "#/components/parameters/Limit"))

    assert get["responses"]["200"]["content"]["application/json"]["schema"]["$ref"] ==
             "#/components/schemas/BackendPage"

    refute Map.has_key?(get["responses"]["200"], "headers")
    assert Map.has_key?(collection["post"]["responses"], "201")
    refute Map.has_key?(collection["post"]["responses"], "200")
    assert Map.has_key?(collection["post"]["responses"]["201"]["headers"], "Location")
    assert Map.has_key?(collection["post"]["responses"], "409")
    item = document["paths"]["/backend-bindings/{backend_id}"]
    assert item["patch"]["operationId"] == "patchBackendBinding"

    assert item["patch"]["requestBody"]["content"]["application/merge-patch+json"]["schema"][
             "$ref"
           ] ==
             "#/components/schemas/BackendMergePatch"

    properties = document["components"]["schemas"]["Backend"]["properties"]
    assert properties["id"]["$ref"] == "#/components/schemas/BackendId"
    assert document["components"]["schemas"]["BackendId"]["pattern"] != nil
    assert properties["answer_timeout_ms"]["default"] == 1000
    assert properties["alarm_raise_count"]["default"] == 5
    assert properties["alarm_clear_count"]["default"] == 2
    patch = document["components"]["schemas"]["BackendMergePatch"]
    assert patch["additionalProperties"] == false
    assert patch["minProperties"] == 1
    refute Map.has_key?(patch["properties"], "id")
    refute Map.has_key?(patch["properties"], "applications")
  end

  test "every inventoried operation has exactly one canonical contract entry", %{
    document: document
  } do
    assert document["openapi"] == "3.1.0"

    assert Map.delete(document["components"]["securitySchemes"]["BearerToken"], "description") ==
             %{"type" => "http", "scheme" => "bearer", "bearerFormat" => "opaque"}

    assert document["security"] == [%{"BearerToken" => []}]

    inventory_ids =
      Regex.scan(~r/^\| (\w+) \| (?:GET|PUT|POST|DELETE|PATCH) /m, File.read!(@inventory))
      |> Enum.map(fn [_, id] -> id end)

    contract_ids = Enum.map(operations(document), & &1["operationId"])

    assert length(inventory_ids) == length(Enum.uniq(inventory_ids))
    assert length(contract_ids) == length(Enum.uniq(contract_ids))
    assert length(inventory_ids) == 68
    assert length(contract_ids) == 69
    assert Enum.sort(Enum.reject(contract_ids, &(&1 == "getMetrics"))) == Enum.sort(inventory_ids)
    assert File.read!(@canonical) == File.read!(@contract)
    assert File.read!(@canonical) == File.read!(@published)
  end

  test "peer updates and default-route removal have explicit validated contracts", %{
    document: document
  } do
    refute Map.has_key?(document["paths"], "/routes/migrate-ids")
    refute Map.has_key?(document["paths"]["/routes"], "put")
    refute Map.has_key?(document["paths"]["/routes"], "delete")
    update = document["paths"]["/peers/{peer_id}"]["patch"]
    assert update["operationId"] == "patchPeerConfiguration"
    assert update["x-required-role"] == "administrator"
    assert update["x-audit-required"]
    assert Enum.any?(update["parameters"], &(&1["$ref"] == "#/components/parameters/IfMatch"))

    assert document["components"]["requestBodies"]["PeerMergePatch"]["content"][
             "application/merge-patch+json"
           ][
             "schema"
           ]["$ref"] == "#/components/schemas/PeerMergePatch"

    update_schema = document["components"]["schemas"]["PeerMergePatch"]
    assert update_schema["type"] == "object"
    assert update_schema["additionalProperties"] == false
    assert Map.has_key?(update_schema["properties"], "id")
    refute Map.has_key?(update_schema["properties"], "enabled")

    assert Enum.any?(
             update_schema["properties"]["diameter_timer_set"]["anyOf"],
             &(&1["type"] == "null")
           )

    assert document["components"]["schemas"]["Peer"]["properties"]["administrative_state"]["enum"] ==
             ["enabled", "disabled"]

    creation_schema = document["components"]["schemas"]["DisabledPeer"]["allOf"] |> List.last()
    refute "administrative_state" in Map.get(creation_schema, "required", [])
    assert creation_schema["properties"]["administrative_state"]["default"] == "disabled"

    route_schema = document["components"]["schemas"]["Routing"]
    assert length(route_schema["properties"]["default_route"]["oneOf"]) == 2
    assert route_schema["properties"]["default_route"]["description"] =~ "null removes"
  end

  test "F14 topology policy has a versioned audited REST and CLI configuration contract", %{
    document: document
  } do
    path = document["paths"]["/policies/topology-hiding"]
    get = path["get"]
    patch = path["patch"]
    refute Map.has_key?(path, "put")

    assert get["x-required-role"] == "viewer"
    refute get["x-audit-required"]

    assert get["responses"]["200"]["headers"]["ETag"]["$ref"] ==
             "#/components/headers/ConfigurationVersion"

    assert get["responses"]["200"]["content"]["application/json"]["schema"]["$ref"] ==
             "#/components/schemas/TopologyHidingSettings"

    assert patch["x-required-role"] == "administrator"
    assert patch["x-audit-required"]
    assert patch["parameters"] |> Enum.any?(&(&1["$ref"] == "#/components/parameters/IfMatch"))

    assert patch["requestBody"]["content"]["application/merge-patch+json"]["schema"]["$ref"] ==
             "#/components/schemas/TopologyHidingSettingsPatch"

    assert patch["responses"]["200"]["content"]["application/json"]["schema"]["$ref"] ==
             "#/components/schemas/ChangeResult"

    refute Map.has_key?(patch, "x-provider-state")

    assert document["paths"]["/policies/topology-hiding/peers"]["post"]["responses"]["201"][
             "headers"
           ]["Location"]

    assert document["paths"]["/policies/topology-hiding/peers/{peer_id}"]["patch"]["operationId"] ==
             "patchTopologyHidingPeer"

    assert document["paths"]["/policies/topology-hiding/peers/{peer_id}"]["delete"]["operationId"] ==
             "removeTopologyHidingPeer"

    policy = document["components"]["schemas"]["TopologyHidingPolicy"]
    assert policy["properties"]["retention_days"]["minimum"] == 1
    assert policy["properties"]["retention_days"]["maximum"] == 3650

    assert policy["properties"]["partners"]["additionalProperties"]["$ref"] ==
             "#/components/schemas/TopologyHidingPartner"

    assert document["components"]["schemas"]["Configuration"]["properties"]["topology_hiding"][
             "$ref"
           ] == "#/components/schemas/TopologyHidingPolicy"
  end

  test "route schemas reject invalid targets and match expressions" do
    script = """
    import json, sys
    from jsonschema import Draft202012Validator
    doc = json.load(open(sys.argv[1], encoding="utf-8"))
    validator = Draft202012Validator({"$ref": "#/components/schemas/Route", "components": doc["components"]})
    route = {"realm": "example.net", "peer_id": "peer"}
    match = {"operator": "exists", "path": ["Session-Id"]}
    cases = [
        (route, True),
        ({"realm": "example.net"}, False),
        ({"realm": "example.net", "peers": []}, False),
        ({**route, "peers": [{"peer_id": "peer"}]}, False),
        ({**route, "match": 42}, False),
        ({**route, "match": match}, False),
        ({**route, "application_id": 4, "match": match}, True),
        ({**route, "application_id": 4, "match": {**match, "value": 1}}, False),
    ]
    for candidate, expected in cases:
        assert validator.is_valid(candidate) == expected, candidate
    """

    assert {_, 0} = System.cmd("python3", ["-c", script, @canonical], stderr_to_stdout: true)
  end

  test "new version-bound resource reads document their ETags", %{document: document} do
    for path <- [
          "/peers/{peer_id}",
          "/routes/{route_id}",
          "/policies/screening/partners/{partner_id}",
          "/policies/screening/roles/{realm}/{application_id}",
          "/backend-bindings/{backend_id}"
        ] do
      assert get_in(document, [
               "paths",
               path,
               "get",
               "responses",
               "200",
               "headers",
               "ETag",
               "$ref"
             ]) == "#/components/headers/ConfigurationVersion"
    end

    for path <- [
          "/peers/{peer_id}/status",
          "/routes/{route_id}",
          "/policies/screening/partners/{partner_id}",
          "/policies/screening/roles/{realm}/{application_id}",
          "/backend-bindings/{backend_id}"
        ] do
      assert document["paths"][path]["get"]["responses"]["404"]["$ref"] ==
               "#/components/responses/Problem"
    end
  end

  test "screening patches and removal rules have strict request contracts", %{
    document: document
  } do
    refute Map.has_key?(document["paths"], "/policies/screening")

    for path <- ["/policies/screening/partners", "/policies/screening/roles"] do
      assert Map.keys(document["paths"][path]) |> Enum.sort() == ~w(get post)
      assert document["paths"][path]["post"]["responses"]["201"]["headers"]["Location"]
      refute document["paths"][path]["get"]["responses"]["200"]["headers"]
    end

    for path <- [
          "/policies/screening/partners/{partner_id}",
          "/policies/screening/roles/{realm}/{application_id}"
        ] do
      assert document["paths"][path]["patch"]["requestBody"]["content"][
               "application/merge-patch+json"
             ]

      refute document["paths"][path]["put"]
    end

    script = """
    import json, sys
    from jsonschema import Draft202012Validator
    doc = json.load(open(sys.argv[1]))
    def valid(name, value):
        return Draft202012Validator({"$ref": "#/components/schemas/" + name, "components": doc["components"]}).is_valid(value)
    assert valid("PartnerPatch", {"on_reject": {"result_code": 5003}, "screening_mode": None})
    assert valid("PartnerPatch", {"on_reject": {"action": "discard", "result_code": None}})
    assert not valid("PartnerPatch", {"id": "renamed"})
    assert not valid("PartnerPatch", {"unknown": True})
    assert valid("ScreeningRolePatch", {"role": "proxy"})
    assert valid("ScreeningRolePatch", {"role": None})
    assert not valid("ScreeningRolePatch", {"realm": "renamed.net"})
    partner = {"id": "p1", "on_reject": {"action": "discard"}}
    assert not valid("Partner", {**partner, "remove_avps": [42]})
    assert not valid("Partner", {**partner, "remove_avps": [{}]})
    rule = {"application_id": "s6a", "command_code": "ULR", "max_depth": 1, "path": [{"vendor_id": 0, "code": 301}]}
    assert valid("Partner", {**partner, "remove_avps": [rule]})
    assert not valid("Partner", {**partner, "remove_avps": [{**rule, "path": [{"vendor_id": 0, "code": 263}]}]})
    """

    assert {_, 0} = System.cmd("python3", ["-c", script, @canonical], stderr_to_stdout: true)
  end

  test "canonical document passes the OpenAPI 3.1 validator and rejects invalid versions", %{
    document: document
  } do
    {output, 0} =
      System.cmd("openapi-spec-validator", [@canonical], stderr_to_stdout: true)

    refute output =~ "ERROR"

    invalid_path =
      Path.join(
        System.tmp_dir!(),
        "opendsc-openapi-invalid-#{System.unique_integer([:positive])}.json"
      )

    File.write!(invalid_path, document |> Map.put("openapi", "not-openapi") |> JSON.encode!())

    try do
      {invalid_output, status} =
        System.cmd("openapi-spec-validator", [invalid_path], stderr_to_stdout: true)

      assert status != 0
      assert invalid_output != ""
    after
      File.rm(invalid_path)
    end
  end

  test "router methods and paths, role policies, preconditions, and CLI mappings match OpenAPI",
       %{
         document: document
       } do
    contract_routes =
      for {path, item} <- document["paths"],
          {method, _operation} <- item,
          method in ["get", "post", "put", "delete", "patch"],
          do: {method, path}

    router_routes =
      Regex.scan(
        ~r/^\s*(get|post|put|delete|patch)\s+"(\/v1\/[^"]+)"/m,
        File.read!(@router)
      )
      |> Enum.map(fn [_, method, path] ->
        path =
          path
          |> String.replace_prefix("/v1", "")

        path = Regex.replace(~r/:([a-z_]+)/, path, fn _, name -> "{#{name}}" end)

        {method, path}
      end)

    assert Enum.sort(router_routes) == Enum.sort(contract_routes)

    cli_entries = OpenDSC.Management.CLICommands.inventory()

    methods = %{
      "get" => :get,
      "post" => :post,
      "put" => :put,
      "delete" => :delete,
      "patch" => :patch
    }

    for operation <- operations(document) do
      operation_id = operation["operationId"]
      {:ok, policy} = OpenDSC.Management.Operations.policy(operation_id)
      assert Atom.to_string(policy.minimum_role) == operation["x-required-role"]
      assert policy.audited == operation["x-audit-required"]

      versioned =
        Enum.any?(
          operation["parameters"] || [],
          &(&1["$ref"] == "#/components/parameters/IfMatch")
        )

      assert policy.versioned == versioned

      path =
        case Enum.find_value(document["paths"], fn {path, item} ->
               if Enum.any?(item, fn {method, candidate} ->
                    method in ["get", "post", "put", "delete", "patch"] and
                      candidate["operationId"] == operation_id
                  end),
                  do: path
             end) do
          nil -> flunk("operation has no path: #{operation_id}")
          path -> "/v1" <> path
        end

      entries = Enum.filter(cli_entries, &(&1.operation == operation_id))

      if operation["x-cli-available"] == false do
        assert entries == []
      else
        refute entries == []
      end

      for entry <- entries do
        assert entry.path == path
        assert entry.method == Map.fetch!(methods, route_method(document, operation_id))
        assert entry.minimum_role == operation["x-required-role"]
        assert entry.audited == operation["x-audit-required"]
        assert entry.versioned == policy.versioned
      end
    end

    assert Enum.all?(cli_entries, fn entry ->
             Enum.any?(operations(document), &(&1["operationId"] == entry.operation))
           end)
  end

  test "CLI contract documents every REST method and path", %{document: document} do
    contract_routes =
      for {path, item} <- document["paths"],
          {method, operation} <- item,
          method in ["get", "post", "put", "delete", "patch"],
          operation["x-cli-available"] != false,
          do: {method, "/v1" <> path}

    cli_routes =
      @cli_contract
      |> File.read!()
      |> String.split("\n")
      |> Enum.flat_map(fn line ->
        case Regex.run(~r/^\| `[^`]+` \| (GET|POST|PUT|DELETE|PATCH) `(\/v1\/[^`]+)` \|/, line) do
          [_, method, path] -> [{String.downcase(method), path}]
          _ -> []
        end
      end)

    assert Enum.sort(Enum.uniq(cli_routes)) == Enum.sort(contract_routes)
    assert length(cli_routes) == length(contract_routes) + 5
  end

  test "peer resources separate configuration and status", %{
    document: document
  } do
    for path <- ["/peers/status/{peer_id}", "/peers/configuration"] do
      refute Map.has_key?(document["paths"], path)
    end

    assert Map.has_key?(document["paths"]["/peers"], "post")
    assert Map.has_key?(document["paths"]["/peers/{peer_id}"], "patch")
    assert Map.has_key?(document["paths"]["/peers/{peer_id}/status"], "patch")

    refute Map.has_key?(
             document["paths"]["/peers/{peer_id}/status"]["get"]["responses"]["200"],
             "headers"
           )

    for {path, schema} <- [
          {"/peers", "PeerConfigurationPage"},
          {"/peers/status", "PeerPage"},
          {"/peers/{peer_id}/status", "PeerStatus"}
        ] do
      assert get_in(document, [
               "paths",
               path,
               "get",
               "responses",
               "200",
               "content",
               "application/json",
               "schema",
               "$ref"
             ]) == "#/components/schemas/" <> schema
    end
  end

  test "backup routes and identifier schemas match the scoped native API", %{document: document} do
    paths = document["paths"]
    assert paths["/backups"]["get"]["operationId"] == "listBackups"
    assert paths["/backups"]["post"]["operationId"] == "createBackup"
    assert paths["/backups/{backup_id}"]["get"]["operationId"] == "getBackup"
    assert paths["/backups/{backup_id}/restore"]["post"]["operationId"] == "restoreBackup"
    assert paths["/backups"]["get"]["x-required-role"] == "viewer"
    assert paths["/backups"]["post"]["x-required-role"] == "administrator"
    assert paths["/backups/{backup_id}/restore"]["post"]["x-audit-required"]

    for path <- ["/backups/{backup_id}", "/backups/{backup_id}/restore"] do
      assert hd(paths[path]["parameters"])["schema"] == %{
               "type" => "string",
               "minLength" => 32,
               "maxLength" => 32,
               "pattern" => "^[0-9a-f]{32}$",
               "x-max-bytes" => 32
             }
    end

    backup = document["components"]["schemas"]["Backup"]
    assert backup["required"] == ~w(backup_id created_at configuration_version verified)

    assert document["components"]["schemas"]["BackupPage"]["properties"]["next_cursor"][
             "maxLength"
           ] == 32
  end

  test "supported successes are typed and absent providers cannot promise success", %{
    document: document
  } do
    for operation <- operations(document) do
      assert operation["x-required-role"] in ["viewer", "operator", "administrator"]
      assert is_boolean(operation["x-audit-required"])
      refute operation["security"] == []

      if request_body = operation["requestBody"] do
        request_body =
          if reference = request_body["$ref"] do
            resolve_reference(document, reference)
          else
            request_body
          end

        media =
          if operation["operationId"] in ~w(patchConfiguration patchPeerConfiguration patchGlobalConfiguration setPeerAdministrativeState updateScreeningPartner updateScreeningRole patchTopologyHidingSettings patchTopologyHidingPeer patchBackendBinding),
            do: "application/merge-patch+json",
            else: "application/json"

        assert is_map(request_body["content"][media]["schema"])
      end

      successes =
        Enum.filter(operation["responses"], fn {status, _} -> String.starts_with?(status, "2") end)

      if operation["x-provider-state"] == "unavailable" do
        assert successes == []
        assert operation["responses"]["503"]
      else
        refute successes == []

        for {_, response} <- successes do
          if operation["operationId"] == "getMetrics" do
            assert response["content"]["text/plain"]["schema"]["type"] == "string"
          else
            assert response["content"]["application/json"]["schema"]["$ref"]
          end
        end
      end

      assert operation["responses"]["401"]
      assert operation["responses"]["403"]
      assert operation["responses"]["default"]

      errors =
        Enum.filter(operation["responses"], fn {status, _} ->
          status == "default" or String.starts_with?(status, ["4", "5"])
        end)

      assert errors != []

      for {_, response} <- errors do
        response =
          if reference = response["$ref"] do
            resolve_reference(document, reference)
          else
            response
          end

        assert response["content"]["application/problem+json"]["schema"]["$ref"] ==
                 "#/components/schemas/Problem"
      end
    end
  end

  test "F17 scrape and capture operations describe their successful provider schemas", %{
    document: document
  } do
    assert document["paths"]["/metrics"]["get"]["x-required-role"] == "viewer"
    refute document["paths"]["/metrics"]["get"]["x-audit-required"]
    assert document["paths"]["/metrics"]["get"]["responses"]["200"]["content"]["text/plain"]

    start = document["paths"]["/captures"]["post"]

    assert start["responses"]["201"]["content"]["application/json"]["schema"]["$ref"] ==
             "#/components/schemas/CaptureStarted"

    assert start["requestBody"]["content"]["application/json"]["schema"]["$ref"] ==
             "#/components/schemas/CaptureRequest"

    assert start["x-audit-required"]

    stop = document["paths"]["/captures/{capture_id}"]["delete"]

    assert stop["responses"]["200"]["content"]["application/json"]["schema"]["$ref"] ==
             "#/components/schemas/CaptureStopped"

    assert hd(document["paths"]["/captures/{capture_id}"]["parameters"])["schema"]["pattern"] ==
             "^[0-9a-f]{32}$"
  end

  test "all local references resolve, including request and error schemas", %{document: document} do
    verify_references(document, document)
  end

  test "alarm history models native transitions and incomplete-history metadata", %{
    document: document
  } do
    history_contract =
      @canonical
      |> File.read!()
      |> String.split(~s("/alarms/history":), parts: 2)
      |> List.last()
      |> String.split(~s("/alarms/{alarm_id}/acknowledge":), parts: 2)
      |> hd()

    assert length(Regex.scan(~r/^\s*"parameters":/m, history_contract)) == 1

    operation = document["paths"]["/alarms/history"]["get"]

    assert operation["responses"]["200"]["content"]["application/json"]["schema"]["$ref"] ==
             "#/components/schemas/AlarmHistoryPage"

    parameters = operation["parameters"]

    assert Enum.map(parameters, & &1["$ref"]) == [
             "#/components/parameters/HistoryFrom",
             "#/components/parameters/HistoryUntil",
             "#/components/parameters/Limit",
             "#/components/parameters/Cursor"
           ]

    parameter_schemas = document["components"]["parameters"]
    refute parameter_schemas["HistoryFrom"]["required"]

    assert Enum.any?(
             parameter_schemas["HistoryFrom"]["schema"]["oneOf"],
             &(&1["type"] == "integer")
           )

    assert Enum.any?(
             parameter_schemas["HistoryFrom"]["schema"]["oneOf"],
             &(&1["format"] == "date-time")
           )

    assert parameter_schemas["HistoryFrom"]["description"] =~
             "RFC 3339"

    refute parameter_schemas["HistoryUntil"]["required"]

    assert Enum.any?(
             parameter_schemas["HistoryUntil"]["schema"]["oneOf"],
             &(&1["type"] == "integer")
           )

    assert parameter_schemas["HistoryUntil"]["description"] =~ "must be greater than from"

    schemas = document["components"]["schemas"]
    page = schemas["AlarmHistoryPage"]

    assert page["required"] ==
             ~w(items next_cursor history_incomplete gaps gaps_truncated)

    record = schemas["AlarmHistoryRecord"]

    assert record["properties"]["transition"]["enum"] ==
             ~w(raised changed cleared acknowledged)

    refute Map.has_key?(record["properties"], "acknowledged")
    refute Map.has_key?(record["properties"], "acknowledged_by")
    assert schemas["AlarmHistoryAlarm"]["properties"]["cleared_at"]["type"] == ["string", "null"]
    assert schemas["AlarmHistoryGap"]["required"] == ~w(from_sequence until_sequence)
  end

  test "every advertised operation survives the shared audit envelope allowlist", %{
    document: document
  } do
    for operation <- operations(document) do
      id = operation["operationId"]
      event = :necto_core_log.event("audit.intent", %{operation: id})
      assert event.details.operation == id
    end
  end

  defp operations(document) do
    for {_, path} <- document["paths"],
        {method, operation} <- path,
        method in ["get", "put", "post", "delete", "patch"],
        do: operation
  end

  defp route_method(document, operation_id) do
    Enum.find_value(document["paths"], fn {_path, item} ->
      Enum.find_value(item, fn {method, operation} ->
        if method in ["get", "post", "put", "delete", "patch"] and
             operation["operationId"] == operation_id,
           do: method
      end)
    end)
  end

  defp verify_references(value, document) when is_map(value) do
    if reference = value["$ref"] do
      assert String.starts_with?(reference, "#/")
      resolve_reference(document, reference)
    end

    Enum.each(value, fn {_, nested} -> verify_references(nested, document) end)
  end

  defp verify_references(value, document) when is_list(value) do
    Enum.each(value, &verify_references(&1, document))
  end

  defp verify_references(_, _), do: :ok

  defp resolve_reference(document, reference) do
    reference
    |> String.trim_leading("#/")
    |> String.split("/")
    |> Enum.reduce(document, fn key, current -> Map.fetch!(current, key) end)
  end
end
