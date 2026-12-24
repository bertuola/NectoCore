defmodule OpenDSC.Management.TLS do
  @moduledoc """
  Bounded cold TLS-material validation without starting a listener.

  Produces HTTPS-only Bandit options for the closed management router.
  Application startup must still validate credential/audit prerequisites
  before using them; this helper does not enable the application or dispatch.
  TLS 1.3 follows RFC 8446. Leaf validity follows RFC 5280 section 4.1.2.5.
  Clients remain responsible for trust-chain and hostname verification.

  ## Configuration

  Trusted bootstrap options are literal `bind_address` (default `127.0.0.1`),
  `port` (1..65535, default 8443), and required `certfile`/`keyfile` paths.
  Paths are bounded to 4096 bytes. PEM files must be regular single-link files
  of at most 65536 bytes, not symlinks; the unencrypted key must have no group
  or other permissions. Install them in protected operator-owned directories.
  A chain contains at most 16 certificates. The leaf must be currently valid
  and its public key must verify a signature made with the configured key.
  No key bytes, decode errors or exception payloads enter returned diagnostics.
  All settings are cold; changing them requires restarting management.
  """

  import Bitwise
  require Record

  Record.defrecordp(
    :certificate,
    :Certificate,
    Record.extract(:Certificate, from_lib: "public_key/include/OTP-PUB-KEY.hrl")
  )

  Record.defrecordp(
    :tbs_certificate,
    :TBSCertificate,
    Record.extract(:TBSCertificate, from_lib: "public_key/include/OTP-PUB-KEY.hrl")
  )

  Record.defrecordp(
    :validity,
    :Validity,
    Record.extract(:Validity, from_lib: "public_key/include/OTP-PUB-KEY.hrl")
  )

  @keys [:bind_address, :port, :certfile, :keyfile]
  @maximum_pem 65_536
  @challenge "OpenDSC management TLS key validation"

  @doc "Return validated HTTPS-only options or a bounded explicit bootstrap/TLS failure."
  def options(settings) do
    with true <- valid_settings?(settings),
         address <- Keyword.get(settings, :bind_address, "127.0.0.1"),
         port <- Keyword.get(settings, :port, 8443),
         true <- is_binary(address) and byte_size(address) <= 128 and String.valid?(address),
         {:ok, ip} <- :inet.parse_address(String.to_charlist(address)),
         true <- is_integer(port) and port >= 1 and port <= 65_535 do
      material_options(settings, ip, port)
    else
      _ -> {:error, :invalid_management_bootstrap}
    end
  end

  defp valid_settings?(settings) do
    Keyword.keyword?(settings) and
      Enum.all?(Keyword.keys(settings), &(&1 in @keys)) and
      length(Keyword.keys(settings)) == length(Enum.uniq(Keyword.keys(settings)))
  end

  defp material_options(settings, ip, port) do
    certfile = settings[:certfile]
    keyfile = settings[:keyfile]

    with {:ok, cert_pem} <- read_pem(certfile, false),
         {:ok, key_pem} <- read_pem(keyfile, true),
         true <- valid_material?(cert_pem, key_pem) do
      {:ok,
       [
         scheme: :https,
         ip: ip,
         port: port,
         certfile: certfile,
         keyfile: keyfile,
         plug: OpenDSC.Management.Router,
         startup_log: false,
         thousand_island_options: [
           transport_options: [versions: [:"tlsv1.3"], session_tickets: :disabled]
         ]
       ]}
    else
      _ -> {:error, :invalid_management_tls}
    end
  end

  defp read_pem(path, private?) when is_binary(path) and byte_size(path) in 1..4096 do
    with true <- String.valid?(path) and not String.contains?(path, <<0>>),
         {:ok, stat} <- File.lstat(path),
         true <- stat.type == :regular and stat.links == 1 and stat.size in 1..@maximum_pem,
         true <- not private? or (stat.mode &&& 0o077) == 0,
         {:ok, bytes} <- File.open(path, [:read, :binary], &IO.binread(&1, @maximum_pem + 1)),
         true <- is_binary(bytes) and byte_size(bytes) in 1..@maximum_pem do
      {:ok, bytes}
    else
      _ -> :error
    end
  end

  defp read_pem(_, _), do: :error

  defp valid_material?(certificate_pem, key_pem) do
    try do
      entries = :public_key.pem_decode(certificate_pem)
      [{:Certificate, der, :not_encrypted} | _] = entries

      true =
        length(entries) <= 16 and
          Enum.all?(entries, &match?({:Certificate, _, :not_encrypted}, &1))

      [key_entry] = :public_key.pem_decode(key_pem)
      {_, _, :not_encrypted} = key_entry
      key = :public_key.pem_entry_decode(key_entry)
      tbs = :public_key.pkix_decode_cert(der, :plain) |> certificate(:tbsCertificate)
      spki = tbs_certificate(tbs, :subjectPublicKeyInfo)
      public_der = :public_key.der_encode(:SubjectPublicKeyInfo, spki)
      public = :public_key.pem_entry_decode({:SubjectPublicKeyInfo, public_der, :not_encrypted})
      digest = digest(public)
      signature = :public_key.sign(@challenge, digest, key)
      period = tbs_certificate(tbs, :validity)
      now = :calendar.datetime_to_gregorian_seconds(:calendar.universal_time())

      time(validity(period, :notBefore)) <= now and
        now <= time(validity(period, :notAfter)) and
        :public_key.verify(@challenge, digest, signature, public)
    rescue
      _ -> false
    catch
      :exit, _ -> false
      :throw, _ -> false
    end
  end

  defp digest({_, {:namedCurve, oid}}) when oid in [{1, 3, 101, 112}, {1, 3, 101, 113}],
    do: :none

  defp digest(_), do: :sha256

  defp time({:utcTime, value}) do
    <<year::binary-size(2), rest::binary>> = List.to_string(value)
    century = if String.to_integer(year) >= 50, do: "19", else: "20"
    timestamp(century <> year <> rest)
  end

  defp time({:generalTime, value}), do: timestamp(List.to_string(value))

  defp timestamp(value) do
    <<year::binary-size(4), month::binary-size(2), day::binary-size(2), hour::binary-size(2),
      minute::binary-size(2), second::binary-size(2), "Z">> = value

    date = {String.to_integer(year), String.to_integer(month), String.to_integer(day)}
    clock = {String.to_integer(hour), String.to_integer(minute), String.to_integer(second)}
    true = :calendar.valid_date(date)
    {h, m, s} = clock
    true = h in 0..23 and m in 0..59 and s in 0..59
    :calendar.datetime_to_gregorian_seconds({date, clock})
  end
end
