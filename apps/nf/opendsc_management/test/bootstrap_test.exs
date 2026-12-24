defmodule OpenDSC.Management.BootstrapTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias OpenDSC.Management.Bootstrap

  test "validates the complete cold configuration without accessing TLS or core services" do
    assert {:ok, disabled} = Bootstrap.validate([])
    refute disabled[:enabled]
    assert disabled[:scheme] == "http"
    assert disabled[:auth] == "none"
    assert {:error, :invalid_management_bootstrap} = Bootstrap.validate(auth: "token")
    assert {:ok, [_ | _]} = Bootstrap.validate(auth: "token", scheme: "https")
    assert disabled[:port] == 8443
    assert {:ok, plain} = Bootstrap.validate(enabled: true)
    assert plain[:scheme] == "http"
    refute plain[:certfile]
    assert disabled[:core_timeout_ms] == 5000

    assert {:ok, settings} =
             Bootstrap.validate(
               enabled: true,
               scheme: "https",
               bind_address: "::1",
               port: 9443,
               certfile: "/protected/server.pem",
               keyfile: "/protected/server.key",
               request_max_bytes: 4096,
               response_max_bytes: 8192,
               json_max_depth: 8,
               identifier_max_bytes: 64,
               page_size: 10,
               page_max_size: 20,
               core_timeout_ms: 1000
             )

    assert settings[:page_size] == 10
  end

  test "rejects misspelled, duplicated, misplaced and inconsistent settings" do
    for settings <- [
          [enabled: "false"],
          [enabled: false, enabled: true],
          [enable: false],
          [audit_timeout_ms: 5000],
          [provider: __MODULE__],
          [page_size: 51, page_max_size: 50],
          [bind_address: "localhost"],
          [port: 0],
          [request_max_bytes: 1_048_577],
          [response_max_bytes: 0],
          [json_max_depth: 33],
          [identifier_max_bytes: 129],
          [core_timeout_ms: 99],
          [enabled: true, scheme: "https"],
          [enabled: true, certfile: "/protected/server.pem", keyfile: "/protected/server.key"],
          [scheme: "ftp"],
          [scheme: :https],
          [auth: "basic"],
          [auth: :none],
          [scheme: "http", auth: "token"],
          [certfile: <<255>>],
          [keyfile: "key" <> <<0>>],
          %{},
          nil
        ] do
      assert {:error, :invalid_management_bootstrap} = Bootstrap.validate(settings)
    end
  end

  test "plain HTTP is limited to loopback addresses" do
    for address <- ["127.0.0.1", "127.255.0.1", "::1"] do
      assert {:ok, config} = Bootstrap.validate(scheme: "http", bind_address: address)
      assert config[:bind_address] == address
    end

    for address <- ["0.0.0.0", "10.8.4.58", "::", "2001:db8::1"] do
      assert {:error, :invalid_management_bootstrap} =
               Bootstrap.validate(scheme: "http", bind_address: address)
    end

    assert {:ok, _} =
             Bootstrap.validate(scheme: "https", auth: "token", bind_address: "0.0.0.0")
  end

  property "arbitrary values fail explicitly without coercion or exceptions" do
    check all(value <- term(), max_runs: 200) do
      for field <- [
            :enabled,
            :port,
            :request_max_bytes,
            :response_max_bytes,
            :json_max_depth,
            :identifier_max_bytes,
            :page_size,
            :page_max_size,
            :core_timeout_ms,
            :bind_address,
            :certfile,
            :keyfile
          ] do
        result = Bootstrap.validate([{field, value}])
        assert match?({:ok, _}, result) or result == {:error, :invalid_management_bootstrap}
      end
    end
  end
end
