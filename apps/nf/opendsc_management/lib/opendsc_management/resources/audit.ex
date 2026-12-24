defmodule OpenDSC.Management.Resources.Audit do
  @moduledoc """
  Administrator-only bounded history of the dedicated native audit stream.

  The read is itself admitted and synchronized once. The public native query
  does not recursively call audit admission. Native cursor, integrity and
  retention failures remain explicit; no empty-page fallback is supplied.

  ## Configuration

  Uses trusted endpoint page/deadline limits and router provider options.
  Reads no environment, files or journal processes directly.
  """
  alias OpenDSC.Management.{Core, Input, Operations, Router}

  @fields ~w(event_id operation_id timestamp actor_id role operation configuration_version stage result)a

  @doc "Read one allowlisted journal page after administrator authorization and audit admission."
  def list(conn, options \\ []) do
    settings = Map.get(conn.private, :management_settings, [])
    page = Input.page(conn.query_string, Keyword.take(settings, [:page_size, :page_max_size]))
    provider = Keyword.get(options, :provider, Core.Erlang)

    timeout =
      min(
        Keyword.get(options, :timeout_ms, 300_000),
        Keyword.get(settings, :core_timeout_ms, 5000)
      )

    Router.request(
      conn,
      "listAuditHistory",
      fn _, _, _ ->
        with {:ok, page} <- page do
          query =
            if is_nil(page.cursor),
              do: %{limit: page.limit},
              else: %{limit: page.limit, cursor: page.cursor}

          view(Core.audit_history(Map.put(query, :timeout, timeout), provider), page.limit)
        end
      end,
      fn {:ok, page}, _ -> page end,
      options
    )
  end

  defp view({:ok, %{items: items, next_cursor: cursor}}, limit) when is_list(items) do
    if length(items) <= limit and valid_cursor?(cursor) and Enum.all?(items, &valid_event?/1),
      do: {:ok, %{items: Enum.map(items, &Map.take(&1, @fields)), next_cursor: cursor}},
      else: {:error, :invalid_response}
  end

  defp view({:error, _} = failure, _), do: failure
  defp view(_, _), do: {:error, :invalid_response}

  defp valid_cursor?(cursor) when cursor in [nil, :null], do: true

  defp valid_cursor?(cursor) when is_binary(cursor) and byte_size(cursor) in 1..4096,
    do: Enum.all?(:binary.bin_to_list(cursor), &(&1 in 32..126))

  defp valid_cursor?(_), do: false

  defp valid_event?(%{
         event_id: id,
         operation_id: operation_id,
         timestamp: timestamp,
         actor_id: actor,
         role: role,
         operation: operation,
         configuration_version: version,
         stage: stage,
         result: result
       }) do
    Input.identifier(id) == {:ok, id} and Input.identifier(operation_id) == {:ok, operation_id} and
      valid_time?(timestamp) and (actor == :null or Input.identifier(actor) == {:ok, actor}) and
      role in ["viewer", "operator", "administrator", :null] and
      (operation == "unknown_operation" or match?({:ok, _}, Operations.policy(operation))) and
      (version == :null or (is_integer(version) and version > 0)) and
      stage in ["intent", "outcome", "reconciliation"] and
      result in ["success", "failed", "denied", "uncertain", "pending"]
  end

  defp valid_event?(_), do: false

  defp valid_time?(value) when is_binary(value) and byte_size(value) <= 64,
    do: match?({:ok, _, _}, DateTime.from_iso8601(value))

  defp valid_time?(_), do: false
end
