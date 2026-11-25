defmodule OpenDSC.Management.Client do
  @moduledoc """
  Management REST client over plain HTTP or HTTPS, without direct core operations.

  The URL scheme selects the transport and must match the server listener. For
  HTTPS, OTP performs certificate/hostname verification with system roots and an
  optional additional CA bundle. Plain HTTP is tokenless only; a configured
  bearer credential is rejected before connecting. Redirects and Retry-After retries are disabled.
  Mint sends the encoded request target unchanged on one passive HTTP/1
  connection with a single deadline. Closing a timed-out connection does not
  prove a submitted mutation was not applied.

  ## Configuration

  | Field | Contract |
  | --- | --- |
  | `base_url` | HTTP or HTTPS URL without userinfo, query or fragment; HTTP cannot use credentials |
  | `ca_cert` | Optional bounded PEM certificate bundle; HTTPS only |
  | `token_file` | Protected source; otherwise `OPENDSC_TOKEN`; with neither, no Authorization header is sent |
  | `expected_version` | Optional positive version sent as strong If-Match |
  | `timeout_ms` | 100..300000, default 5000 |

  Requests/results are limited to 1 MiB and JSON depth 32. Mint bounds parsing
  of response headers, status and chunk-size lines. Bodies and failures are never logged. Explicit
  `environment_token` options isolate tests, not command-line token arguments.
  """
  alias OpenDSC.Management.{Input, Output}
  alias OpenDSC.Management.Client.{Credentials, Problem}
  alias Mint.HTTP1
  @maximum 1_048_576
  @maximum_headers 10_240
  @doc "Validate a transport origin/prefix without reading credentials or performing I/O."
  def endpoint(value) when is_binary(value) and byte_size(value) in 1..4096 do
    with true <- String.valid?(value) and not Regex.match?(~r/[\x00-\x20\x7f]/, value),
         {:ok,
          %{scheme: scheme, host: host, port: port, userinfo: nil, query: nil, fragment: nil} =
            uri} <- URI.new(value),
         true <- scheme in ["http", "https"],
         true <- is_binary(host) and byte_size(host) > 0 and port in 1..65535 do
      {:ok, uri}
    else
      _ -> {:error, :invalid_request}
    end
  end

  def endpoint(_), do: {:error, :invalid_request}

  @doc "Execute one fixed REST request; never redirect, replay, print or inspect sensitive failures."
  def request(config, command, options \\ []) when is_map(config) and is_map(command) do
    options = Keyword.validate!(options, environment_token: System.get_env("OPENDSC_TOKEN"))
    timeout = Map.get(config, :timeout_ms, 5000)

    with {:ok, origin} <- endpoint(config[:base_url]),
         true <- is_integer(timeout) and timeout in 100..300_000,
         true <- command[:method] in [:get, :post, :put, :delete, :patch],
         true <-
           is_binary(command[:path]) and String.valid?(command.path) and
             String.starts_with?(command.path, "/v1/") and
             not Regex.match?(~r/[\x00-\x20\x7f]/, command.path),
         {:ok, body} <- body(command[:body]),
         {:ok, headers} <- headers(config),
         {:ok, token} <- credential(config, options[:environment_token]),
         :ok <- validate_credential_transport(origin.scheme, token),
         {:ok, ssl} <- transport_options(origin.scheme, config[:ca_cert]),
         :ok <- start_transport() do
      content_type =
        if command.method == :patch, do: "application/merge-patch+json", else: "application/json"

      headers = [{"content-type", content_type} | headers]
      headers = if token, do: [{"authorization", "Bearer " <> token} | headers], else: headers

      path = String.trim_trailing(origin.path || "", "/") <> command.path
      perform(origin, command.method, path, headers, body, ssl, timeout, token)
    else
      {:error, :invalid_credentials} ->
        failure("authentication_failed", 401, "not_applied")

      {:error, :credential_source_unavailable} ->
        failure("core_unavailable", 503, "not_applied")

      {:error, reason} when reason in [:invalid_tls, :transport_unavailable] ->
        failure("core_unavailable", 503, "not_applied")

      {:error, :response_too_large} ->
        failure("body_too_large", 413, "not_applied")

      _ ->
        failure("invalid_input", 400, "not_applied")
    end
  end

  defp credential(config, environment_token) do
    case Credentials.load(config, environment_token) do
      {:error, :credentials_required} -> {:ok, nil}
      result -> result
    end
  end

  defp validate_credential_transport("http", nil), do: :ok
  defp validate_credential_transport("http", _token), do: {:error, :invalid_request}
  defp validate_credential_transport("https", _token), do: :ok

  defp start_transport do
    with {:ok, _} <- Application.ensure_all_started(:ssl),
         {:ok, _} <- Application.ensure_all_started(:mint) do
      :ok
    else
      {:error, _} -> {:error, :transport_unavailable}
    end
  end

  defp body(nil), do: {:ok, ""}

  defp body(value) when is_map(value) do
    with {:ok, encoded} <- Output.encode(value), do: {:ok, IO.iodata_to_binary(encoded)}
  end

  defp body(_), do: {:error, :invalid_request}

  defp headers(config) do
    common = [
      {"accept", "application/json, application/problem+json"},
      {"connection", "close"}
    ]

    case config[:expected_version] do
      nil ->
        {:ok, common}

      version when is_integer(version) and version > 0 ->
        value = Integer.to_string(version)

        if byte_size(value) <= 126,
          do: {:ok, [{"if-match", "\"" <> value <> "\""} | common]},
          else: {:error, :invalid_request}

      _ ->
        {:error, :invalid_request}
    end
  end

  defp transport_options("http", nil), do: {:ok, []}
  defp transport_options("http", _), do: {:error, :invalid_request}
  defp transport_options("https", path), do: ssl_options(path)

  defp ssl_options(path) do
    with {:ok, extra} <- certificates(path) do
      try do
        {:ok,
         [
           verify: :verify_peer,
           cacerts: :public_key.cacerts_get() ++ extra,
           customize_hostname_check: [
             match_fun: :public_key.pkix_verify_hostname_match_fun(:https)
           ],
           versions: [:"tlsv1.3", :"tlsv1.2"]
         ]}
      catch
        :error, _ -> {:error, :invalid_tls}
      end
    end
  end

  defp certificates(nil), do: {:ok, []}

  defp certificates(path) when is_binary(path) do
    case :file.open(path, [:read, :binary, :raw]) do
      {:ok, device} ->
        result = :file.read(device, @maximum + 1)
        closed = :file.close(device)

        with {:ok, bytes} when byte_size(bytes) <= @maximum <- result,
             :ok <- closed do
          decode_certificates(bytes)
        else
          _ -> {:error, :invalid_tls}
        end

      {:error, _} ->
        {:error, :invalid_tls}
    end
  end

  defp certificates(_), do: {:error, :invalid_tls}

  defp decode_certificates(bytes) do
    try do
      entries = :public_key.pem_decode(bytes)

      if entries != [] and Enum.all?(entries, &match?({:Certificate, _, :not_encrypted}, &1)) do
        certs =
          Enum.map(entries, fn {:Certificate, der, :not_encrypted} ->
            :public_key.pkix_decode_cert(der, :otp)
            der
          end)

        {:ok, certs}
      else
        {:error, :invalid_tls}
      end
    catch
      :error, _ -> {:error, :invalid_tls}
    end
  end

  defp perform(origin, method, path, headers, body, ssl, timeout, token) do
    deadline = System.monotonic_time(:millisecond) + timeout

    try do
      options = [
        mode: :passive,
        log: false,
        max_header_list_size: @maximum_headers,
        transport_opts: ssl ++ [timeout: timeout, send_timeout: timeout, send_timeout_close: true]
      ]

      case HTTP1.connect(
             String.to_existing_atom(origin.scheme),
             origin.host,
             origin.port,
             options
           ) do
        {:ok, connection} ->
          try do
            with timeout when timeout > 0 <- remaining(deadline),
                 :ok <- set_send_timeout(origin.scheme, connection, timeout),
                 {:ok, connection, reference} <-
                   HTTP1.request(
                     connection,
                     method |> Atom.to_string() |> String.upcase(),
                     path,
                     headers,
                     body
                   ) do
              collect(connection, reference, deadline, token, %{
                status: nil,
                headers: [],
                header_bytes: 0,
                chunks: [],
                bytes: 0
              })
            else
              {:error, _, reason} -> transport_failure(reason)
              _ -> transport_failure(:timeout)
            end
          after
            HTTP1.close(connection)
          end

        {:error, reason} ->
          transport_failure(reason)
      end
    catch
      _, _ -> failure("operation_uncertain", 504, "uncertain")
    end
  end

  defp set_send_timeout("https", connection, timeout),
    do: :ssl.setopts(HTTP1.get_socket(connection), send_timeout: timeout)

  defp set_send_timeout("http", connection, timeout),
    do: :inet.setopts(HTTP1.get_socket(connection), send_timeout: timeout)

  defp remaining(deadline), do: max(0, deadline - System.monotonic_time(:millisecond))

  defp collect(connection, reference, deadline, token, state) do
    case remaining(deadline) do
      0 ->
        transport_failure(:timeout)

      timeout ->
        case HTTP1.recv(connection, 0, timeout) do
          {:ok, connection, events} ->
            case events(events, reference, state) do
              {:more, state} ->
                collect(connection, reference, deadline, token, state)

              {:done, state} ->
                response(
                  state.status,
                  state.headers,
                  state.chunks |> Enum.reverse() |> IO.iodata_to_binary(),
                  token
                )

              {:error, reason} ->
                transport_failure(reason)
            end

          {:error, _, reason, _} ->
            transport_failure(reason)
        end
    end
  end

  defp events(events, reference, state) do
    Enum.reduce_while(events, {:more, state}, fn event, {:more, state} ->
      case event do
        {:status, ^reference, status} ->
          {:cont, {:more, %{state | status: status, headers: []}}}

        {:headers, ^reference, headers} ->
          size =
            Enum.reduce(headers, state.header_bytes, fn {key, value}, size ->
              size + byte_size(key) + byte_size(value) + 4
            end)

          if size > @maximum_headers do
            {:halt, {:error, :response_too_large}}
          else
            {:cont, {:more, %{state | headers: state.headers ++ headers, header_bytes: size}}}
          end

        {:data, ^reference, bytes} ->
          size = state.bytes + byte_size(bytes)

          if size > @maximum do
            {:halt, {:error, :response_too_large}}
          else
            {:cont, {:more, %{state | chunks: [bytes | state.chunks], bytes: size}}}
          end

        {:done, ^reference} ->
          {:halt, {:done, state}}

        {:error, ^reference, reason} ->
          {:halt, {:error, reason}}
      end
    end)
  end

  defp transport_failure(:response_too_large), do: failure("result_too_large", 502, "uncertain")

  defp transport_failure(%Mint.HTTPError{reason: {:max_header_list_size_exceeded, _, _}}),
    do: failure("result_too_large", 502, "uncertain")

  defp transport_failure(_), do: failure("operation_uncertain", 504, "uncertain")

  defp response(status, headers, bytes, token) do
    type =
      Enum.find_value(headers, "", fn {key, value} ->
        if String.downcase(to_string(key)) == "content-type", do: to_string(value)
      end)
      |> String.split(";", parts: 2)
      |> hd()
      |> String.trim()
      |> String.downcase()

    cond do
      byte_size(bytes) > @maximum ->
        failure("result_too_large", 502, "uncertain")

      is_binary(token) and String.contains?(bytes, token) ->
        failure("operation_failed", 502, "uncertain")

      status in 200..299 and type == "application/json" ->
        case Input.json(bytes) do
          {:ok, document} -> {:ok, %{status: status, body: document}}
          _ -> failure("operation_failed", 502, "uncertain")
        end

      status in 400..599 and type == "application/problem+json" ->
        problem(status, bytes)

      true ->
        failure("operation_failed", 502, "uncertain")
    end
  end

  defp problem(status, bytes) do
    with {:ok, document} <- Input.json(bytes),
         {:ok, projected} <- Problem.project(status, document) do
      {:error, projected}
    else
      _ -> failure("operation_failed", 502, "uncertain")
    end
  end

  defp failure(code, status, outcome),
    do: {:error, %{"code" => code, "status" => status, "outcome" => outcome}}
end
