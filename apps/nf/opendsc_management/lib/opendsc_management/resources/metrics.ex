defmodule OpenDSC.Management.Resources.Metrics do
  @moduledoc """
  Viewer-authenticated Prometheus scrape over current core snapshots.

  The response is plaintext exposition, never JSON, and all required snapshot
  failures remain explicit.
  """

  alias OpenDSC.Management.{Core, Router}
  alias OpenDSC.Management.Observability.Metrics, as: MetricsProvider

  @doc "Serve the bounded Prometheus exposition through the fixed viewer operation."
  def scrape(conn, options \\ []) do
    settings = Map.get(conn.private, :management_settings, [])
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.text_operation(
      conn,
      "getMetrics",
      fn -> MetricsProvider.scrape(provider) end,
      timeout_ms: Keyword.get(settings, :core_timeout_ms, 5000),
      response_max_bytes: Keyword.get(settings, :response_max_bytes, 1_048_576),
      provider: provider
    )
  end
end
