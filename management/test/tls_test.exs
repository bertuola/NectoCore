defmodule OpenDSC.Management.TLSTest do
  use ExUnit.Case, async: false
  use ExUnitProperties
  import OpenDSC.Management.TestCertificates, only: [certificate: 5, certificate: 6]

  alias OpenDSC.Management.TLS
  alias OpenDSC.Management.Application, as: ManagementApplication

  defmodule Ready do
    def prepare_management, do: :ok
    def management_readiness, do: :ok
    def status, do: raise("management must not redefine Diameter readiness")
  end

  defmodule Unprovisioned do
    def prepare_management, do: {:error, :management_not_provisioned}
    def management_readiness, do: {:error, :management_not_provisioned}
  end

  defmodule UnavailableAudit do
    def prepare_management, do: {:error, :management_audit_unavailable}
    def management_readiness, do: {:error, :management_audit_unavailable}
  end

  defmodule Slow do
    def prepare_management, do: Process.sleep(1000)
  end

  defmodule Confirming do
    def prepare_management do
      Agent.get_and_update(__MODULE__, fn
        [:starting | remaining] -> {{:error, :management_authority_starting}, remaining}
        [] -> {:ok, []}
      end)
    end
  end

  defmodule AwaitingConfirmation do
    def prepare_management, do: {:error, :management_authority_starting}
  end

  defmodule Exploding do
    def prepare_management, do: raise("synthetic-secret-provider-error")
  end

  defmodule Exiting do
    def prepare_management, do: exit({:private, "synthetic-secret-provider-error"})
  end

  defmodule Throwing do
    def prepare_management, do: throw("synthetic-secret-provider-error")
  end

  defmodule InvalidReply do
    def prepare_management, do: {:error, "synthetic-secret-provider-error"}
  end

  defmodule Authority do
    def prepare_management, do: :ok
    def management_readiness, do: Agent.get(__MODULE__, & &1)
  end

  @moduletag :tmp_dir
  @moduletag :capture_log
  @curve {:namedCurve, {1, 2, 840, 10_045, 3, 1, 7}}

  setup_all do
    {:ok, _} = Application.ensure_all_started(:ssl)
    {:ok, _} = Application.ensure_all_started(:bandit)
    :ok
  end

  setup %{tmp_dir: directory} do
    Process.flag(:trap_exit, true)
    root = :public_key.pkix_test_root_cert(~c"OpenDSC management test CA", key: @curve)
    today = Date.utc_today()
    files = certificate(directory, "server", root, Date.add(today, -1), Date.add(today, 30))
    %{files: files, root: root}
  end

  test "rejects invalid addresses, ports and missing TLS material", %{files: files} do
    for options <- [
          [],
          [certfile: files[:certfile]],
          Keyword.put(files, :bind_address, "localhost"),
          Keyword.put(files, :bind_address, "127.0.0.1\n"),
          Keyword.put(files, :bind_address, <<255>>),
          Keyword.put(files, :port, 0),
          Keyword.put(files, :port, 65_536),
          Keyword.put(files, :port, "8443"),
          Keyword.put(files, :scheme, :http)
        ] do
      assert {:error, _} = TLS.options(options)
    end
  end

  test "accepts matching RSA and Ed25519 material as well as ECDSA",
       %{root: root, tmp_dir: directory} do
    today = Date.utc_today()

    for {name, key} <- [
          {"rsa", {:rsa, 2048, 65_537}},
          {"ed25519", {:namedCurve, {1, 3, 101, 112}}}
        ] do
      files = certificate(directory, name, root, Date.add(today, -1), Date.add(today, 30), key)
      assert {:ok, _} = TLS.options(files)
    end
  end

  property "malformed address bytes produce bounded validation failures", %{files: files} do
    check all(address <- binary(max_length: 128), max_runs: 200) do
      result = TLS.options(Keyword.put(files, :bind_address, address))
      assert match?({:ok, _}, result) or result == {:error, :invalid_management_bootstrap}
    end
  end

  property "arbitrary PEM bytes never escape as decoder exceptions", %{files: files} do
    originals = Map.new(files, fn {field, path} -> {field, File.read!(path)} end)

    check all(bytes <- binary(max_length: 1024), max_runs: 200) do
      for field <- [:certfile, :keyfile] do
        for {reference, pem} <- originals, do: File.write!(files[reference], pem)
        File.write!(files[field], bytes)
        assert TLS.options(files) == {:error, :invalid_management_tls}
      end
    end
  end

  test "rejects readable but mismatched, expired and not-yet-valid certificates",
       %{files: files, root: root, tmp_dir: directory} do
    today = Date.utc_today()
    other = certificate(directory, "other", root, Date.add(today, -1), Date.add(today, 30))
    expired = certificate(directory, "expired", root, Date.add(today, -3), Date.add(today, -2))
    future = certificate(directory, "future", root, Date.add(today, 2), Date.add(today, 3))

    for options <- [
          Keyword.put(files, :keyfile, other[:keyfile]),
          expired,
          future
        ] do
      assert TLS.options(options) == {:error, :invalid_management_tls}
    end
  end

  test "requires a protected regular private key and bounded valid PEM", %{files: files} do
    keyfile = files[:keyfile]
    File.chmod!(keyfile, 0o644)
    assert TLS.options(files) == {:error, :invalid_management_tls}
    File.chmod!(keyfile, 0o600)
    File.ln_s!(keyfile, keyfile <> ".link")
    on_exit(fn -> File.rm!(keyfile <> ".link") end)

    assert TLS.options(Keyword.put(files, :keyfile, keyfile <> ".link")) ==
             {:error, :invalid_management_tls}

    File.write!(files[:certfile], String.duplicate("x", 65_537))
    assert TLS.options(files) == {:error, :invalid_management_tls}
    File.write!(files[:certfile], "not a certificate")
    assert TLS.options(files) == {:error, :invalid_management_tls}
  end

  test "serves the authenticated router over verified TLS and never answers plaintext HTTP",
       %{files: files, root: root} do
    assert {:ok, options} = TLS.options(files)
    server = start_supervised!({Bandit, Keyword.put(options, :port, 0)})
    assert {:ok, {{127, 0, 0, 1}, port}} = ThousandIsland.listener_info(server)

    assert {:ok, socket} =
             :ssl.connect(
               {127, 0, 0, 1},
               port,
               [
                 :binary,
                 active: false,
                 verify: :verify_peer,
                 cacerts: [root.cert],
                 server_name_indication: ~c"localhost",
                 versions: [:"tlsv1.3"]
               ],
               5000
             )

    try do
      :ok =
        :ssl.send(
          socket,
          "GET /v1/health/live HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n"
        )

      response = response(socket, System.monotonic_time(:millisecond) + 5000, "")
      assert response =~ "HTTP/1.1 503"
      assert response =~ "application/problem+json"
      assert response =~ "audit_unavailable"
    after
      :ssl.close(socket)
    end

    {:ok, plaintext} = :gen_tcp.connect({127, 0, 0, 1}, port, [:binary, active: false], 5000)

    try do
      :ok = :gen_tcp.send(plaintext, "GET /v1/health/live HTTP/1.1\r\nHost: localhost\r\n\r\n")

      case :gen_tcp.recv(plaintext, 0, 5000) do
        {:error, :closed} -> :ok
        {:ok, <<21, _::binary>>} -> :ok
        unexpected -> flunk("expected TLS alert/closure, received #{inspect(unexpected)}")
      end
    after
      :gen_tcp.close(plaintext)
    end
  end

  test "application starts only HTTPS after prerequisites and preserves peer authentication",
       %{files: files, root: root} do
    port = unused_port()
    settings = Keyword.merge(files, enabled: true, scheme: "https", auth: "token", port: port)

    supervisor =
      start_supervised!(%{
        id: :management_application,
        start: {ManagementApplication, :start_link, [settings, Ready]},
        type: :supervisor
      })

    assert ManagementApplication.readiness() == :ok
    assert Supervisor.which_children(supervisor) |> Enum.any?(&match?({:listener, _, _, _}, &1))
    assert :opendsc.status() == {:error, :not_started}

    assert {:ok, socket} = verified_connect(port, root.cert)

    :ok =
      :ssl.send(
        socket,
        "GET /v1/peers/status HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n"
      )

    assert response(socket, System.monotonic_time(:millisecond) + 5000, "") =~
             "audit_unavailable"

    :ssl.close(socket)

    assert {:error, _} =
             :ssl.connect(
               {127, 0, 0, 1},
               port,
               [
                 :binary,
                 active: false,
                 verify: :verify_peer,
                 cacerts: [],
                 server_name_indication: ~c"localhost"
               ],
               5000
             )

    {:ok, plaintext} = :gen_tcp.connect({127, 0, 0, 1}, port, [:binary, active: false], 5000)
    :ok = :gen_tcp.send(plaintext, "GET /v1/peers/status HTTP/1.1\r\nHost: localhost\r\n\r\n")

    case :gen_tcp.recv(plaintext, 0, 5000) do
      {:error, reason} when reason in [:closed, :econnreset] -> :ok
      {:ok, <<21, _::binary>>} -> :ok
      unexpected -> flunk("expected TLS alert/closure, received #{inspect(unexpected)}")
    end

    :gen_tcp.close(plaintext)
  end

  test "application starts plain HTTP by default without TLS material" do
    port = unused_port()

    supervisor =
      start_supervised!(%{
        id: :management_application,
        start: {ManagementApplication, :start_link, [[enabled: true, port: port], Ready]},
        type: :supervisor
      })

    assert ManagementApplication.readiness() == :ok
    assert Supervisor.which_children(supervisor) |> Enum.any?(&match?({:listener, _, _, _}, &1))

    {:ok, plain} = :gen_tcp.connect({127, 0, 0, 1}, port, [:binary, active: false], 5000)

    try do
      :ok =
        :gen_tcp.send(
          plain,
          "GET /v1/peers/status HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n"
        )

      response = plain_response(plain, System.monotonic_time(:millisecond) + 5000, "")
      assert response =~ "HTTP/1.1 503"
      assert response =~ "core_unavailable"
      refute response =~ "authentication_failed"
    after
      :gen_tcp.close(plain)
    end

    {:ok, plain} = :gen_tcp.connect({127, 0, 0, 1}, port, [:binary, active: false], 5000)

    try do
      :ok =
        :gen_tcp.send(
          plain,
          "POST /v1/backups HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n" <>
            "Content-Length: 0\r\n\r\n"
        )

      response = plain_response(plain, System.monotonic_time(:millisecond) + 5000, "")
      assert response =~ "HTTP/1.1 503"
      assert response =~ "audit_unavailable"
    after
      :gen_tcp.close(plain)
    end
  end

  test "plain HTTP cannot bind beyond loopback" do
    port = unused_port()

    assert {:error, :invalid_management_bootstrap} =
             ManagementApplication.start_link(
               [enabled: true, bind_address: "0.0.0.0", port: port],
               Ready
             )

    refute Process.whereis(OpenDSC.Management.Supervisor)
    assert {:error, :econnrefused} = :gen_tcp.connect({127, 0, 0, 1}, port, [:binary], 1000)
  end

  test "auth none starts without provisioned users or audit, auth token does not" do
    for provider <- [Unprovisioned, UnavailableAudit] do
      port = unused_port()

      supervisor =
        start_supervised!(%{
          id: :management_application,
          start: {ManagementApplication, :start_link, [[enabled: true, port: port], provider]},
          type: :supervisor
        })

      assert ManagementApplication.readiness() == :ok
      assert Supervisor.which_children(supervisor) |> Enum.any?(&match?({:listener, _, _, _}, &1))
      stop_supervised!(:management_application)

      assert {:error, _} =
               ManagementApplication.start_link(
                 [enabled: true, auth: "token", port: unused_port()],
                 provider
               )
    end
  end

  test "cold transport deadline closes incomplete HTTP requests", %{files: files, root: root} do
    port = unused_port()

    settings =
      Keyword.merge(files, enabled: true, scheme: "https", port: port, core_timeout_ms: 100)

    start_supervised!(%{
      id: :management_application,
      start: {ManagementApplication, :start_link, [settings, Ready]},
      type: :supervisor
    })

    {:ok, socket} = verified_connect(port, root.cert)

    try do
      :ok = :ssl.send(socket, "GET /v1/peers/status HTTP/1.1\r\nHost: localhost")
      received = response(socket, System.monotonic_time(:millisecond) + 2000, "")
      assert received == "" or received =~ "HTTP/1.1 408"
      assert ManagementApplication.readiness() == :ok
    after
      :ssl.close(socket)
    end
  end

  test "no listener survives failed, timed-out or exceptional prerequisites", %{files: files} do
    for {provider, expected} <- [
          {Unprovisioned, :management_not_provisioned},
          {UnavailableAudit, :management_audit_unavailable},
          {Slow, :management_prerequisite_timeout},
          {AwaitingConfirmation, :management_prerequisite_timeout},
          {Exploding, :management_prerequisite_failure},
          {Exiting, :management_prerequisite_failure},
          {Throwing, :management_prerequisite_failure},
          {InvalidReply, :management_prerequisite_failure}
        ] do
      port = unused_port()

      settings =
        Keyword.merge(files,
          enabled: true,
          scheme: "https",
          auth: "token",
          port: port,
          core_timeout_ms: 100
        )

      assert {:error, ^expected} = ManagementApplication.start_link(settings, provider)
      refute Process.whereis(OpenDSC.Management.Supervisor)
      refute Process.whereis(OpenDSC.Management.Runtime)

      assert {:error, :econnrefused} =
               :gen_tcp.connect({127, 0, 0, 1}, port, [:binary, active: false], 1000)
    end
  end

  test "enabled startup waits for core authority confirmation before binding", %{files: files} do
    start_supervised!(%{
      id: Confirming,
      start: {Agent, :start_link, [fn -> [:starting, :starting] end, [name: Confirming]]}
    })

    port = unused_port()
    settings = Keyword.merge(files, enabled: true, scheme: "https", port: port)

    start_supervised!(%{
      id: :management_application,
      start: {ManagementApplication, :start_link, [settings, Confirming]},
      type: :supervisor
    })

    assert {:ok, socket} = :gen_tcp.connect({127, 0, 0, 1}, port, [:binary, active: false], 1000)
    :gen_tcp.close(socket)
  end

  test "enabled production startup never bypasses unavailable F10 authority", %{files: files} do
    settings = Keyword.merge(files, enabled: true, scheme: "https", port: unused_port())

    assert {:error, :management_authentication_unavailable} =
             ManagementApplication.start_link(settings)
  end

  test "readiness rechecks current authority and audit availability", %{files: files} do
    start_supervised!(%{
      id: :authority,
      start: {Agent, :start_link, [fn -> :ok end, [name: Authority]]}
    })

    settings =
      Keyword.merge(files, enabled: true, scheme: "https", auth: "token", port: unused_port())

    start_supervised!(%{
      id: :management_application,
      start: {ManagementApplication, :start_link, [settings, Authority]},
      type: :supervisor
    })

    assert ManagementApplication.readiness() == :ok

    for reason <- [:management_authentication_unavailable, :management_audit_unavailable] do
      Agent.update(Authority, fn _ -> {:error, reason} end)
      assert ManagementApplication.readiness() == {:error, reason}
      assert :opendsc.status() == {:error, :not_started}
    end
  end

  test "invalid TLS and occupied bind prevent application enablement", %{files: files} do
    bad =
      Keyword.merge(files,
        enabled: true,
        scheme: "https",
        port: unused_port(),
        keyfile: "missing-key"
      )

    assert {:error, :invalid_management_tls} = ManagementApplication.start_link(bad, Exploding)
    {:ok, occupied} = :gen_tcp.listen(0, ip: {127, 0, 0, 1})
    {:ok, {_, port}} = :inet.sockname(occupied)

    try do
      settings = Keyword.merge(files, enabled: true, scheme: "https", port: port)

      assert {:error, :management_listener_unavailable} =
               ManagementApplication.start_link(settings, Ready)

      refute Process.whereis(OpenDSC.Management.Supervisor)
      refute Process.whereis(OpenDSC.Management.Runtime)
    after
      :gen_tcp.close(occupied)
    end
  end

  defp plain_response(socket, deadline, accumulated) do
    case :gen_tcp.recv(socket, 0, max(0, deadline - System.monotonic_time(:millisecond))) do
      {:ok, data} -> plain_response(socket, deadline, accumulated <> data)
      {:error, :closed} -> accumulated
    end
  end

  defp unused_port do
    {:ok, socket} = :gen_tcp.listen(0, ip: {127, 0, 0, 1})
    {:ok, {_, port}} = :inet.sockname(socket)
    :ok = :gen_tcp.close(socket)
    port
  end

  defp verified_connect(port, ca) do
    :ssl.connect(
      {127, 0, 0, 1},
      port,
      [
        :binary,
        active: false,
        verify: :verify_peer,
        cacerts: [ca],
        server_name_indication: ~c"localhost",
        versions: [:"tlsv1.3"]
      ],
      5000
    )
  end

  defp response(socket, deadline, accumulated) do
    assert byte_size(accumulated) < 16_384
    remaining = max(0, deadline - System.monotonic_time(:millisecond))
    assert remaining > 0

    case :ssl.recv(socket, 0, remaining) do
      {:ok, bytes} -> response(socket, deadline, accumulated <> bytes)
      {:error, :closed} -> accumulated
      error -> flunk("TLS response failed: #{inspect(error)}")
    end
  end
end
