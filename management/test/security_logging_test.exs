defmodule OpenDSC.Management.SecurityLoggingTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureLog
  import Plug.Conn
  import Plug.Test
  alias OpenDSC.Management.Router
  @moduletag :capture_log
  @bearer String.duplicate("a", 43)
  @issued String.duplicate("s", 43)
  @private "private-digest-and-subscriber-payload"

  defmodule Provider do
    @bearer String.duplicate("a", 43)
    def authenticate(@bearer),
      do: {:ok, %{user_id: "admin", token_id: "id", role: :administrator}}

    def authenticate(_), do: {:error, :authentication_failed}

    def update_configuration(1, {:create_token, "user", :viewer}, _) do
      send(__MODULE__, :credential_effect)

      {:ok,
       %{
         outcome: :applied,
         version: 2,
         persisted: true,
         token: String.duplicate("s", 43),
         token_id: "created",
         user_id: "user",
         token_digest: "private-digest-and-subscriber-payload"
       }}
    end

    def execute_audit(context, effect, timeout),
      do: :opendsc_audit.execute(context, effect, timeout)

    def emit_event(name, fields), do: :opendsc_log.emit(name, fields)
  end

  setup context do
    Process.register(self(), Provider)
    caller = self()
    fail_outcome = context[:fail_outcome] == true

    start_supervised!(%{
      id: :audit,
      restart: :temporary,
      start:
        {:opendsc_audit, :start_link,
         [
           %{
             write: fn name, fields, _ ->
               send(caller, {:journal, name, fields})
               :opendsc_log.emit(name, fields)

               if fail_outcome and name == "audit.outcome",
                 do: {:error, :synthetic_journal_failure},
                 else: :ok
             end,
             recover: fn _ -> {:ok, []} end,
             sequence: OpenDSC.Management.TestServices.audit_sequence()
           }
         ]}
    })

    :ok
  end

  test "one-time delivery never enters shared-format diagnostics or audit envelopes" do
    log =
      capture_log([formatter: {:opendsc_json_formatter, %{}}], fn ->
        reply = request(@bearer, %{"user_id" => "user", "role" => "viewer"})
        assert reply.status == 201
        assert JSON.decode!(reply.resp_body)["token"] == @issued
        refute reply.resp_body =~ @private
        assert_received :credential_effect
        assert_receive {:journal, "audit.intent", intent}
        assert_receive {:journal, "audit.outcome", outcome}
        assert intent.actor_id == "admin"
        assert outcome.version == 2
        refute inspect([intent, outcome]) =~ @issued
        refute inspect([intent, outcome]) =~ @private
      end)

    events = log |> String.split("\n", trim: true) |> Enum.map(&JSON.decode!/1)

    for event <- ["management.request", "audit.intent", "audit.outcome"] do
      assert Enum.any?(events, &(&1["event"] == event))
    end

    refute log =~ @bearer
    refute log =~ @issued
    refute log =~ @private
  end

  @tag fail_outcome: true
  test "failed outcome synchronization suppresses the issued secret without replaying the effect" do
    log =
      capture_log([formatter: {:opendsc_json_formatter, %{}}], fn ->
        reply = request(@bearer, %{"user_id" => "user", "role" => "viewer"})
        assert reply.status == 504
        assert JSON.decode!(reply.resp_body)["outcome"] == "uncertain"
        assert JSON.decode!(reply.resp_body)["code"] == "operation_uncertain"
        refute reply.resp_body =~ @issued
        refute reply.resp_body =~ @private
        assert_received :credential_effect
        refute_received :credential_effect
      end)

    refute log =~ @issued
    refute log =~ @bearer
    refute log =~ @private
  end

  test "malformed authentication and unknown body fields cannot reflect secrets or run an effect" do
    log =
      capture_log([formatter: {:opendsc_json_formatter, %{}}], fn ->
        reply = request(@private, %{"payload" => @private})
        assert reply.status == 401

        invalid =
          request(@bearer, %{"user_id" => "user", "role" => "viewer", "payload" => @private})

        assert invalid.status == 400
        refute invalid.resp_body =~ @private
        refute_received :credential_effect
      end)

    events = log |> String.split("\n", trim: true) |> Enum.map(&JSON.decode!/1)
    assert Enum.any?(events, &(&1["event"] == "authorization.denied"))
    refute log =~ @private
    refute log =~ @bearer
  end

  test "oversized request bodies cannot reflect private input in responses or audit diagnostics" do
    log =
      capture_log([formatter: {:opendsc_json_formatter, %{}}], fn ->
        conn =
          conn(:post, "/v1/tokens", @private <> String.duplicate("x", 64))
          |> Map.put(:scheme, :https)
          |> put_req_header("content-type", "application/json")
          |> put_req_header("authorization", "Bearer " <> @bearer)
          |> put_req_header("if-match", ~s("1"))

        reply =
          Router.request(
            conn,
            "createToken",
            fn _, _, _ -> send(self(), :credential_effect) end,
            fn _, _ -> %{} end,
            body: :json,
            request_max_bytes: 32,
            provider: Provider
          )

        assert reply.status == 413
        refute reply.resp_body =~ @private
        refute_received :credential_effect
      end)

    refute log =~ @private
    refute log =~ @bearer
  end

  defp request(token, body) do
    conn(:post, "/v1/tokens", JSON.encode!(body))
    |> Map.put(:scheme, :https)
    |> put_req_header("content-type", "application/json")
    |> put_req_header("authorization", "Bearer " <> token)
    |> put_req_header("if-match", ~s("1"))
    |> Router.call(Router.init(provider: Provider))
  end
end
