defmodule OpenDSC.Management.Resources.Routes do
  @moduledoc """
  Routing-table REST adapter over the single F10 configuration authority.

  ## Configuration

  Uses trusted router options and endpoint bounds; reads no environment.
  """
  alias OpenDSC.Management.Resources.Configuration

  @doc "Read routing fields with the exact source version in a strong ETag."
  def show(conn, options \\ []), do: Configuration.show(conn, "getRoutes", :routes, options)

  @doc "Replace routing fields with native version, validation and compensation semantics."
  def replace(conn, options \\ []),
    do: Configuration.replace(conn, "replaceRoutes", :routes, options)
end
