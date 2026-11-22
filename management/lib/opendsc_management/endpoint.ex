defmodule OpenDSC.Management.Endpoint do
  @moduledoc """
  Installs only validated public adapter limits before calling the router.

  This Plug receives server-owned cold settings, never request-selected
  providers or identities. TLS paths and other bootstrap details do not enter
  request context. Only implemented resource routes are dispatched.

  ## Configuration

  Receives the validated cold limits from `Bootstrap`; reads no environment.
  """
  @behaviour Plug

  @limits [
    :scheme,
    :auth,
    :request_max_bytes,
    :response_max_bytes,
    :json_max_depth,
    :identifier_max_bytes,
    :page_size,
    :page_max_size,
    :core_timeout_ms
  ]

  @doc "Retain only the listener scheme, authentication mode and public limits, not TLS paths or provider context."
  @impl true
  def init(settings), do: Keyword.take(settings, @limits)

  @doc "Attach immutable cold limits and invoke the authenticated router."
  @impl true
  def call(conn, settings) do
    conn
    |> Plug.Conn.put_private(:management_settings, settings)
    |> OpenDSC.Management.Router.call([])
  end
end
