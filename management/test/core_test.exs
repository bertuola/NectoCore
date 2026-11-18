defmodule OpenDSC.Management.CoreTest do
  use ExUnit.Case, async: true

  alias OpenDSC.Management.Core

  defmodule Unavailable do
    def status, do: {:error, :not_started}
  end

  defmodule Starting do
    def status, do: {:ok, %{liveness: :alive, readiness: :not_ready, phase: :starting}}
  end

  defmodule Authentication do
    def authenticate("known"), do: {:ok, %{user_id: "alice", token_id: "id", role: :viewer}}
    def authenticate(_), do: {:error, :authentication_failed}
  end

  test "authentication preserves documented F10 results" do
    assert Core.authenticate("known", Authentication) ==
             {:ok, %{user_id: "alice", token_id: "id", role: :viewer}}

    assert Core.authenticate("unknown", Authentication) == {:error, :authentication_failed}
  end

  test "default authentication provider preserves unavailable authority" do
    refute Process.whereis(:opendsc_config)
    assert Core.authenticate(String.duplicate("x", 43)) == {:error, :not_ready}
  end

  test "documented lifecycle results cross the injectable boundary unchanged" do
    assert Core.status(Unavailable) == {:error, :not_started}

    assert Core.status(Starting) ==
             {:ok, %{liveness: :alive, readiness: :not_ready, phase: :starting}}
  end

  test "default provider preserves the stopped core failure" do
    refute Process.whereis(:opendsc_lifecycle)
    assert Core.status() == {:error, :not_started}
    assert Core.peers() == {:error, :not_started}
  end

  test "management startup and readiness require the current credential authority" do
    assert Core.prepare_management() == {:error, :management_authentication_unavailable}
    assert Core.management_readiness() == {:error, :management_authentication_unavailable}
  end

  test "configuration providers preserve unavailable F10 authority without fabricating a document" do
    assert Core.configuration_history() == {:error, :not_ready}
    assert Core.configuration_export(1) == {:error, :not_ready}

    assert Core.update_configuration(1, {:replace, %{"routes" => []}}, %{}) ==
             {:error, :not_ready}

    assert Core.rollback_configuration(1, 1, %{}) == {:error, :not_ready}
    assert Core.audit_history(%{}) == {:error, :audit_failure}
  end
end
