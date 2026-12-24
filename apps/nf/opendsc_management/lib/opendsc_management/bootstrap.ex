defmodule OpenDSC.Management.Bootstrap do
  @moduledoc """
  Pure validation of cold management release settings.

  Operational documents and credentials remain F10-owned. Unknown/duplicate
  keys and invalid values are errors even when management is disabled. This
  function neither reads files nor contacts services.

  ## Configuration

  | Setting | Default | Validation |
  | --- | --- | --- |
  | `enabled` | `false` | Boolean |
  | `scheme` | `"http"` | `"http"` (plain HTTP, no Authorization headers) or `"https"` (TLS 1.3) |
  | `auth` | `"none"` | `"none"` (tokenless requests act as the anonymous viewer) or `"token"` (HTTPS and bearer token required; invalid with HTTP) |
  | `bind_address`, `port` | `127.0.0.1`, `8443` | Literal IPv4/IPv6; HTTP is loopback-only; port 1..65535 |
  | `certfile`, `keyfile` | absent | Required when enabled with `"https"`; forbidden with `"http"`; nonempty UTF-8 paths, at most 4096 bytes, no NUL |
  | `request_max_bytes`, `response_max_bytes` | `1048576` | 1..1048576 |
  | `json_max_depth`, `identifier_max_bytes` | `32`, `128` | 1..32 and 1..128 |
  | `page_size`, `page_max_size` | `50`, `100` | 1 <= size <= maximum <= 100 |
  | `core_timeout_ms` | `5000` | 100..300000 |

  All settings require management restart. `audit_timeout_ms` belongs to the
  Erlang core, not this application. TLS material (for `"https"`) and current
  credential/audit readiness are independently checked before binding. Plain
  HTTP rejects all Authorization headers; use HTTPS for authenticated requests.
  Plain HTTP is restricted to IPv4 loopback or IPv6 `::1`; non-loopback binds
  require HTTPS. With `auth` `"none"` startup does not require provisioned
  users or the audit journal, and any client that reaches the listener can
  read viewer resources.
  """

  @defaults [
    enabled: false,
    scheme: "http",
    auth: "none",
    bind_address: "127.0.0.1",
    port: 8443,
    certfile: nil,
    keyfile: nil,
    request_max_bytes: 1_048_576,
    response_max_bytes: 1_048_576,
    json_max_depth: 32,
    identifier_max_bytes: 128,
    page_size: 50,
    page_max_size: 100,
    core_timeout_ms: 5000
  ]
  @ranges [
    port: 1..65_535,
    request_max_bytes: 1..1_048_576,
    response_max_bytes: 1..1_048_576,
    json_max_depth: 1..32,
    identifier_max_bytes: 1..128,
    page_size: 1..100,
    page_max_size: 1..100,
    core_timeout_ms: 100..300_000
  ]

  @doc "Validate server-owned settings without coercion, side effects or value-bearing diagnostics."
  def validate(settings) do
    with true <- Keyword.keyword?(settings),
         keys <- Keyword.keys(settings),
         true <- Enum.all?(keys, &Keyword.has_key?(@defaults, &1)),
         true <- length(keys) == length(Enum.uniq(keys)),
         config <- Keyword.merge(@defaults, settings),
         true <- is_boolean(config[:enabled]),
         true <- valid_address?(config[:bind_address]),
         true <- Enum.all?(@ranges, fn {key, range} -> config[key] in range end),
         true <- config[:page_size] <= config[:page_max_size],
         true <- config[:scheme] in ["http", "https"],
         true <- config[:scheme] != "http" or loopback_address?(config[:bind_address]),
         true <- config[:auth] in ["none", "token"],
         true <- config[:auth] != "token" or config[:scheme] == "https",
         tls <- config[:scheme] == "https",
         true <- valid_path?(config[:certfile], config[:enabled] and tls, tls),
         true <- valid_path?(config[:keyfile], config[:enabled] and tls, tls) do
      {:ok, config}
    else
      _ -> {:error, :invalid_management_bootstrap}
    end
  end

  defp valid_address?(address) when is_binary(address) and byte_size(address) in 1..128 do
    String.valid?(address) and match?({:ok, _}, :inet.parse_address(String.to_charlist(address)))
  end

  defp valid_address?(_), do: false

  defp loopback_address?(address) do
    case :inet.parse_address(String.to_charlist(address)) do
      {:ok, {127, _, _, _}} -> true
      {:ok, {0, 0, 0, 0, 0, 0, 0, 1}} -> true
      _ -> false
    end
  end

  defp valid_path?(nil, false, _), do: true

  defp valid_path?(path, _, true) when is_binary(path) and byte_size(path) in 1..4096,
    do: String.valid?(path) and not String.contains?(path, <<0>>)

  defp valid_path?(_, _, _), do: false
end
