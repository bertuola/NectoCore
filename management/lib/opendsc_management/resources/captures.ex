defmodule OpenDSC.Management.Resources.Captures do
  @moduledoc """
  Role-checked, audited adapters for the core-owned capture lifecycle.

  Identity, ownership and storage paths come only from the authenticated actor
  and capture provider. Request bodies select only a configured peer, masking
  mode and bounded duration.

  ## Configuration

  Uses trusted router provider and request-limit options. It reads no
  environment or filesystem paths.
  """

  alias OpenDSC.Management.{Auth, Core, Input, Router}

  @capture_id ~r/\A[0-9a-f]{32}\z/
  @maximum_duration_ms 300_000

  @doc "Start one bounded capture through the synchronized audit boundary."
  def start(conn, options \\ []) do
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "startCapture",
      fn actor, _, body ->
        with {:ok, peer_id, mode, duration_ms} <- start_input(body),
             :ok <- authorize_mode(actor, mode),
             {:ok, capture} <-
               Core.start_capture(peer_id, actor.user_id, mode, duration_ms, provider) do
          start_result(capture)
        end
      end,
      fn {:ok, capture}, operation_id -> Map.put(capture, :operation_id, operation_id) end,
      options
      |> Keyword.put(:body, :json)
      |> Keyword.put(:status, 201)
    )
  end

  @doc "Stop the active capture for its owner or an administrator through the audit boundary."
  def stop(conn, capture_id, options \\ []) do
    provider = Keyword.get(options, :provider, Core.Erlang)
    context = owner_context(conn.req_headers, capture_id, provider)

    Router.request(
      conn,
      "stopCapture",
      fn actor, _, _ ->
        with :ok <- valid_capture_id(capture_id),
             {:ok, result} <-
               Core.stop_capture(
                 capture_id,
                 actor.user_id,
                 actor.role == :administrator,
                 provider
               ) do
          stop_result(result)
        end
      end,
      fn {:ok, capture}, operation_id -> Map.put(capture, :operation_id, operation_id) end,
      Keyword.put(options, :context, context)
    )
  end

  defp start_input(
         %{
           "peer_id" => peer_id,
           "masking_mode" => mode
         } = body
       ) do
    allowed = ["peer_id", "masking_mode", "duration_ms"]

    with true <- Enum.all?(Map.keys(body), &(&1 in allowed)),
         {:ok, peer_id} <- Input.identifier(peer_id),
         {:ok, mode, duration_ms} <- capture_mode(mode, Map.fetch(body, "duration_ms")) do
      {:ok, peer_id, mode, duration_ms}
    else
      false -> {:error, :invalid_request}
      {:error, _} = failure -> failure
      _ -> {:error, :invalid_request}
    end
  end

  defp start_input(_), do: {:error, :invalid_request}

  defp capture_mode("masked", :error), do: {:ok, :masked, :undefined}

  defp capture_mode("masked", {:ok, duration})
       when is_integer(duration) and duration in 1..@maximum_duration_ms,
       do: {:ok, :masked, duration}

  defp capture_mode("unmasked_subscriber_ids", {:ok, duration})
       when is_integer(duration) and duration in 1_000..@maximum_duration_ms,
       do: {:ok, :unmasked_subscriber_ids, duration}

  defp capture_mode(_, _), do: {:error, :invalid_request}

  defp authorize_mode(%{role: :administrator}, _), do: :ok
  defp authorize_mode(_, :masked), do: :ok
  defp authorize_mode(_, _), do: {:error, :forbidden}

  defp start_result(%{
         capture_id: capture_id,
         expires_at_ms: expires_at_ms,
         masking_mode: mode
       })
       when is_binary(capture_id) and is_integer(expires_at_ms) do
    {:ok,
     %{
       capture_id: capture_id,
       expires_at_ms: expires_at_ms,
       masking_mode: mode_name(mode)
     }}
  end

  defp start_result(_), do: {:error, :invalid_response}

  defp stop_result(%{
         capture_id: capture_id,
         peer_id: peer_id,
         state: :stopped,
         bytes_written: bytes_written
       })
       when is_binary(capture_id) and is_binary(peer_id) and is_integer(bytes_written) and
              bytes_written >= 0 do
    {:ok,
     %{
       capture_id: capture_id,
       peer_id: peer_id,
       state: "stopped",
       bytes_written: bytes_written
     }}
  end

  defp stop_result(_), do: {:error, :invalid_response}

  defp owner_context(headers, capture_id, provider) do
    with :ok <- valid_capture_id(capture_id),
         {:ok, %{role: :operator}} <- Auth.authenticate(headers, provider),
         {:ok, %{owner_id: owner_id, masking_mode: mode}} <-
           Core.capture_info(capture_id, provider) do
      %{owner_id: owner_id, capture_mode: authorization_mode(mode)}
    else
      _ -> %{}
    end
  end

  defp authorization_mode(:masked), do: :masked
  defp authorization_mode(:unmasked_subscriber_ids), do: :unmasked
  defp authorization_mode(_), do: :unknown

  defp mode_name(:masked), do: "masked"
  defp mode_name(:unmasked_subscriber_ids), do: "unmasked_subscriber_ids"

  defp valid_capture_id(value) do
    if is_binary(value) and Regex.match?(@capture_id, value),
      do: :ok,
      else: {:error, :invalid_request}
  end
end
