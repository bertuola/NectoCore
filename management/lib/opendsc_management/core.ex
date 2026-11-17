defmodule OpenDSC.Management.Core do
  @moduledoc """
  Documented Erlang API boundary for the management adapter.

  Explicit provider injection is for in-process tests, never a request field.
  Results preserve core failure and lifecycle semantics without inventing state.
  Further providers must be documented core operations before dispatch is added.
  """

  @doc "Read core lifecycle status through the documented provider without changing its result."
  def status(provider \\ OpenDSC.Management.Core.Erlang), do: provider.status()

  @doc "Require current provisioned authority and synchronized native audit recovery before binding."
  def prepare_management(provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.prepare_management()

  @doc "Check current credential/audit availability independently of core Diameter readiness."
  def management_readiness(provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.management_readiness()

  @doc "Verify an opaque token through the current F10 authority without caching its result."
  def authenticate(token, provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.authenticate(token)

  @doc "Read F10's public version inventory without obtaining a private runtime snapshot."
  def configuration_history(provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.configuration_history()

  @doc "Export exactly one retained F10 version using its credential-free public representation."
  def configuration_export(version, provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.configuration_export(version)

  @doc "Submit a trusted resource operation and verified actor to F10's atomic authority."
  def update_configuration(version, operation, actor, provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.update_configuration(version, operation, actor)

  @doc "Emit an allowlisted operational event through the shared core logger, not a durability barrier."
  def emit_event(name, fields, provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.emit_event(name, fields)

  @doc "Run a trusted effect through core-owned synchronized audit admission, never an async logger flush."
  def execute_audit(context, effect, timeout, provider \\ OpenDSC.Management.Core.Erlang),
    do: provider.execute_audit(context, effect, timeout)
end

defmodule OpenDSC.Management.Core.Erlang do
  @moduledoc """
  Production provider using documented lifecycle, configuration and authentication APIs.

  The Erlang application remains independent of this Elixir adapter.
  """

  @doc "Return the documented Erlang lifecycle status or its explicit unavailable result."
  def status, do: :opendsc.status()

  @doc "Activate only the fixed core audit service after F10 confirms provisioned authority."
  def prepare_management do
    with :ok <- credentials_ready() do
      case :opendsc_audit_sup.activate() do
        {:ok, _} -> audit_ready()
        {:error, _} -> {:error, :management_audit_unavailable}
      end
    end
  end

  @doc "Check live authority and native synchronized journal availability without changing core health."
  def management_readiness do
    with :ok <- credentials_ready(), do: audit_ready()
  end

  @doc "Return the current F10 identity or its explicit invalid/unavailable result."
  def authenticate(token), do: :opendsc_config.authenticate(token)

  @doc "Preserve the documented F10 history result, including unavailable authority."
  def configuration_history, do: :opendsc_config.history()

  @doc "Preserve the credential-free export of the requested retained F10 version."
  def configuration_export(version), do: :opendsc_config.export(version)

  @doc "Keep candidate construction, authority checks, validation and publication inside F10."
  def update_configuration(version, operation, actor),
    do: :opendsc_config.update(version, operation, actor)

  @doc "Emit a registered operational event through the shared core logging pipeline."
  def emit_event(name, fields), do: :opendsc_log.emit(name, fields)

  @doc "Preserve the documented native audit transaction result, including explicit uncertainty."
  def execute_audit(context, effect, timeout),
    do: :opendsc_audit.execute(context, effect, timeout)

  defp credentials_ready do
    case :opendsc_config.management_status() do
      {:ok, %{provisioned: true}} -> :ok
      {:ok, %{provisioned: false}} -> {:error, :management_not_provisioned}
      {:error, :not_ready} -> {:error, :management_authentication_unavailable}
    end
  end

  defp audit_ready do
    with {:ok, timeout} <- :opendsc_audit.timeout(),
         {:ok, _} <- :opendsc_audit.history(%{limit: 1, timeout: timeout}) do
      :ok
    else
      {:error, _} -> {:error, :management_audit_unavailable}
    end
  end
end
