defmodule OpenDSC.Management.Resources.Policies do
  @moduledoc """
  F14 topology-hiding policy configuration.

  Policy writes use the shared audited F10 configuration manager; this adapter
  implements no topology-hiding algorithms.

  ## Configuration

  Uses trusted router options and endpoint bounds; reads no environment.
  """
  alias OpenDSC.Management.Resources.Configuration

  @doc "Read F14 topology-hiding policy from the version-bound F10 configuration."
  def show_topology(conn, options \\ []),
    do: Configuration.show(conn, "getTopologyHidingPolicies", :topology, options)

  @doc "Replace F14 topology-hiding policy through native validation and atomic publication."
  def replace_topology(conn, options \\ []),
    do: Configuration.replace(conn, "replaceTopologyHidingPolicies", :topology, options)
end
