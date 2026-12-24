defmodule OpenDSC.Management.Problem do
  @moduledoc """
  Fixed, payload-free RFC 9457 error responses for management operations.

  Responses never reflect request paths, credentials, exceptions or core
  payloads. Unknown failures are reported as internal errors and produce a
  bounded event through the shared core logger, not an Elixir Logger backend.
  A problem response halts dispatch and must never be treated as cancellation
  of a timed-out core operation.
  """

  import Plug.Conn

  alias OpenDSC.Management.{Core, Input, Output}

  @problems %{
    invalid_request:
      {400, "invalid_input", "Invalid request",
       "The request does not match the operation contract."},
    invalid_json:
      {400, "invalid_input", "Invalid JSON", "A valid UTF-8 JSON object is required."},
    json_too_deep:
      {400, "invalid_input", "JSON nesting limit exceeded",
       "The JSON nesting limit was exceeded."},
    unauthenticated:
      {401, "authentication_failed", "Authentication required",
       "A valid bearer credential is required."},
    forbidden:
      {403, "authorization_denied", "Operation forbidden",
       "The current identity cannot perform this operation."},
    not_found: {404, "not_found", "Resource not found", "The requested resource was not found."},
    request_timeout:
      {408, "invalid_input", "Request timed out", "The request body deadline expired."},
    conflict:
      {409, "operation_failed", "Operation conflict",
       "The operation conflicts with current state."},
    rolled_back:
      {409, "operation_failed", "Change rolled back",
       "The core compensated the failed change; the previous configuration remains active."},
    restart_required:
      {409, "restart_required", "Restart required",
       "The validated cold change requires a restart and was not applied."},
    incompatible_state:
      {409, "incompatible_state", "Incompatible state",
       "The operation is not supported in the current lifecycle state."},
    stale_version:
      {412, "stale_configuration_version", "Stale configuration version",
       "Read the current version before retrying."},
    request_too_large:
      {413, "body_too_large", "Request too large",
       "The request exceeds the configured byte limit."},
    unsupported_media_type:
      {415, "invalid_input", "Unsupported media type",
       "An uncompressed body with the operation's required JSON media type is required."},
    invalid_candidate:
      {422, "invalid_input", "Invalid configuration",
       "The core rejected the configuration candidate."},
    invalid_backup:
      {422, "invalid_backup", "Invalid backup",
       "The backup artifact failed authentication or validation."},
    precondition_required:
      {428, "precondition_required", "Configuration version required",
       "A strong If-Match precondition is required."},
    response_too_large:
      {502, "result_too_large", "Result too large",
       "The core result exceeds the response byte limit."},
    response_too_deep:
      {502, "result_too_large", "Result nesting limit exceeded",
       "The core result exceeds the response nesting limit."},
    unavailable:
      {503, "core_unavailable", "Service unavailable", "A required core service is unavailable."},
    unsupported:
      {503, "unsupported_capability", "Capability unavailable",
       "The required core capability is unavailable."},
    audit_failure:
      {503, "audit_unavailable", "Audit unavailable", "Durable auditing could not be confirmed."},
    audit_timeout:
      {503, "audit_unavailable", "Audit timed out", "The audit synchronization deadline expired."},
    core_timeout:
      {504, "operation_uncertain", "Core deadline expired",
       "Completion is uncertain; do not blindly retry."},
    uncertain:
      {504, "operation_uncertain", "Completion uncertain",
       "Completion is uncertain; do not blindly retry."},
    internal_error:
      {500, "operation_failed", "Internal error", "The operation failed unexpectedly."},
    management_foundation_not_ready:
      {503, "management_foundation_not_ready", "Management foundation is not ready",
       "The management security prerequisites are not ready."}
  }

  @core_aliases %{
    authentication_failed: :unauthenticated,
    authorization_denied: :forbidden,
    not_ready: :unavailable,
    not_started: :unavailable,
    unavailable: :unavailable,
    configuration_changed: :conflict,
    quota_exhausted: :conflict,
    storage_failed: :unavailable,
    unavailable_version: :not_found,
    audit_capacity: :audit_failure,
    audit_recovery_failed: :audit_failure,
    node_running: :incompatible_state,
    incompatible_state: :incompatible_state,
    invalid_backup_id: :invalid_request,
    invalid_backup_directory: :unavailable,
    backup_not_configured: :unavailable,
    too_many_backups: :unavailable,
    invalid_key_file: :unavailable,
    invalid_authentication: :invalid_backup,
    invalid_format: :invalid_backup,
    invalid_archive: :invalid_backup,
    invalid_manifest: :invalid_backup,
    invalid_backup_artifact: :invalid_backup
  }

  @doc "Send a fixed problem response with no-store caching and a Bearer challenge for HTTP 401."
  def respond(conn, reason), do: send_problem(conn, reason, %{})

  @doc """
  Report response failure after a definite successful core result.

  An audited success retains its validated operation ID and applied outcome;
  inability to deliver its representation must never imply that no effect ran.
  This function does not admit effects or resolve uncertain core results.
  """
  def after_effect(conn, reason, operation_id) do
    metadata =
      if is_nil(operation_id),
        do: %{},
        else: %{operation_id: operation_id, outcome: "applied"}

    if valid_metadata?(metadata),
      do: send_problem(conn, reason, metadata),
      else: respond(conn, :invalid_core_metadata)
  end

  @doc """
  Map a documented core error, optionally wrapped by synchronized auditing.

  Only validated operation IDs, current versions, fixed outcome flags,
  core-owned validation field/reason labels with optional indexes, and enabled
  peer IDs for a global-change conflict are projected.
  Labels must be bounded symbolic atoms from the documented F10 provider, not
  request-derived strings. Core validation payloads and private error details are never
  reflected. This function does not accept or reinterpret successful results.
  """
  def from_core(conn, reply) do
    {reason, metadata} =
      case reply do
        {:audited, {:error, failure}, id} ->
          {reason, fields} = core_error(failure)
          {reason, Map.put(fields, :operation_id, id)}

        {:error, failure} ->
          core_error(failure)

        _ ->
          {:unexpected_core_result, %{}}
      end

    if valid_metadata?(metadata),
      do: send_problem(conn, reason, metadata),
      else: respond(conn, :invalid_core_metadata)
  end

  defp core_error({:version_conflict, version}),
    do: {:stale_version, %{current_version: version, outcome: "not_applied"}}

  defp core_error({:backup_directory_unavailable, _}), do: {:unavailable, %{}}
  defp core_error({:snapshot_unavailable, _}), do: {:unavailable, %{}}
  defp core_error({:path_component_unavailable, :enoent}), do: {:not_found, %{}}
  defp core_error({:source_stat_failed, :enoent}), do: {:not_found, %{}}

  defp core_error(%{outcome: :rejected, version: version, phase: phase, reasons: reasons})
       when phase in [:validating, :preparing] and is_list(reasons) do
    fields = %{current_version: version, outcome: "not_applied"}

    case project_reasons(reasons, []) do
      {:ok, projected} ->
        fields = Map.put(fields, :reasons, projected)

        case {phase, reasons} do
          {:preparing, [%{field: :global, reason: :peers_not_disabled, enabled_peers: peers}]} ->
            if is_list(peers) and Enum.all?(peers, &(is_binary(&1) and String.valid?(&1))) do
              {:conflict, Map.put(fields, :enabled_peers, peers)}
            else
              {:invalid_response, fields}
            end

          {:validating, [%{field: :peer, reason: reason}]}
          when reason in [:duplicate_peer, :peer_not_disabled] ->
            {:conflict, fields}

          {:validating, [%{field: :peer, reason: :unknown_peer}]} ->
            {:not_found, fields}

          {:validating, [%{field: :routes, reason: :unknown_route}]} ->
            {:not_found, fields}

          {:validating, [%{field: :routes, reason: :duplicate_id}]} ->
            {:conflict, fields}

          {:validating, [%{field: field, reason: :unknown_id}]}
          when field in [:partners, :backends] ->
            {:not_found, fields}

          {:validating, [%{field: :roles, reason: :unknown_role}]} ->
            {:not_found, fields}

          {:validating, [%{field: field, reason: reason}]}
          when field in [:partners, :backends] and reason in [:duplicate_id, :duplicate_peer] ->
            {:conflict, fields}

          {:validating, [%{field: :roles, reason: :duplicate_mapping}]} ->
            {:conflict, fields}

          {:validating, [%{field: :topology_hiding, reason: :unknown_id}]} ->
            {:not_found, fields}

          {:validating, [%{field: :topology_hiding, reason: :duplicate_id}]} ->
            {:conflict, fields}

          {:preparing, [%{field: :topology_hiding, reason: :key_ring_unavailable}]} ->
            {:unavailable, fields}

          {:preparing, [%{field: :topology_hiding, reason: :command_scope_unavailable}]} ->
            {:unsupported, fields}

          {:preparing, [%{reason: cold}]}
          when cold in [:cold_backend_change, :cold_identity_change] ->
            {:restart_required, Map.put(fields, :restart_required, true)}

          _ ->
            {:invalid_candidate, fields}
        end

      {:error, reason} ->
        {reason, fields}
    end
  end

  defp core_error(%{outcome: :rolled_back, version: version}),
    do: {:rolled_back, %{current_version: version, outcome: "not_applied"}}

  defp core_error(%{outcome: :restoration_failed, version: version}),
    do: {:uncertain, %{current_version: version}}

  defp core_error(%{outcome: :uncertain} = failure),
    do: {:uncertain, Map.take(failure, [:operation_id])}

  defp core_error(%{reason: reason} = failure) do
    {kind, fields} = core_error(reason)
    {kind, Map.merge(fields, Map.take(failure, [:operation_id]))}
  end

  defp core_error(reason), do: {Map.get(@core_aliases, reason, reason), %{}}

  defp project_reasons([], acc), do: {:ok, Enum.reverse(acc)}

  defp project_reasons([reason | rest], acc) do
    with {:ok, projected} <- project_reason(reason) do
      project_reasons(rest, [projected | acc])
    end
  end

  defp project_reasons(_, _), do: {:error, :invalid_response}

  defp project_reason(%{field: field, reason: code} = record) do
    with {:ok, field} <- diagnostic_label(field),
         {:ok, code} <- diagnostic_label(code) do
      projected = %{field: field, reason: code}

      case Map.fetch(record, :index) do
        :error ->
          {:ok, projected}

        {:ok, index} when is_integer(index) and index >= 0 ->
          {:ok, Map.put(projected, :index, index)}

        _ ->
          {:error, :invalid_response}
      end
    end
  end

  defp project_reason(_), do: {:error, :invalid_response}

  defp diagnostic_label(value) when is_atom(value) and value not in [nil, true, false, :null] do
    label = Atom.to_string(value)

    if byte_size(label) <= 128 and Regex.match?(~r/\A[a-z][a-z0-9_]*\z/, label),
      do: {:ok, label},
      else: {:error, :invalid_response}
  end

  defp diagnostic_label(_), do: {:error, :invalid_response}

  defp valid_metadata?(metadata) do
    Enum.all?(metadata, fn
      {:operation_id, id} -> match?({:ok, ^id}, Input.identifier(id))
      {:current_version, version} -> is_integer(version) and version > 0
      {:outcome, outcome} -> outcome in ["not_applied", "applied"]
      {:restart_required, value} -> is_boolean(value)
      {:reasons, values} -> is_list(values)
      {:enabled_peers, values} -> is_list(values)
    end)
  end

  defp send_problem(conn, reason, metadata) do
    {kind, {status, code, title, detail}} =
      case Map.fetch(@problems, reason) do
        {:ok, problem} ->
          {reason, problem}

        :error ->
          report_core_failure(metadata)

          {:internal_error, Map.fetch!(@problems, :internal_error)}
      end

    document = %{
      type: "urn:opendsc:problem:" <> (kind |> Atom.to_string() |> String.replace("_", "-")),
      title: title,
      status: status,
      detail: detail,
      code: code
    }

    document = Map.merge(document, metadata)

    document =
      if kind in [:core_timeout, :uncertain],
        do: Map.put(document, :outcome, "uncertain"),
        else: document

    case Output.encode(document) do
      {:ok, body} ->
        send_document(conn, status, body)

      {:error, failure} ->
        report_core_failure(metadata)
        minimal = Map.take(document, [:operation_id, :outcome, :restart_required])
        reason = if minimal[:outcome] == "uncertain", do: :uncertain, else: failure
        send_problem(conn, reason, minimal)
    end
  end

  defp report_core_failure(metadata) do
    fields = %{
      actor_id: :null,
      actor_role: :null,
      operation: :unknown_operation,
      result: :failed,
      version: :null,
      reason: :core_failure
    }

    Core.emit_event("management.request", Map.merge(fields, Map.take(metadata, [:operation_id])))
  end

  defp send_document(conn, status, body) do
    conn =
      conn
      |> put_resp_content_type("application/problem+json")
      |> put_resp_header("cache-control", "no-store")

    conn =
      if status == 401,
        do: put_resp_header(conn, "www-authenticate", ~s(Bearer realm="opendsc")),
        else: conn

    conn |> send_resp(status, body) |> halt()
  end
end
