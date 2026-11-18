defmodule OpenDSC.Management.Runtime do
  @moduledoc """
  Holds validated cold settings and checks management-only prerequisites.

  This child starts before the listener. Restarting it restarts the listener;
  failed preparation never enables HTTP. Providers are trusted in-process
  dependencies, never release settings or request values. Failures cross the
  worker boundary only as bounded categories, not exception payloads.

  ## Configuration

  Receives validated `Bootstrap` settings from application startup and reads no
  environment. `core_timeout_ms` bounds each preparation/readiness check.
  Readiness does not call or override the core's Diameter health API.
  """

  use GenServer
  alias OpenDSC.Management.Core

  @failures [
    :management_not_provisioned,
    :management_authentication_unavailable,
    :management_audit_unavailable
  ]

  @doc "Start the prerequisite child with validated cold settings and a trusted provider."
  def start_link({settings, provider}),
    do: GenServer.start_link(__MODULE__, {settings, provider}, name: __MODULE__)

  @doc "Check current credential/audit availability with the original cold deadline setting."
  def readiness do
    {provider, timeout} = GenServer.call(__MODULE__, :readiness_parameters, 100)
    check(fn -> Core.management_readiness(provider) end, timeout)
  end

  @impl true
  def init({settings, provider}) do
    case check(fn -> prepare(provider) end, settings[:core_timeout_ms]) do
      :ok -> {:ok, %{timeout: settings[:core_timeout_ms], provider: provider}}
      {:error, reason} -> {:stop, reason}
    end
  end

  @impl true
  def handle_call(:readiness_parameters, _from, state),
    do: {:reply, {state.provider, state.timeout}, state}

  @impl true
  def format_status(status), do: Map.put(status, :state, :management_runtime)

  defp prepare(provider) do
    case Core.prepare_management(provider) do
      {:error, :management_authority_starting} ->
        Process.sleep(10)
        prepare(provider)

      result ->
        result
    end
  end

  defp check(effect, timeout) do
    task = Task.async(fn -> invoke(effect) end)

    case Task.yield(task, timeout) do
      {:ok, result} ->
        result

      nil ->
        Task.shutdown(task, :brutal_kill)
        {:error, :management_prerequisite_timeout}
    end
  end

  defp invoke(effect) do
    case effect.() do
      :ok -> :ok
      {:error, reason} when reason in @failures -> {:error, reason}
      _ -> {:error, :management_prerequisite_failure}
    end
  rescue
    _ -> {:error, :management_prerequisite_failure}
  catch
    :exit, _ -> {:error, :management_prerequisite_failure}
    :throw, _ -> {:error, :management_prerequisite_failure}
  end
end
