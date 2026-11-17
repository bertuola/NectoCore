defmodule OpenDSC.Management.Router do
  @moduledoc """
  Fail-closed Plug router until the management security foundation is available.

  A validated HTTPS listener may serve this closed router. Direct calls cannot expose core
  state or invoke a privileged action, including through health paths.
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
  and server-owned `body` (`:none`, the default, or required `:json`). Input reads
  and core execution each use the configured timeout; neither resets an
  in-progress stage's deadline. Controllers may tighten but cannot increase
  the endpoint's cold limits. No option enables a public resource.
  """

  use Plug.Router

  alias OpenDSC.Management.{Input, Operations, Output, Problem}

  plug(:match)
  plug(:dispatch)

  match _ do
    Problem.respond(conn, :management_foundation_not_ready)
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
    unless body in [:none, :json], do: raise(ArgumentError, "invalid management body policy")

    {prepared, updated} =
      case Input.request_body(conn, Keyword.put(input_options, :timeout_ms, config[:timeout_ms])) do
        {:ok, value, updated} ->
          valid = (body == :none and is_nil(value)) or (body == :json and is_map(value))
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

    operation(updated, operation, invoke, projection, config)
  end

  @doc """
  Execute a fixed server operation whose input was already prepared.

  The effect receives the verified actor and expected version. HTTP controllers
  should prefer `request/5` to keep body I/O outside admitted effects. The projection
  receives the original successful reply and audit operation ID (nil for an
  ordinary read). Failures bypass projection. An encoding or projection failure
  after audited success retains correlation and reports the effect as applied.
  """
  def operation(conn, operation, effect, projection, options \\ [])
      when is_function(effect, 2) and is_function(projection, 2) do
    config = operation_options!(options)
    response = response_options!(Keyword.take(config, [:status, :response_max_bytes]))
    execution = Keyword.take(config, [:timeout_ms, :provider, :context])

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
        context: %{}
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
      {:ok, document} -> respond_projected(conn, document, config, id)
      {:error, reason} -> Problem.after_effect(conn, reason, id)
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
