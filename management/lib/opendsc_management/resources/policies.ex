defmodule OpenDSC.Management.Resources.Policies do
  @moduledoc """
  F12 screening configuration and explicit unavailable F14 topology operations.

  This adapter implements no screening or topology-hiding algorithms.

  ## Configuration

  Uses trusted router options and endpoint bounds; reads no environment.
  """
  alias OpenDSC.Management.Resources.Configuration

  @doc "Read canonical screening partners and application roles through F10."
  def show_screening(conn, options \\ []),
    do: Configuration.show(conn, "getScreeningPolicies", :screening, options)

  @doc "Replace screening configuration through native validation and atomic publication."
  def replace_screening(conn, options \\ []),
    do: Configuration.replace(conn, "replaceScreeningPolicies", :screening, options)

  @doc "Report absent F14 policy support without inventing a schema or provider."
  def show_topology(conn, options \\ []),
    do: Configuration.unsupported(conn, "getTopologyHidingPolicies", options)

  @doc "Authorize and audit an unavailable F14 change without invoking a substitute engine."
  def replace_topology(conn, options \\ []),
    do: Configuration.unsupported(conn, "replaceTopologyHidingPolicies", options)
end
