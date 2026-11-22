defmodule OpenDSC.Management.TestServices do
  use ExUnit.CaseTemplate
  import ExUnit.Callbacks
  alias OpenDSC.Management.Observability.Metrics

  @admin String.duplicate("a", 43)
  @viewer String.duplicate("v", 43)
  @operator String.duplicate("o", 43)

  def audit_sequence do
    %{
      open: fn high, _deadline -> {:ok, high, high} end,
      reserve: fn previous, next, _deadline when next == previous + 1 -> {:ok, next} end
    }
  end

  defmodule Provider do
    @admin String.duplicate("a", 43)
    @viewer String.duplicate("v", 43)
    @operator String.duplicate("o", 43)

    def authenticate(@admin),
      do: {:ok, %{user_id: "admin", token_id: "admin-token", role: :administrator}}

    def authenticate(@viewer),
      do: {:ok, %{user_id: "viewer", token_id: "viewer-token", role: :viewer}}

    def authenticate(@operator),
      do: {:ok, %{user_id: "operator", token_id: "operator-token", role: :operator}}

    def authenticate(_), do: {:error, :authentication_failed}
    def emit_event(name, fields), do: :opendsc_log.emit(name, fields)

    def execute_audit(context, effect, timeout),
      do: :opendsc_audit.execute(context, effect, timeout)

    def status, do: reply(:status)
    def metrics_snapshot, do: reply(:metrics_snapshot)
    def configuration_history, do: reply(:versions)
    def configuration_export(version), do: reply({:export, version})
    def active_alarms, do: reply(:active_alarms)
    def alarm_history(options), do: reply({:alarm_history, options})
    def acknowledge_alarm(key, operator), do: reply({:acknowledge_alarm, key, operator})
    def backups(options), do: reply({:backups, options})
    def backup_metadata(backup_id), do: reply({:backup_metadata, backup_id})
    def create_backup, do: reply(:create_backup)
    def restore_backup(backup_id, version), do: reply({:restore_backup, backup_id, version})

    def start_capture(peer_id, owner_id, mode, duration_ms),
      do: reply({:start_capture, peer_id, owner_id, mode, duration_ms})

    def capture_info(capture_id), do: reply({:capture_info, capture_id})

    def stop_capture(capture_id, owner_id, administrator?),
      do: reply({:stop_capture, capture_id, owner_id, administrator?})

    def rollback_configuration(version, target, actor),
      do: reply({:rollback, version, target, actor})

    def audit_history(options), do: reply({:audit, options})

    defp reply(key) do
      Agent.get(__MODULE__, fn state ->
        send(state.observer, {:provider, key})
        Map.fetch!(state, key)
      end)
    end
  end

  using do
    quote do
      alias OpenDSC.Management.TestServices
      alias OpenDSC.Management.TestServices.Provider
      import OpenDSC.Management.TestServices, only: [request: 2, request: 3, request: 4, set: 2]
      @moduletag :capture_log
    end
  end

  setup do
    {:ok, _started} = Application.ensure_all_started(:telemetry)
    observer = self()

    start_supervised!(%{
      id: Provider,
      start:
        {Agent, :start_link,
         [
           fn ->
             %{
               :observer => observer,
               :status =>
                 {:ok, %{liveness: :alive, readiness: :ready, phase: :ready, reasons: []}},
               :versions =>
                 {:ok,
                  %{
                    versions: [
                      %{version: 5, active: true, persisted: false, sha256: "private-hash"},
                      %{version: 2, active: false, persisted: true}
                    ],
                    last_known_good: %{available: true, version: 2}
                  }},
               :active_alarms => [],
               :metrics_snapshot =>
                 {:ok,
                  %{
                    version: 1,
                    peer_states: [],
                    alarm_counts: %{critical: 0, major: 0, minor: 0, warning: 0},
                    configured_peer_ids: [],
                    application_aliases: [],
                    command_names: []
                  }},
               {:backups, %{limit: 50, cursor: nil}} => {:ok, %{items: [], next_cursor: nil}},
               :create_backup => {:error, :unavailable},
               :capture_start => {:error, :unavailable},
               :capture_stop => {:error, :unavailable},
               {:capture_info, "capture-id"} => {:error, :not_found},
               {:export, 2} =>
                 {:ok,
                  JSON.encode!(%{
                    schema_version: 1,
                    peers: [],
                    routes: [],
                    management_users: [%{token_digest: "private-digest"}]
                  })}
             }
           end,
           [name: Provider]
         ]}
    })

    start_supervised!(
      {TelemetryMetricsPrometheus.Core,
       [metrics: Metrics.metrics(), name: Metrics.reporter_name(), start_async: false]}
    )

    start_supervised!(%{
      id: :opendsc_audit,
      restart: :temporary,
      start:
        {:opendsc_audit, :start_link,
         [
           %{
             write: fn name, fields, _ ->
               send(observer, {:journal, name, fields})
               :ok
             end,
             recover: fn _ -> {:ok, []} end,
             sequence: audit_sequence()
           }
         ]}
    })

    :ok
  end

  def set(key, result), do: Agent.update(Provider, &Map.put(&1, key, result))

  def request(method, path, role \\ :viewer, options \\ []) do
    token =
      case role do
        :administrator -> @admin
        :operator -> @operator
        :viewer -> @viewer
        nil -> nil
      end

    body = options[:body]

    request =
      Plug.Test.conn(
        method,
        "https://localhost" <> path,
        if(body, do: JSON.encode!(body), else: "")
      )

    request =
      if token,
        do: Plug.Conn.put_req_header(request, "authorization", "Bearer " <> token),
        else: request

    request =
      if body,
        do: Plug.Conn.put_req_header(request, "content-type", "application/json"),
        else: request

    request =
      if options[:version],
        do: Plug.Conn.put_req_header(request, "if-match", ~s("#{options[:version]}")),
        else: request

    request
    |> Plug.Conn.put_private(:management_settings, options[:settings] || [])
    |> OpenDSC.Management.Router.call(
      OpenDSC.Management.Router.init(provider: options[:provider] || Provider)
    )
  end
end
