defmodule OpenDSC.Management.Capabilities do
  @moduledoc """
  Explicit registry of reviewed management capabilities without public providers.

  F14 topology/key APIs remain absent in this build. Module presence or a
  guessed function name is not capability discovery. These fixed operations
  stay unavailable until their owner publishes reviewed APIs and request/result
  schemas.
  """
  @unavailable ~w(getTopologyHidingPolicies replaceTopologyHidingPolicies listKeyMetadata rotateKey)

  @doc "Resolve a fixed reviewed operation; absent public providers fail explicitly."
  def provider(operation) when operation in @unavailable, do: {:error, :unsupported}
end
