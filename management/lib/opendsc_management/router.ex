defmodule OpenDSC.Management.Router do
  @moduledoc """
  Configuration REST routes and the shared authorization operation boundary.

  The validated listener serves implemented resources only, over the configured
  scheme (plain HTTP by default, or HTTPS). Plain HTTP rejects Authorization
  headers; bearer credentials are accepted only over HTTPS. A request on any
  other scheme fails closed; without endpoint settings only HTTPS is accepted. Unknown routes
  authenticate through the same boundary, so
  anonymous callers cannot distinguish protected resource existence. When the
  endpoint's `auth` setting is `"none"`, requests without an Authorization
  header may run viewer reads as the anonymous viewer; without endpoint
  settings a token is required.
  Trusted controllers use `request/5` for bounded input, authentication, role enforcement,
  audit admission and public response projection. Neither controller callbacks
  nor operation IDs may originate in client input. Body I/O and projection run
  on the HTTP process, outside the serialized audit owner. Input errors are
  deferred until authentication, role and precondition checks have run, so
  malformed bodies cannot bypass auditing or reveal protected resources.

  ## Configuration

  `respond/3` accepts server-owned `status` (200 or 201, default 200) and
  `response_max_bytes` (1..1048576, default 1048576). These options are not
  request parameters. `operation/5` also accepts the trusted `Operations.execute/4`
  options. `request/5` additionally accepts `request_max_bytes`, `json_max_depth`
  and server-owned `body` (`:none`, the default, required `:json`, or
  `:merge_patch` for application/merge-patch+json). Input reads
  and core execution each use the configured timeout; neither resets an
  in-progress stage's deadline. Controllers may tighten but cannot increase
  the endpoint's cold limits. `init/1` also accepts an explicit in-process test
  `provider`; neither request parameters nor headers choose it.
  """

  use Plug.Router

  alias OpenDSC.Management.{Core, Documentation, Input, Operations, Output, Problem}

  alias OpenDSC.Management.Resources.{
    Alarms,
    Backends,
    Audit,
    Backups,
    Captures,
    CollectionItems,
    Configuration,
    Doic,
    Keys,
    Health,
    Metrics,
    Peers,
    Policies,
    Routes,
    ScreeningRoles,
    Tokens,
    Users,
    Versions
  }

  @doc "Validate server-owned router options; provider injection is never HTTP input."
  @impl Plug
  def init(options), do: Keyword.validate!(options, provider: Core.Erlang)

  @doc "Reject a scheme other than the listener's and bind only the server's trusted core provider."
  @impl Plug
  def call(conn, options) do
    cond do
      conn.scheme != listener_scheme(conn) ->
        Problem.respond(conn, :management_foundation_not_ready)

      conn.scheme == :http and Plug.Conn.get_req_header(conn, "authorization") != [] ->
        Problem.respond(conn, :invalid_request)

      true ->
        conn
        |> put_private(:management_provider, Keyword.get(options, :provider, Core.Erlang))
        |> super(options)
    end
  end

  defp listener_scheme(conn) do
    case conn.private[:management_settings][:scheme] do
      "http" -> :http
      _ -> :https
    end
  end

  defp anonymous?(conn), do: conn.private[:management_settings][:auth] == "none"

  plug(:match)
  plug(:dispatch)

  get "/v1/health/live" do
    Health.live(conn, provider: conn.private.management_provider)
  end

  get "/v1/health/ready" do
    Health.ready(conn, provider: conn.private.management_provider)
  end

  get "/v1/metrics" do
    Metrics.scrape(conn, provider: conn.private.management_provider)
  end

  get "/v1/alarms/active" do
    Alarms.active(conn, provider: conn.private.management_provider)
  end

  get "/v1/backups" do
    Backups.list(conn, provider: conn.private.management_provider)
  end

  post "/v1/backups" do
    Backups.create(conn, provider: conn.private.management_provider)
  end

  post "/v1/doic/sequence-ledger/provision" do
    Doic.provision(conn, provider: conn.private.management_provider)
  end

  get "/v1/backups/:backup_id" do
    Backups.show(conn, backup_id, provider: conn.private.management_provider)
  end

  post "/v1/backups/:backup_id/restore" do
    Backups.restore(conn, backup_id, provider: conn.private.management_provider)
  end

  get "/v1/alarms/history" do
    Alarms.history(conn, provider: conn.private.management_provider)
  end

  post "/v1/alarms/:alarm_id/acknowledge" do
    Alarms.acknowledge(conn, alarm_id, provider: conn.private.management_provider)
  end

  get "/v1/configuration/versions" do
    Versions.list(conn, provider: conn.private.management_provider)
  end

  get "/v1/configuration/versions/:version" do
    Versions.show(conn, version, provider: conn.private.management_provider)
  end

  post "/v1/configuration/rollback" do
    Versions.rollback(conn, provider: conn.private.management_provider)
  end

  get "/v1/audit" do
    Audit.list(conn, provider: conn.private.management_provider)
  end

  get "/v1/peers" do
    Peers.configuration(conn, provider: conn.private.management_provider)
  end

  post "/v1/peers" do
    Peers.create(conn, provider: conn.private.management_provider)
  end

  get "/v1/peers/status" do
    Peers.status(conn, provider: conn.private.management_provider)
  end

  get "/v1/peers/:peer_id/status" do
    Peers.status_one(conn, peer_id, provider: conn.private.management_provider)
  end

  patch "/v1/peers/:peer_id/status" do
    Peers.set_status(conn, peer_id, provider: conn.private.management_provider)
  end

  get "/v1/peers/:peer_id" do
    Peers.configuration_one(conn, peer_id, provider: conn.private.management_provider)
  end

  patch "/v1/peers/:peer_id" do
    Peers.patch_one(conn, peer_id, provider: conn.private.management_provider)
  end

  delete "/v1/peers/:peer_id" do
    Peers.remove(conn, peer_id, provider: conn.private.management_provider)
  end

  get "/v1/configuration" do
    Configuration.operational(conn, provider: conn.private.management_provider)
  end

  put "/v1/configuration" do
    Configuration.write_operational(conn, :replace, provider: conn.private.management_provider)
  end

  post "/v1/configuration" do
    Configuration.write_operational(conn, :apply, provider: conn.private.management_provider)
  end

  patch "/v1/configuration" do
    Configuration.write_operational(conn, :patch, provider: conn.private.management_provider)
  end

  get "/v1/configuration/global" do
    Configuration.global(conn, provider: conn.private.management_provider)
  end

  put "/v1/configuration/global" do
    Configuration.write_global(conn, :replace, provider: conn.private.management_provider)
  end

  patch "/v1/configuration/global" do
    Configuration.write_global(conn, :patch, provider: conn.private.management_provider)
  end

  get "/v1/routes" do
    Routes.show(conn, provider: conn.private.management_provider)
  end

  put "/v1/routes" do
    Routes.replace(conn, provider: conn.private.management_provider)
  end

  delete "/v1/routes" do
    Routes.clear(conn, provider: conn.private.management_provider)
  end

  post "/v1/routes" do
    Routes.add(conn, provider: conn.private.management_provider)
  end

  post "/v1/routes/migrate-ids" do
    Routes.migrate_ids(conn, provider: conn.private.management_provider)
  end

  get "/v1/routes/:route_id" do
    Routes.show_one(conn, route_id, provider: conn.private.management_provider)
  end

  put "/v1/routes/:route_id" do
    Routes.update(conn, route_id, provider: conn.private.management_provider)
  end

  delete "/v1/routes/:route_id" do
    Routes.remove(conn, route_id, provider: conn.private.management_provider)
  end

  get "/v1/policies/screening" do
    Policies.show_screening(conn, provider: conn.private.management_provider)
  end

  put "/v1/policies/screening" do
    Policies.replace_screening(conn, provider: conn.private.management_provider)
  end

  delete "/v1/policies/screening" do
    Policies.clear_screening(conn, provider: conn.private.management_provider)
  end

  get "/v1/policies/screening/partners" do
    CollectionItems.list(conn, :partners, provider: conn.private.management_provider)
  end

  post "/v1/policies/screening/partners" do
    CollectionItems.add(conn, :partners, provider: conn.private.management_provider)
  end

  put "/v1/policies/screening/partners" do
    Policies.replace_partners(conn, provider: conn.private.management_provider)
  end

  delete "/v1/policies/screening/partners" do
    Policies.clear_partners(conn, provider: conn.private.management_provider)
  end

  get "/v1/policies/screening/partners/:partner_id" do
    CollectionItems.show(conn, :partners, partner_id, provider: conn.private.management_provider)
  end

  put "/v1/policies/screening/partners/:partner_id" do
    CollectionItems.update(conn, :partners, partner_id,
      provider: conn.private.management_provider
    )
  end

  delete "/v1/policies/screening/partners/:partner_id" do
    CollectionItems.remove(conn, :partners, partner_id,
      provider: conn.private.management_provider
    )
  end

  get "/v1/policies/screening/roles" do
    ScreeningRoles.list(conn, provider: conn.private.management_provider)
  end

  post "/v1/policies/screening/roles" do
    ScreeningRoles.add(conn, provider: conn.private.management_provider)
  end

  put "/v1/policies/screening/roles" do
    ScreeningRoles.replace(conn, provider: conn.private.management_provider)
  end

  delete "/v1/policies/screening/roles" do
    ScreeningRoles.clear(conn, provider: conn.private.management_provider)
  end

  get "/v1/policies/screening/roles/:realm/:application_id" do
    ScreeningRoles.show(conn, realm, application_id, provider: conn.private.management_provider)
  end

  put "/v1/policies/screening/roles/:realm/:application_id" do
    ScreeningRoles.update(conn, realm, application_id, provider: conn.private.management_provider)
  end

  delete "/v1/policies/screening/roles/:realm/:application_id" do
    ScreeningRoles.remove(conn, realm, application_id, provider: conn.private.management_provider)
  end

  get "/v1/policies/topology-hiding" do
    Policies.show_topology(conn, provider: conn.private.management_provider)
  end

  put "/v1/policies/topology-hiding" do
    Policies.replace_topology(conn, provider: conn.private.management_provider)
  end

  get "/v1/backend-bindings" do
    Backends.show(conn, provider: conn.private.management_provider)
  end

  put "/v1/backend-bindings" do
    Backends.replace(conn, provider: conn.private.management_provider)
  end

  delete "/v1/backend-bindings" do
    Backends.clear(conn, provider: conn.private.management_provider)
  end

  post "/v1/backend-bindings" do
    CollectionItems.add(conn, :backends, provider: conn.private.management_provider)
  end

  get "/v1/backend-bindings/:backend_id" do
    CollectionItems.show(conn, :backends, backend_id, provider: conn.private.management_provider)
  end

  put "/v1/backend-bindings/:backend_id" do
    CollectionItems.update(conn, :backends, backend_id,
      provider: conn.private.management_provider
    )
  end

  delete "/v1/backend-bindings/:backend_id" do
    CollectionItems.remove(conn, :backends, backend_id,
      provider: conn.private.management_provider
    )
  end

  post "/v1/tokens" do
    Tokens.create(conn, provider: conn.private.management_provider)
  end

  get "/v1/users" do
    Users.list(conn, provider: conn.private.management_provider)
  end

  put "/v1/users/:user_id" do
    Users.set_role(conn, user_id, provider: conn.private.management_provider)
  end

  post "/v1/tokens/:token_id/rotate" do
    Tokens.rotate(conn, token_id, provider: conn.private.management_provider)
  end

  delete "/v1/tokens/:token_id" do
    Tokens.revoke(conn, token_id, provider: conn.private.management_provider)
  end

  post "/v1/captures" do
    Captures.start(conn, provider: conn.private.management_provider)
  end

  delete "/v1/captures/:capture_id" do
    Captures.stop(conn, capture_id, provider: conn.private.management_provider)
  end

  get "/v1/keys" do
    Keys.list(conn, provider: conn.private.management_provider)
  end

  post "/v1/keys/rotate" do
    Keys.rotate(conn, provider: conn.private.management_provider)
  end

  get "/docs" do
    Documentation.swagger(conn)
  end

  get "/redoc" do
    Documentation.redoc(conn)
  end

  get "/openapi.json" do
    Documentation.openapi(conn)
  end

  match _ do
    request(
      conn,
      "unknown_operation",
      fn _, _, _ -> {:error, :not_found} end,
      fn _, _ -> raise "unregistered management operation" end,
      provider: conn.private.management_provider
    )
  end

  @doc """
  Prepare bounded HTTP input and execute a fixed, trusted controller.

  The three-argument effect receives verified actor, expected version and the
  decoded object (nil for bodyless operations), never the Plug connection.
  Invalid input is returned through the common security/audit boundary without
  invoking the effect. No body field selects a provider, actor or operation.
  """
  def request(conn, operation, effect, projection, options \\ [])
      when is_function(effect, 3) and is_function(projection, 2) do
    settings = Map.get(conn.private, :management_settings, [])

    inherited =
      settings
      |> Keyword.take([:request_max_bytes, :response_max_bytes, :json_max_depth])
      |> Keyword.put(:timeout_ms, Keyword.get(settings, :core_timeout_ms, 5000))

    options =
      Keyword.merge(inherited, options, fn
        _key, limit, requested when is_integer(requested) -> min(limit, requested)
        _key, _limit, _requested -> raise ArgumentError, "invalid management request limits"
      end)

    {body, options} = Keyword.pop(options, :body, :none)
    {input_options, options} = Keyword.split(options, [:request_max_bytes, :json_max_depth])
    config = operation_options!(options)

    unless body in [:none, :json, :merge_patch],
      do: raise(ArgumentError, "invalid management body policy")

    {prepared, updated} =
      case Input.request_body(
             conn,
             input_options
             |> Keyword.put(:timeout_ms, config[:timeout_ms])
             |> Keyword.put(
               :media_type,
               if(body == :merge_patch, do: "merge-patch+json", else: "json")
             )
           ) do
        {:ok, value, updated} ->
          valid =
            (body == :none and is_nil(value)) or (body in [:json, :merge_patch] and is_map(value))

          result = if valid, do: {:ok, value}, else: {:error, :invalid_request}
          {result, updated}

        {:error, reason, updated} ->
          {{:error, reason}, updated}
      end

    invoke = fn actor, version ->
      with {:ok, value} <- prepared do
        effect.(actor, version, value)
      end
    end

    provider_has_native_command? =
      Code.ensure_loaded?(config[:provider]) and
        function_exported?(config[:provider], :configuration_command, 3)

    native_command =
      config[:native_command] and provider_has_native_command? and match?({:ok, _}, prepared)

    operation(
      updated,
      operation,
      invoke,
      projection,
      Keyword.put(config, :native_command, native_command)
    )
  end

  @doc """
  Execute a fixed server operation whose input was already prepared.

  The effect receives the verified actor and expected version. HTTP controllers
  should prefer `request/5` to keep body I/O outside admitted effects. The projection
  receives the original successful reply and audit operation ID (nil for an
  ordinary read). Failures bypass projection. An encoding or projection failure
  after audited success retains correlation and reports the effect as applied.
  A trusted projection may return `{:versioned, version, document}` to attach a
  strong source-version ETag without adding fields to the resource schema.
  """
  def operation(conn, operation, effect, projection, options \\ [])
      when is_function(effect, 2) and is_function(projection, 2) do
    config = operation_options!(options)
    response = response_options!(Keyword.take(config, [:status, :response_max_bytes]))

    execution =
      config
      |> Keyword.take([:timeout_ms, :provider, :context, :native_command])
      |> Keyword.put(:anonymous, anonymous?(conn))

    case Operations.execute(operation, conn.req_headers, effect, execution) do
      {:audited, :ok, id} ->
        project(conn, :ok, id, projection, response)

      {:audited, {:ok, _} = original, id} ->
        project(conn, original, id, projection, response)

      :ok ->
        project(conn, :ok, nil, projection, response)

      {:ok, _} = original ->
        project(conn, original, nil, projection, response)

      failure ->
        Problem.from_core(conn, failure)
    end
  end

  @doc "Execute a fixed authenticated read and return bounded Prometheus text."
  def text_operation(conn, operation, effect, options \\ []) when is_function(effect, 0) do
    config = operation_options!(options)

    execution =
      config
      |> Keyword.take([:timeout_ms, :provider, :context])
      |> Keyword.put(:anonymous, anonymous?(conn))

    case Operations.execute(operation, conn.req_headers, fn _, _ -> effect.() end, execution) do
      {:ok, body} when is_binary(body) ->
        if byte_size(body) <= config[:response_max_bytes] do
          conn
          |> put_resp_header("content-type", "text/plain; version=0.0.4; charset=utf-8")
          |> put_resp_header("cache-control", "no-store")
          |> send_resp(200, body)
          |> halt()
        else
          Problem.respond(conn, :response_too_large)
        end

      failure ->
        Problem.from_core(conn, failure)
    end
  end

  @doc "Send bounded projected JSON, or a complete problem without emitting a partial success."
  def respond(conn, document, options \\ []) do
    respond_projected(conn, document, response_options!(options), nil)
  end

  defp operation_options!(options) do
    config =
      Keyword.validate!(options,
        status: 200,
        response_max_bytes: 1_048_576,
        timeout_ms: 5000,
        provider: OpenDSC.Management.Core.Erlang,
        context: %{},
        native_command: false
      )

    response_options!(Keyword.take(config, [:status, :response_max_bytes]))
    config
  end

  defp response_options!(options) do
    config = Keyword.validate!(options, status: 200, response_max_bytes: 1_048_576)
    maximum = config[:response_max_bytes]

    unless config[:status] in [200, 201] and is_integer(maximum) and
             maximum in 1..1_048_576,
           do: raise(ArgumentError, "invalid management response options")

    config
  end

  defp project(conn, original, id, projection, config) do
    case project_safely(projection, original, id) do
      {:ok, {:created, location, document}} when is_binary(location) ->
        conn
        |> put_resp_header("location", location)
        |> respond_projected(document, config, id)

      {:ok, {:versioned, version, document}} when is_integer(version) and version > 0 ->
        conn
        |> put_resp_header("etag", ~s("#{version}"))
        |> respond_projected(document, config, id)

      {:ok, document} ->
        respond_projected(conn, document, config, id)

      {:error, reason} ->
        Problem.after_effect(conn, reason, id)
    end
  end

  defp project_safely(projection, original, id) do
    {:ok, projection.(original, id)}
  rescue
    _ -> {:error, :invalid_response}
  catch
    :exit, _ -> {:error, :invalid_response}
    :throw, _ -> {:error, :invalid_response}
  end

  defp respond_projected(conn, document, config, id) do
    case Output.encode(document, response_max_bytes: config[:response_max_bytes]) do
      {:ok, body} ->
        conn
        |> put_resp_content_type("application/json")
        |> put_resp_header("cache-control", "no-store")
        |> send_resp(config[:status], body)
        |> halt()

      {:error, reason} ->
        Problem.after_effect(conn, reason, id)
    end
  end
end
