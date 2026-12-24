defmodule OpenDSC.Management.ApplicationTest do
  use ExUnit.Case, async: false

  alias OpenDSC.Management.Application, as: ManagementApplication

  setup do
    previous = Map.new([:enabled, :scheme], &{&1, Application.fetch_env(:opendsc_management, &1)})

    on_exit(fn ->
      Enum.each(previous, fn
        {key, {:ok, value}} -> Application.put_env(:opendsc_management, key, value)
        {key, :error} -> Application.delete_env(:opendsc_management, key)
      end)
    end)
  end

  test "disabled application supervises no listener or privileged dispatcher" do
    Application.put_env(:opendsc_management, :enabled, false)
    assert {:ok, supervisor} = ManagementApplication.start(:normal, [])
    assert Supervisor.which_children(supervisor) == []
    Supervisor.stop(supervisor)
  end

  test "enabling HTTPS without TLS configuration fails explicitly before core access" do
    Application.put_env(:opendsc_management, :enabled, true)
    Application.put_env(:opendsc_management, :scheme, "https")
    assert {:error, :invalid_management_bootstrap} = ManagementApplication.start(:normal, [])
  end

  test "invalid enable settings are not treated as disabled" do
    Application.put_env(:opendsc_management, :enabled, "true")
    assert {:error, :invalid_management_bootstrap} = ManagementApplication.start(:normal, [])
  end

  test "management readiness distinguishes stopped and disabled without changing core health" do
    assert ManagementApplication.readiness() == {:error, :not_started}
    assert {:ok, supervisor} = ManagementApplication.start_link([])

    try do
      assert ManagementApplication.readiness() == {:error, :management_disabled}
      assert :opendsc.status() == {:error, :not_started}
    after
      Supervisor.stop(supervisor)
    end
  end
end
