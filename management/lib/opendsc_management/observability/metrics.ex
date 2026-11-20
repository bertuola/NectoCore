defmodule OpenDSC.Management.Observability.Metrics do
  @moduledoc """
  Fixed-cardinality Prometheus metrics over normalized Diameter telemetry.

  Traffic samples use the pinned telemetry reporter; state gauges are rendered
  from the current version-consistent core snapshot on every scrape. Removed
  peer, application, and command labels are filtered before exposition.
  """

  alias OpenDSC.Management.Core
  alias Telemetry.Metrics, as: Metric
  alias TelemetryMetricsPrometheus.Core.{Aggregator, Exporter, Registry}

  @reporter :opendsc_metrics_reporter
  @result_classes ~w(2xxx 3xxx 4xxx 5xxx unknown)
  @peer_states [:connected, :connecting, :closing, :disconnected]
  @severities [critical: "critical", major: "major", minor: "minor", warning: "warning"]

  @doc "Return the fixed traffic metric inventory for the reporter child."
  def metrics do
    [
      Metric.counter("opendsc.diameter.requests.total",
        description: "Diameter requests observed by the relay.",
        event_name: [:opendsc, :diameter, :request],
        measurement: :count,
        tags: [:peer_id, :application, :command]
      ),
      Metric.counter("opendsc.diameter.answers.total",
        description: "Diameter answers observed by the relay.",
        event_name: [:opendsc, :diameter, :answer],
        measurement: :count,
        tags: [:peer_id, :application, :command, :result_code_class]
      ),
      Metric.distribution("opendsc.diameter.answer_latency.seconds",
        description: "Monotonic Diameter request-to-answer latency in seconds.",
        event_name: [:opendsc, :diameter, :answer_latency],
        measurement: :duration,
        unit: :second,
        tags: [:peer_id, :application, :command, :result_code_class],
        reporter_options: [buckets: [0.001, 0.005, 0.01, 0.05, 0.1, 0.5, 1, 5]]
      )
    ]
  end

  @doc "Name of the supervised fixed-inventory Prometheus reporter."
  def reporter_name, do: @reporter

  @doc "Read required core snapshots, filter retired dimensions, and render Prometheus text."
  def scrape(provider \\ Core.Erlang) do
    with {:ok, snapshot} <- Core.metrics_snapshot(provider),
         {:ok, traffic} <- traffic_exposition(snapshot),
         {:ok, gauges} <- gauge_exposition(snapshot) do
      {:ok, traffic <> gauges}
    end
  end

  defp traffic_exposition(snapshot) do
    case Process.whereis(@reporter) do
      nil ->
        {:error, :unavailable}

      _pid ->
        config = Registry.config(@reporter)
        definitions = Registry.metrics(@reporter)
        :ok = Aggregator.aggregate(definitions, config.aggregates_table_id, config.dist_table_id)

        time_series =
          config.aggregates_table_id
          |> Aggregator.get_time_series()
          |> filter_retired_series(snapshot)
          |> ensure_metric_definitions(definitions)

        {:ok, Exporter.export(time_series, definitions)}
    end
  catch
    :exit, _ -> {:error, :unavailable}
  end

  defp filter_retired_series(time_series, snapshot) do
    peer_ids = allowed(snapshot.configured_peer_ids)

    applications =
      MapSet.new([
        "unknown"
        | Enum.map(snapshot.application_aliases, &(&1 |> label_string() |> String.downcase()))
      ])

    commands =
      MapSet.new([
        "unknown"
        | Enum.map(snapshot.command_names, &(&1 |> label_string() |> String.downcase()))
      ])

    Map.new(time_series, fn {name, samples} ->
      {name,
       Enum.filter(samples, fn {{_metric, labels}, _value} ->
         Enum.all?(labels, fn {key, value} ->
           label_allowed?(key, value, peer_ids, applications, commands)
         end)
       end)}
    end)
  end

  defp ensure_metric_definitions(time_series, definitions) do
    Enum.reduce(definitions, time_series, fn definition, acc ->
      Map.put_new(acc, definition.name, [])
    end)
  end

  defp label_allowed?(:peer_id, value, peer_ids, _applications, _commands),
    do: MapSet.member?(peer_ids, label_string(value))

  defp label_allowed?(:application, value, _peer_ids, applications, _commands),
    do: MapSet.member?(applications, label_string(value))

  defp label_allowed?(:command, value, _peer_ids, _applications, commands) do
    command = value |> label_string() |> String.downcase()
    MapSet.member?(commands, command)
  end

  defp label_allowed?(:result_code_class, value, _peer_ids, _applications, _commands),
    do: label_string(value) in @result_classes

  defp label_allowed?(_, _, _, _, _), do: false

  defp allowed(values), do: MapSet.new(["unknown" | Enum.map(values, &label_string/1)])

  defp label_string(value) when is_atom(value), do: Atom.to_string(value)
  defp label_string(value) when is_binary(value), do: value
  defp label_string(_), do: ""

  defp gauge_exposition(%{
         version: version,
         peer_states: peer_states,
         alarm_counts: alarm_counts
       })
       when is_integer(version) and version > 0 and is_list(peer_states) and is_map(alarm_counts) do
    with {:ok, peers} <- peer_samples(peer_states),
         {:ok, alarms} <- alarm_samples(alarm_counts) do
      {:ok,
       metric_gauge(
         "opendsc_peer_state",
         "Current state of each configured Diameter peer.",
         peers
       ) <>
         metric_gauge("opendsc_alarms_active", "Active alarms grouped by fixed severity.", alarms) <>
         metric_gauge(
           "opendsc_configuration_version",
           "Current committed configuration version.",
           [{"", version}]
         )}
    end
  end

  defp gauge_exposition(_), do: {:error, :invalid_response}

  defp peer_samples(peer_states) do
    Enum.reduce_while(peer_states, {:ok, []}, fn
      %{peer_id: peer_id, state: state}, {:ok, acc}
      when is_binary(peer_id) and state in @peer_states ->
        if safe_label?(peer_id) do
          sample = {~s(peer_id="#{escape(peer_id)}",state="#{state}"), 1}
          {:cont, {:ok, [sample | acc]}}
        else
          {:halt, {:error, :invalid_response}}
        end

      _, _ ->
        {:halt, {:error, :invalid_response}}
    end)
    |> reverse_samples()
  end

  defp alarm_samples(alarm_counts) do
    Enum.reduce_while(@severities, {:ok, []}, fn {severity, label}, {:ok, acc} ->
      case Map.fetch(alarm_counts, severity) do
        {:ok, count} when is_integer(count) and count >= 0 ->
          {:cont, {:ok, [{~s(severity="#{label}"), count} | acc]}}

        _ ->
          {:halt, {:error, :invalid_response}}
      end
    end)
    |> reverse_samples()
  end

  defp reverse_samples({:ok, samples}), do: {:ok, Enum.reverse(samples)}
  defp reverse_samples({:error, _} = failure), do: failure

  defp metric_gauge(name, help, samples) do
    header = ["# HELP ", name, " ", help, "\n# TYPE ", name, " gauge\n"]

    body =
      Enum.map(samples, fn
        {"", value} -> [name, " ", to_string(value), "\n"]
        {labels, value} -> [name, "{", labels, "} ", to_string(value), "\n"]
      end)

    IO.iodata_to_binary([header, body])
  end

  defp safe_label?(value) do
    byte_size(value) in 1..128 and Regex.match?(~r/\A[A-Za-z0-9_.-]+\z/, value)
  end

  defp escape(value) do
    value
    |> String.replace("\\", "\\\\")
    |> String.replace("\"", "\\\"")
    |> String.replace("\n", "\\n")
  end
end
