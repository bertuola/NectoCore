defmodule OpenDSC.Management.Pagination do
  @moduledoc """
  Bounded, version-bound JSON continuations shared by management collections.

  Cursors contain only version and offset and are not authorization grants.
  Callers authenticate each page and supply one consistent native source version.

  ## Configuration

  Reads no environment. Parameters honor the endpoint page-size limits.
  Cursor JSON is bounded to 4096 bytes and two containers before decoding.
  """
  alias OpenDSC.Management.Input

  @doc "Validate query and cursor framing before fetching native collection state."
  def parameters(query, settings \\ []) do
    with {:ok, page} <- Input.page(query, Keyword.take(settings, [:page_size, :page_max_size])),
         {:ok, cursor} <- decode_cursor(page.cursor) do
      {:ok, %{page | cursor: cursor}}
    end
  end

  @doc "Slice a consistent collection; reject stale or out-of-range continuations explicitly."
  def page(items, version, %{limit: limit, cursor: cursor}) do
    with {:ok, offset} <- offset(cursor, version),
         true <- offset == 0 or offset < length(items) do
      selected = Enum.slice(items, offset, limit)
      next = offset + length(selected)

      cursor =
        if next < length(items),
          do: Base.url_encode64(JSON.encode!(%{version: version, offset: next}), padding: false),
          else: nil

      {:ok, %{version: version, items: selected, next_cursor: cursor}}
    else
      false -> {:error, :invalid_request}
      {:error, _} = failure -> failure
    end
  end

  defp offset(nil, _), do: {:ok, 0}
  defp offset(%{"version" => version, "offset" => offset}, version), do: {:ok, offset}
  defp offset(_, version), do: {:error, {:version_conflict, version}}
  defp decode_cursor(nil), do: {:ok, nil}

  defp decode_cursor(cursor) do
    with {:ok, bytes} <- Base.url_decode64(cursor, padding: false),
         {:ok, %{"version" => version, "offset" => offset} = value} <-
           Input.json(bytes, request_max_bytes: 4096, json_max_depth: 2),
         true <-
           map_size(value) == 2 and is_integer(version) and version > 0 and
             is_integer(offset) and offset > 0 do
      {:ok, value}
    else
      _ -> {:error, :invalid_request}
    end
  end
end
