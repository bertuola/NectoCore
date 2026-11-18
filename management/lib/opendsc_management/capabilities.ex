defmodule OpenDSC.Management.Capabilities do
  @moduledoc """
  Explicit registry of reviewed management capabilities without public providers.

  F14 topology/key and F17 capture APIs are absent in this build. Module
  presence or a guessed function name is not capability discovery. These fixed
  operations stay unavailable until their owner publishes reviewed APIs and
  request/result schemas. No capture identity, ownership, expiry, key metadata
  or successful result is synthesized here.
  """
  @unavailable ~w(getTopologyHidingPolicies replaceTopologyHidingPolicies
                   startCapture stopCapture listKeyMetadata rotateKey)

  @doc "Resolve a fixed reviewed operation; absent public providers fail explicitly."
  def provider(operation) when operation in @unavailable, do: {:error, :unsupported}
end
