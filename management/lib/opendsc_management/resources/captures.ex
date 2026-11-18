defmodule OpenDSC.Management.Resources.Captures do
  @moduledoc """
  Role-checked, audited unavailable F17 operations, not a capture engine.

  There is no accepted capture request/success schema before F17 supplies one.
  Without authoritative provider ownership, operator stop fails closed; no
  request field or path identifier establishes ownership. Administrator stop
  and authorized start report the absent capability explicitly.
  """
  alias OpenDSC.Management.Resources.Configuration

  @doc "Admit only the reviewed start operation; never fabricate a capture."
  def start(conn, options \\ []), do: Configuration.unsupported(conn, "startCapture", options)

  @doc "Require authoritative stop authorization before reporting the unavailable provider."
  def stop(conn, _id, options \\ []), do: Configuration.unsupported(conn, "stopCapture", options)
end
