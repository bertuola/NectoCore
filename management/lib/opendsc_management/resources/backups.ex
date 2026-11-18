defmodule OpenDSC.Management.Resources.Backups do
  @moduledoc """
  Bounded REST adapters for authenticated, identifier-scoped F11 backups.

  Artifacts and encryption credentials remain in the core's configured
  protected directory. The adapter accepts only bounded page arguments and
  backup identifiers; all privileged effects use the shared audited boundary.

  ## Configuration

  Uses trusted page/deadline limits and router provider options. It reads no
  environment or filesystem paths.
  """

  alias OpenDSC.Management.{Core, Input, Router}

  @backup_id ~r/\A[0-9a-f]{32}\z/

  @doc "List a bounded page of authenticated backup metadata."
  def list(conn, options \\ []) do
    settings = Map.get(conn.private, :management_settings, [])
    page = Input.page(conn.query_string, Keyword.take(settings, [:page_size, :page_max_size]))
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "listBackups",
      fn _, _, _ ->
        with {:ok, page} <- page,
             result <- Core.backups(page, provider) do
          page_result(result, page.limit)
        end
      end,
      fn {:ok, result}, _ -> result end,
      options
    )
  end

  @doc "Read authenticated metadata for one backup identifier."
  def show(conn, backup_id, options \\ []) do
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "getBackup",
      fn _, _, _ ->
        with :ok <- no_query(conn.query_string),
             :ok <- valid_id(backup_id),
             {:ok, metadata} <- Core.backup_metadata(backup_id, provider) do
          project_metadata(metadata, backup_id)
        end
      end,
      fn {:ok, metadata}, _ -> metadata end,
      options
    )
  end

  @doc "Create an encrypted online backup through the audited administrator operation."
  def create(conn, options \\ []) do
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.operation(
      conn,
      "createBackup",
      fn _, _ ->
        with {:ok, result} <- Core.create_backup(provider),
             {:ok, backup} <- created_backup(result) do
          {:ok, backup}
        end
      end,
      fn {:ok, backup}, operation_id -> %{operation_id: operation_id, backup: backup} end,
      Keyword.merge(options, status: 201)
    )
  end

  @doc "Request an audited identifier-scoped F11 restore with the required F10 precondition."
  def restore(conn, backup_id, options \\ []) do
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "restoreBackup",
      fn _, expected, _ ->
        with :ok <- no_query(conn.query_string),
             :ok <- valid_id(backup_id),
             {:ok, result} <- Core.restore_backup(backup_id, expected, provider) do
          restored_backup(result, backup_id)
        end
      end,
      fn {:ok, result}, operation_id -> Map.put(result, :operation_id, operation_id) end,
      options
    )
  end

  defp page_result({:error, _} = failure, _limit), do: failure

  defp page_result({:ok, %{items: items, next_cursor: cursor}}, limit)
       when is_list(items) and length(items) <= limit do
    with {:ok, projected} <- project_all(items, &backup/1),
         :ok <- valid_cursor(cursor, projected) do
      {:ok, %{items: projected, next_cursor: cursor}}
    end
  end

  defp page_result(_, _), do: {:error, :invalid_response}

  defp project_metadata(
         %{
           backup_id: id,
           created_at: created_at,
           configuration_version: version,
           verified: true
         },
         id
       ) do
    with {:ok, view} <-
           backup(%{
             backup_id: id,
             created_at: created_at,
             configuration_version: version,
             verified: true
           }) do
      {:ok, view}
    end
  end

  defp project_metadata(_, _), do: {:error, :invalid_response}

  defp backup(%{
         backup_id: id,
         created_at: created_at,
         configuration_version: version,
         verified: true
       })
       when is_binary(created_at) and is_integer(version) and version > 0 do
    with :ok <- valid_id(id),
         {:ok, datetime, 0} <- DateTime.from_iso8601(created_at) do
      {:ok,
       %{
         backup_id: id,
         created_at: DateTime.to_iso8601(datetime),
         configuration_version: version,
         verified: true
       }}
    else
      _ -> {:error, :invalid_response}
    end
  end

  defp backup(_), do: {:error, :invalid_response}

  defp created_backup(%{
         backup_id: id,
         created_at: created_at,
         generation: version
       }) do
    backup(%{
      backup_id: id,
      created_at: created_at,
      configuration_version: version,
      verified: true
    })
  end

  defp created_backup(_), do: {:error, :invalid_response}

  defp restored_backup(%{backup_id: id}, id),
    do: {:ok, %{backup_id: id, outcome: "completed", restart_required: true}}

  defp restored_backup(_, _), do: {:error, :invalid_response}

  defp project_all(items, projector) do
    Enum.reduce_while(items, {:ok, []}, fn item, {:ok, acc} ->
      case projector.(item) do
        {:ok, projected} -> {:cont, {:ok, [projected | acc]}}
        {:error, _} = failure -> {:halt, failure}
      end
    end)
    |> case do
      {:ok, projected} -> {:ok, Enum.reverse(projected)}
      failure -> failure
    end
  end

  defp valid_cursor(nil, _items), do: :ok

  defp valid_cursor(cursor, items) do
    if valid_id(cursor) == :ok and items != [] and
         Map.fetch!(List.last(items), :backup_id) == cursor,
       do: :ok,
       else: {:error, :invalid_response}
  end

  defp valid_id(value) when is_binary(value) do
    if Regex.match?(@backup_id, value), do: :ok, else: {:error, :invalid_request}
  end

  defp valid_id(_), do: {:error, :invalid_request}
  defp no_query(""), do: :ok
  defp no_query(_), do: {:error, :invalid_request}
end
