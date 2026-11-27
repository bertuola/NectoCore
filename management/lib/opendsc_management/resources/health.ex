defmodule OpenDSC.Management.Resources.Health do
  @moduledoc """
  Viewer-authorized projections of core liveness and readiness, never peer probes.

  A successful status query returns the native state even when readiness is
  withdrawn. An unavailable lifecycle owner remains an explicit failure, not
  a synthesized alive/dead snapshot. Management listener readiness is separate.

  ## Configuration

  Uses the trusted router deadline. Reads no environment or remote-peer state.
  """
  alias OpenDSC.Management.{Core, Router}

  @doc "Read native liveness through the shared viewer operation boundary."
  def live(conn, options \\ []), do: show(conn, "getLiveness", options)

  @doc "Read native readiness through the shared viewer operation boundary."
  def ready(conn, options \\ []), do: show(conn, "getReadiness", options)

  defp show(conn, operation, options) do
    query = conn.query_string
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      operation,
      fn _, _, _ ->
        if query == "", do: view(Core.status(provider)), else: {:error, :invalid_request}
      end,
      fn {:ok, status}, _ -> status end,
      options
    )
  end

  defp view(
         {:ok, %{liveness: :alive, readiness: readiness, phase: phase, reasons: reasons} = state}
       )
       when readiness in [:ready, :not_ready] and
              phase in [:starting, :ready, :stopping, :stopped] and is_list(reasons) do
    if length(reasons) <= 3 and
         Enum.all?(
           reasons,
           &(&1 in [:startup_in_progress, :shutting_down, :startup_failed, :doic_not_ready])
         ),
       do: {:ok, Map.take(state, [:liveness, :readiness, :phase, :reasons])},
       else: {:error, :invalid_response}
  end

  defp view({:error, _} = failure), do: failure
  defp view(_), do: {:error, :invalid_response}
end
