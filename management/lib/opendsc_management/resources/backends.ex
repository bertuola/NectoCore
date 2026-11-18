defmodule OpenDSC.Management.Resources.Backends do
  @moduledoc """
  F13 backend-binding REST adapter using F10's native change classification.

  Cold changes remain restart-required rejections, not claimed runtime updates.

  ## Configuration

  Uses trusted router options and endpoint bounds; reads no environment.
  """
  alias OpenDSC.Management.Resources.Configuration

  @doc "Read canonical backend bindings with a version ETag."
  def show(conn, options \\ []),
    do: Configuration.show(conn, "getBackendBindings", :backends, options)

  @doc "Submit bindings to F10 without overriding cold or hosted-identity constraints."
  def replace(conn, options \\ []),
    do: Configuration.replace(conn, "replaceBackendBindings", :backends, options)
end
