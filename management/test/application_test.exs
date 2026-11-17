defmodule OpenDSC.Management.ApplicationTest do
  use ExUnit.Case, async: false

  alias OpenDSC.Management.Application, as: ManagementApplication

  setup do
    previous = Application.fetch_env(:opendsc_management, :enabled)

    on_exit(fn ->
      case previous do
        {:ok, value} -> Application.put_env(:opendsc_management, :enabled, value)
        :error -> Application.delete_env(:opendsc_management, :enabled)
      end
    end)
  end

  test "disabled application supervises no listener or privileged dispatcher" do
    Application.put_env(:opendsc_management, :enabled, false)
    assert {:ok, supervisor} = ManagementApplication.start(:normal, [])
    assert Supervisor.which_children(supervisor) == []
    Supervisor.stop(supervisor)
  end

  test "enabling without TLS configuration fails explicitly before core access" do
    Application.put_env(:opendsc_management, :enabled, true)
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
