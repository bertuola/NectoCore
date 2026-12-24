defmodule OpenDSC.Management.Resources.Keys do
  @moduledoc """
  Administrator-only, audited F14 capability boundary without key material.

  No public F14 key API exists in this build. Both operations fail explicitly
  after authentication, authorization, preconditions and audit admission; no
  key store, guessed metadata schema or rotation algorithm is implemented.
  """
  alias OpenDSC.Management.Resources.Configuration

  @doc "Require administrator audit admission; absent key metadata stays unavailable."
  def list(conn, options \\ []), do: Configuration.unsupported(conn, "listKeyMetadata", options)

  @doc "Require current version and administrator auditing; never synthesize rotation."
  def rotate(conn, options \\ []), do: Configuration.unsupported(conn, "rotateKey", options)
end
