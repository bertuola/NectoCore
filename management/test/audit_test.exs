defmodule OpenDSC.Management.AuditTest do
  use ExUnit.Case, async: false

  alias OpenDSC.Management.Audit

  @actor %{user_id: "alice", token_id: "credential-id", role: :administrator}

  setup do
    caller = self()

    writer = fn name, fields, _deadline ->
      send(caller, {:journal, name, fields})
      :ok
    end

    owner =
      start_supervised!(%{
        id: :audit,
        start:
          {:opendsc_audit, :start_link,
           [
             %{
               write: writer,
               recover: fn _ -> {:ok, []} end,
               sequence: OpenDSC.Management.TestServices.audit_sequence()
             }
           ]},
        restart: :temporary
      })

    %{owner: owner}
  end

  test "synchronizes intent before the effect and outcome before releasing its exact result" do
    caller = self()
    original = {:ok, %{version: 8, persisted: false, token: "one-time-secret"}}

    effect = fn ->
      send(caller, :effect)
      original
    end

    assert {:audited, ^original, id} =
             Audit.execute(@actor, "createToken", 7, effect)

    assert_receive first
    assert {:journal, "audit.intent", intent} = first
    assert intent.actor_id == "alice"
    assert intent.actor_role == :administrator
    assert intent.version == 7
    assert intent.operation_id == id
    assert is_integer(intent.sequence) and intent.sequence > 0
    refute Map.has_key?(intent, :token_id)
    assert_receive second
    assert second == :effect
    assert_receive third
    assert {:journal, "audit.outcome", outcome} = third
    assert outcome.result == :success
    assert outcome.version == 8
    assert outcome.sequence == intent.sequence + 1
    refute inspect(outcome) =~ "one-time-secret"
  end

  test "retains failed and denied core results rather than converting audited into success" do
    for {result, expected} <- [
          {{:error, :authorization_denied}, :denied},
          {{:error, :forbidden}, :denied},
          {{:error, {:version_conflict, 11}}, :failed},
          {{:error, %{outcome: :rejected, version: 9, reasons: []}}, :failed},
          {{:error, :unsupported}, :failed}
        ] do
      assert {:audited, ^result, _} =
               Audit.execute(@actor, "rollbackConfiguration", 10, fn -> result end)

      assert_receive {:journal, "audit.intent", _}
      assert_receive {:journal, "audit.outcome", %{result: ^expected}}
    end
  end

  test "uncertain provider replies cannot release even an error as a definite outcome" do
    for result <- [
          {:error, :uncertain},
          {:error, :core_timeout},
          {:error, %{reason: :uncertain}},
          {:error, %{outcome: :uncertain}},
          {:error, %{outcome: :restoration_failed, version: 2}}
        ] do
      assert {:error, %{reason: :uncertain, operation_id: id}} =
               Audit.execute(@actor, "addPeer", 1, fn -> result end)

      assert_receive {:journal, "audit.intent", %{operation_id: ^id}}
      assert_receive {:journal, "audit.outcome", %{result: :uncertain}}
    end
  end

  test "returns explicit native failure and never runs effects without a recovered owner",
       %{owner: owner} do
    GenServer.stop(owner)

    assert Audit.execute(@actor, "addPeer", 1, fn -> flunk("effect ran") end) ==
             {:error, %{reason: :audit_failure}}
  end

  test "outcome synchronization failure withholds the provider result", %{owner: owner} do
    GenServer.stop(owner)
    caller = self()

    writer = fn name, _fields, _deadline ->
      if name == "audit.intent", do: :ok, else: {:error, :audit_failure}
    end

    {:ok, replacement} =
      :opendsc_audit.start_link(%{
        write: writer,
        recover: fn _ -> {:ok, []} end,
        sequence: OpenDSC.Management.TestServices.audit_sequence()
      })

    try do
      assert {:error, %{reason: :uncertain}} =
               Audit.execute(@actor, "addPeer", 1, fn ->
                 send(caller, :changed)
                 {:ok, %{version: 2}}
               end)

      assert_receive :changed
    after
      GenServer.stop(replacement)
    end
  end

  test "rejects invalid budgets before executing or publishing an intent" do
    for budget <- [0, 99, 300_001, "5000", nil] do
      assert_raise ArgumentError, fn ->
        Audit.execute(@actor, "addPeer", 1, fn -> flunk("effect ran") end, timeout_ms: budget)
      end
    end

    refute_receive {:journal, _, _}
  end
end
