defmodule OpenDSC.Management.RuntimeConfigTest do
  use ExUnit.Case, async: false
  use ExUnitProperties

  @path Path.expand("../config/runtime.exs", __DIR__)
  @suffixes ~w(ENABLED SCHEME AUTH BIND_ADDRESS PORT CERTFILE KEYFILE REQUEST_MAX_BYTES RESPONSE_MAX_BYTES
    JSON_MAX_DEPTH IDENTIFIER_MAX_BYTES PAGE_SIZE PAGE_MAX_SIZE CORE_TIMEOUT_MS)

  setup do
    names = Enum.map(@suffixes, &("OPENDSC_MANAGEMENT_" <> &1))
    previous = Map.new(names, &{&1, System.get_env(&1)})
    Enum.each(names, &System.delete_env/1)

    on_exit(fn ->
      Enum.each(previous, fn
        {name, nil} -> System.delete_env(name)
        {name, value} -> System.put_env(name, value)
      end)
    end)
  end

  test "absent overrides leave release configuration authoritative" do
    assert Config.Reader.read!(@path)[:opendsc_management] == []
  end

  test "parses only supplied cold overrides and leaves validation to bootstrap" do
    System.put_env("OPENDSC_MANAGEMENT_ENABLED", "true")
    System.put_env("OPENDSC_MANAGEMENT_SCHEME", "https")
    System.put_env("OPENDSC_MANAGEMENT_AUTH", "token")
    System.put_env("OPENDSC_MANAGEMENT_PORT", "9443")
    System.put_env("OPENDSC_MANAGEMENT_BIND_ADDRESS", "::1")
    System.put_env("OPENDSC_MANAGEMENT_CERTFILE", "/protected/server.pem")

    assert Config.Reader.read!(@path)[:opendsc_management] ==
             [
               enabled: true,
               scheme: "https",
               auth: "token",
               bind_address: "::1",
               port: 9443,
               certfile: "/protected/server.pem"
             ]
  end

  property "malformed overrides fail without reflecting their values" do
    check all(value <- string(:alphanumeric, min_length: 1, max_length: 32), max_runs: 100) do
      marker = "sensitive-" <> value

      for suffix <- ["ENABLED", "PORT", "CORE_TIMEOUT_MS"] do
        name = "OPENDSC_MANAGEMENT_" <> suffix
        System.put_env(name, marker)
        error = assert_raise ArgumentError, fn -> Config.Reader.read!(@path) end
        refute Exception.message(error) =~ marker
        assert Exception.message(error) =~ name
        System.delete_env(name)
      end
    end
  end
end
