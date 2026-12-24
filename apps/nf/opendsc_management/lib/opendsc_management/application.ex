defmodule OpenDSC.Management.Application do
  @moduledoc """
  Supervises the separately built OpenDSC management adapter.

  Enabled startup validates cold settings (and TLS material when `scheme` is
  `"https"`), confirms provisioned F10 authority and native synchronized
  auditing (optional when `auth` is `"none"`, the default), then binds one
  listener: loopback-only plain HTTP by default, or HTTPS on a validated
  literal address.
  Only individually implemented resource routes are available after that gate.
  Disabled startup starts no listener or privileged dispatcher.

  ## Configuration

  | Setting | Source | Default | Validation | Change class |
  | --- | --- | --- | --- | --- |
  | `enabled` and listener/adapter settings | `:opendsc_management` release environment | See `Bootstrap` | Complete validation, TLS and current credential/audit prerequisites | cold |

  Optional `OPENDSC_MANAGEMENT_*` environment overrides are parsed by
  `config/runtime.exs`. Audit settings belong to the Erlang core.
  `readiness/0` reports only management availability; core lifecycle health and
  remote-peer readiness remain unchanged.
  """

  use Application
  alias OpenDSC.Management.{Bootstrap, Core, Endpoint, Runtime, TLS}
  alias OpenDSC.Management.Observability.Metrics

  @doc "Start from release settings; fail before binding on invalid or unavailable prerequisites."
  @impl true
  def start(_type, _args) do
    start_link(Application.get_all_env(:opendsc_management))
  end

  @doc "Start from trusted cold settings; explicit provider injection is for in-process tests only."
  def start_link(settings, provider \\ Core.Erlang) do
    with {:ok, config} <- Bootstrap.validate(settings) do
      if config[:enabled] do
        start_enabled(config, provider)
      else
        Supervisor.start_link([], strategy: :rest_for_one, name: OpenDSC.Management.Supervisor)
      end
    end
  end

  @doc "Report management readiness without changing or depending on core Diameter readiness."
  def readiness do
    case Process.whereis(OpenDSC.Management.Supervisor) do
      nil ->
        {:error, :not_started}

      supervisor ->
        case Supervisor.which_children(supervisor) do
          [] ->
            {:error, :management_disabled}

          children ->
            if Enum.any?(children, &match?({:listener, pid, _, _} when is_pid(pid), &1)),
              do: Runtime.readiness(),
              else: {:error, :management_not_ready}
        end
    end
  catch
    :exit, _ -> {:error, :management_not_ready}
  end

  defp start_enabled(config, provider) do
    with {:ok, options} <- listener_options(config) do
      options =
        options
        |> Keyword.put(:plug, {Endpoint, config})
        |> Keyword.put(:http_options,
          compress: false,
          log_exceptions_with_status_codes: [],
          log_protocol_errors: false
        )
        |> Keyword.update!(:thousand_island_options, fn options ->
          Keyword.put(options, :read_timeout, config[:core_timeout_ms])
        end)

      children = [
        {TelemetryMetricsPrometheus.Core,
         [metrics: Metrics.metrics(), name: Metrics.reporter_name(), start_async: false]},
        {Runtime, {config, provider}},
        Supervisor.child_spec({Bandit, options}, id: :listener)
      ]

      case Supervisor.start_link(children,
             strategy: :rest_for_one,
             name: OpenDSC.Management.Supervisor
           ) do
        {:ok, _} = started ->
          started

        {:error, {:shutdown, {:failed_to_start_child, Runtime, reason}}} ->
          {:error, reason}

        {:error, _} ->
          {:error, :management_listener_unavailable}
      end
    end
  end

  defp listener_options(config) do
    case config[:scheme] do
      "https" ->
        TLS.options(Keyword.take(config, [:bind_address, :port, :certfile, :keyfile]))

      "http" ->
        {:ok, ip} = :inet.parse_address(String.to_charlist(config[:bind_address]))

        {:ok,
         [
           scheme: :http,
           ip: ip,
           port: config[:port],
           startup_log: false,
           thousand_island_options: []
         ]}
    end
  end
end
