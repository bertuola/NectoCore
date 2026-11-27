defmodule OpenDSC.Management.Resources.Alarms do
  @moduledoc """
  Bounded projections of current native alarms and durable alarm history.

  Acknowledgement resolves a public identifier against the current authoritative
  active set and submits the native key with the authenticated operator identity.
  Durable history is projected only from the core's allowlisted records; gaps and
  incompleteness are preserved.

  ## Configuration

  Uses trusted endpoint page/deadline limits and router provider options.
  Reads no environment, files or alarm-owner state directly.
  """

  alias OpenDSC.Management.{Core, Input, Router}

  @id_pattern ~r/\A[A-Za-z0-9_-]{43}\z/

  @doc "Read and page a bounded projection of current active alarms."
  def active(conn, options \\ []) do
    settings = Map.get(conn.private, :management_settings, [])
    page = Input.page(conn.query_string, Keyword.take(settings, [:page_size, :page_max_size]))
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "listActiveAlarms",
      fn _, _, _ ->
        with {:ok, page} <- page,
             result <- active_page(Core.active_alarms(provider), page) do
          result
        end
      end,
      fn {:ok, result}, _ -> result end,
      options
    )
  end

  @doc "Read bounded native transition history without hiding gaps or invalid cursors."
  def history(conn, options \\ []) do
    settings = Map.get(conn.private, :management_settings, [])
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "listAlarmHistory",
      fn _, _, _ ->
        with {:ok, query} <-
               Input.alarm_history_page(
                 conn.query_string,
                 Keyword.take(settings, [:page_size, :page_max_size])
               ),
             {:ok, native_query} <- native_query(query),
             result <- history_page(Core.alarm_history(native_query, provider), query.limit) do
          result
        end
      end,
      fn {:ok, result}, _ -> result end,
      options
    )
  end

  @doc "Acknowledge one current native alarm through the audited operator boundary."
  def acknowledge(conn, alarm_id, options \\ []) do
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "acknowledgeAlarm",
      fn actor, _, _ ->
        with true <- valid_alarm_id?(alarm_id),
             alarms when is_list(alarms) <- Core.active_alarms(provider),
             {:ok, key} <- current_key(alarms, alarm_id),
             :ok <- Core.acknowledge_alarm(key, actor.user_id, provider) do
          :ok
        else
          false -> {:error, :invalid_request}
          {:error, _} = failure -> failure
          _ -> {:error, :invalid_response}
        end
      end,
      fn :ok, operation_id -> %{outcome: "completed", operation_id: operation_id} end,
      options
    )
  end

  defp active_page({:error, _} = failure, _), do: failure

  defp active_page(alarms, %{limit: limit, cursor: cursor}) when is_list(alarms) do
    with true <- is_nil(cursor) or valid_alarm_id?(cursor),
         {:ok, projected} <- project_all(alarms, &active_alarm/1) do
      items =
        projected
        |> Enum.sort_by(& &1.alarm_id)
        |> Enum.filter(&(is_nil(cursor) or &1.alarm_id > cursor))

      selected = Enum.take(items, limit + 1)
      has_more = length(selected) > limit
      page_items = Enum.take(selected, limit)

      {:ok,
       %{
         items: page_items,
         next_cursor:
           if(has_more, do: page_items |> List.last() |> Map.fetch!(:alarm_id), else: nil)
       }}
    else
      false -> {:error, :invalid_request}
      {:error, _} = failure -> failure
    end
  end

  defp active_page(_, _), do: {:error, :invalid_response}

  defp history_page({:error, :history_evicted}, _), do: {:error, :conflict}
  defp history_page({:error, :invalid_query}, _), do: {:error, :invalid_request}
  defp history_page({:error, :history_unavailable}, _), do: {:error, :unavailable}
  defp history_page({:error, _} = failure, _), do: failure

  defp history_page(
         {:ok,
          %{
            items: records,
            next_cursor: cursor,
            history_incomplete: incomplete,
            gaps: gaps,
            gaps_truncated: truncated
          }},
         limit
       )
       when is_list(records) and is_boolean(incomplete) and is_list(gaps) and
              is_boolean(truncated) do
    with true <- length(records) <= limit and length(gaps) <= 1000,
         {:ok, items} <- project_all(records, &history_record/1),
         {:ok, next_cursor} <- encode_cursor(cursor),
         {:ok, projected_gaps} <- project_gaps(gaps) do
      {:ok,
       %{
         items: items,
         next_cursor: next_cursor,
         history_incomplete: incomplete,
         gaps: projected_gaps,
         gaps_truncated: truncated
       }}
    else
      false -> {:error, :invalid_response}
      {:error, _} = failure -> failure
    end
  end

  defp history_page(_, _), do: {:error, :invalid_response}

  defp native_query(%{cursor: cursor} = page) do
    query = Map.delete(page, :cursor)

    case decode_cursor(cursor) do
      {:ok, nil} -> {:ok, query}
      {:ok, value} -> {:ok, Map.put(query, :cursor, value)}
      {:error, _} = failure -> failure
    end
  end

  defp decode_cursor(nil), do: {:ok, nil}

  defp decode_cursor(cursor) do
    with {:ok, decoded} <- Base.url_decode64(cursor, padding: false),
         true <- valid_native_cursor?(decoded) do
      {:ok, decoded}
    else
      _ -> {:error, :invalid_request}
    end
  end

  defp encode_cursor(cursor) when cursor in [nil, :undefined], do: {:ok, nil}

  defp encode_cursor(cursor) when is_binary(cursor) do
    if valid_native_cursor?(cursor),
      do: {:ok, Base.url_encode64(cursor, padding: false)},
      else: {:error, :invalid_response}
  end

  defp encode_cursor(_), do: {:error, :invalid_response}

  defp valid_native_cursor?(
         <<1, _incarnation::binary-size(16), sequence::unsigned-big-integer-size(64),
           _criteria::binary-size(32), _mac::binary-size(32)>>
       )
       when sequence > 0,
       do: true

  defp valid_native_cursor?(
         <<2, _incarnation::binary-size(16), sequence::unsigned-big-integer-size(64),
           until::unsigned-big-integer-size(64), _criteria::binary-size(32),
           _mac::binary-size(32)>>
       )
       when sequence > 0 and until > 0,
       do: true

  defp valid_native_cursor?(_), do: false

  defp project_all(values, projector) do
    Enum.reduce_while(values, {:ok, []}, fn value, {:ok, acc} ->
      case projector.(value) do
        {:ok, projected} -> {:cont, {:ok, [projected | acc]}}
        {:error, _} = failure -> {:halt, failure}
      end
    end)
    |> case do
      {:ok, projected} -> {:ok, Enum.reverse(projected)}
      failure -> failure
    end
  end

  defp active_alarm(
         %{
           key: key,
           severity: severity,
           event_type: event_type,
           probable_cause: cause,
           specific_problem: problem,
           first_raised: raised,
           last_changed: changed,
           acknowledged: acknowledged
         } = alarm
       ) do
    with {:ok, id, type, object} <- alarm_identity(key),
         {:ok, raised_at} <- timestamp(raised),
         {:ok, changed_at} <- timestamp(changed),
         true <- is_boolean(acknowledged),
         {:ok, projected} <-
           alarm_fields(id, type, object, severity, event_type, cause, problem) do
      fields =
        Map.merge(projected, %{
          raised_at: raised_at,
          changed_at: changed_at,
          acknowledged: acknowledged
        })

      case Map.get(alarm, :operator) do
        nil ->
          {:ok, fields}

        operator when acknowledged and is_binary(operator) and byte_size(operator) in 1..128 ->
          if String.valid?(operator),
            do: {:ok, Map.put(fields, :acknowledged_by, operator)},
            else: invalid()

        _ ->
          if acknowledged, do: invalid(), else: {:ok, fields}
      end
    else
      false -> invalid()
      {:error, _} = failure -> failure
    end
  end

  defp active_alarm(_), do: invalid()

  defp history_record(%{transition: transition, alarm: alarm}) when is_map(alarm) do
    with true <- transition in [:raised, :changed, :cleared, :acknowledged],
         {:ok, id, type, object} <- alarm_identity(Map.get(alarm, :key)),
         {:ok, raised_at} <- timestamp(Map.get(alarm, :first_raised)),
         {:ok, changed_at} <- timestamp(Map.get(alarm, :last_changed)),
         {:ok, cleared_at} <- optional_timestamp(Map.get(alarm, :cleared_at)),
         {:ok, projected} <-
           alarm_fields(
             id,
             type,
             object,
             Map.get(alarm, :severity),
             Map.get(alarm, :event_type),
             Map.get(alarm, :probable_cause),
             Map.get(alarm, :specific_problem)
           ) do
      {:ok,
       %{
         transition: Atom.to_string(transition),
         alarm:
           Map.merge(projected, %{
             raised_at: raised_at,
             changed_at: changed_at,
             cleared_at: cleared_at
           })
       }}
    else
      _ -> invalid()
    end
  end

  defp history_record(_), do: invalid()

  defp alarm_fields(id, type, object, severity, event_type, cause, problem) do
    with {:ok, severity} <- atom_text(severity),
         {:ok, event_type} <- atom_text(event_type),
         {:ok, cause} <- atom_text(cause),
         true <- valid_text?(problem, 4096) do
      {:ok,
       %{
         alarm_id: id,
         alarm_type: Atom.to_string(type),
         managed_object: object,
         severity: severity,
         event_type: event_type,
         probable_cause: cause,
         specific_problem: problem
       }}
    else
      _ -> invalid()
    end
  end

  defp alarm_identity({type, {kind, value}})
       when is_atom(type) and is_atom(kind) and is_binary(value) do
    if valid_text?(value, 4096),
      do: identity(type, kind, value),
      else: invalid()
  end

  defp alarm_identity({type, {kind, node}})
       when is_atom(type) and kind == :node and is_atom(node) do
    value = Atom.to_string(node)
    identity(type, kind, value)
  end

  defp alarm_identity(_), do: invalid()

  defp identity(type, kind, value) do
    key = {type, {kind, value}}
    id = :crypto.hash(:sha256, :erlang.term_to_binary(key, [:deterministic]))

    {:ok, Base.url_encode64(id, padding: false), type, Atom.to_string(kind) <> ":" <> value}
  end

  defp current_key(alarms, id) do
    with {:ok, projected} <- project_all(alarms, &active_alarm/1) do
      case Enum.find(projected, &(&1.alarm_id == id)) do
        nil -> {:error, :not_found}
        _ -> find_native_key(alarms, id)
      end
    end
  end

  defp find_native_key(alarms, id) do
    case Enum.find(alarms, fn %{key: key} ->
           case alarm_identity(key) do
             {:ok, ^id, _, _} -> true
             _ -> false
           end
         end) do
      %{key: key} -> {:ok, key}
      nil -> {:error, :not_found}
    end
  end

  defp project_gaps(gaps) do
    project_all(gaps, fn
      %{from_sequence: from, until_sequence: until}
      when is_integer(from) and from > 0 and is_integer(until) and until >= from ->
        {:ok, %{from_sequence: from, until_sequence: until}}

      _ ->
        invalid()
    end)
  end

  defp atom_text(value) when is_atom(value), do: {:ok, Atom.to_string(value)}
  defp atom_text(_), do: :error

  defp timestamp(value) when is_integer(value) and value >= 0 do
    case DateTime.from_unix(value, :microsecond) do
      {:ok, datetime} -> {:ok, DateTime.to_iso8601(datetime)}
      {:error, _} -> invalid()
    end
  end

  defp timestamp(_), do: invalid()
  defp optional_timestamp(value) when value in [nil, :undefined], do: {:ok, nil}
  defp optional_timestamp(value), do: timestamp(value)

  defp valid_text?(value, maximum),
    do: is_binary(value) and byte_size(value) in 1..maximum and String.valid?(value)

  defp valid_alarm_id?(value),
    do: is_binary(value) and Regex.match?(@id_pattern, value)

  defp invalid, do: {:error, :invalid_response}
end
