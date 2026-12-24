defmodule OpenDSC.Management.TracingTest do
  use ExUnit.Case, async: false

  alias OpenDSC.Management.Observability.Metrics
  alias OpenDSC.Management.Observability.ProcessLabels

  setup_all do
    {:ok, _started} = Application.ensure_all_started(:opentelemetry)

    unless Process.whereis(:otel_tracer_provider_opendsc_trace_provider) do
      config =
        :otel_configuration.merge_with_os([])
        |> Map.merge(%{
          create_application_tracers: false,
          processors: [],
          sampler: {:parent_based, %{root: :always_on}}
        })

      {:ok, _pid} =
        :otel_tracer_provider_sup.start(
          :opendsc_trace_provider,
          :otel_resource.create([]),
          config
        )
    end

    key = {:necto_trace, :tracer}
    previous = :persistent_term.get(key, :undefined)

    tracer =
      :otel_tracer_provider.get_tracer(:opendsc_trace_provider, :opendsc, "0.1.0", :undefined)

    :persistent_term.put(key, tracer)

    on_exit(fn ->
      case previous do
        :undefined -> :persistent_term.erase(key)
        _ -> :persistent_term.put(key, previous)
      end
    end)

    :ok
  end

  test "structured logs include safe active trace and span identifiers" do
    event =
      :necto_trace.with_span("opendsc.request", %{"stage" => :request}, fn _span ->
        :necto_core_log.event("diameter.routing.selected", %{
          imsi: "001010123456789",
          session_id: "raw-session",
          payload: "subscriber-payload"
        })
      end)

    details = event.details
    assert Regex.match?(~r/\A[0-9a-f]{32}\z/, details.trace_id)
    assert Regex.match?(~r/\A[0-9a-f]{16}\z/, details.span_id)
    refute inspect(event) =~ "001010123456789"
    refute inspect(event) =~ "raw-session"
    refute inspect(event) =~ "subscriber-payload"
  end

  test "exporter diagnostics discard unbounded failure details" do
    secret = "collector-secret-" <> String.duplicate("x", 256)

    event =
      :necto_core_log.event("diameter.integration.error", %{
        reason: :configuration_unavailable,
        endpoint: secret
      })

    assert event.reason.category == :configuration_unavailable
    refute inspect(event) =~ secret
  end

  test "internal diagnostics read only OpenDSC process labels" do
    parent = self()

    pid =
      spawn(fn ->
        :proc_lib.set_label({:opendsc_backend, "hss-backend"})
        send(parent, :labelled)

        receive do
          :stop -> :ok
        end
      end)

    assert_receive :labelled
    assert %{^pid => {:opendsc_backend, "hss-backend"}} = ProcessLabels.labels([pid])
    send(pid, :stop)
  end

  test "process and trace identifiers are not Prometheus metric labels" do
    tags =
      Metrics.metrics()
      |> Enum.flat_map(& &1.tags)
      |> Enum.uniq()

    refute :trace_id in tags
    refute :span_id in tags
    refute :process_label in tags
  end
end
