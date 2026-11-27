defmodule OpenDSC.Management.PrivilegedActionsTest do
  use ExUnit.Case, async: false
  import Plug.Conn
  import Plug.Test
  alias OpenDSC.Management.Router
  @moduletag :capture_log

  defmodule Provider do
    @tokens %{
      String.duplicate("a", 43) => :administrator,
      String.duplicate("o", 43) => :operator,
      String.duplicate("v", 43) => :viewer
    }
    def authenticate(token) do
      case Map.fetch(@tokens, token) do
        {:ok, role} -> {:ok, %{user_id: "user", token_id: "id", role: role}}
        :error -> {:error, :authentication_failed}
      end
    end

    def execute_audit(context, effect, timeout),
      do: :opendsc_audit.execute(context, effect, timeout)

    def emit_event(name, fields), do: :opendsc_log.emit(name, fields)

    def start_capture(_peer_id, _owner_id, _mode, _duration_ms),
      do: {:error, :unsupported}

    def capture_info(_capture_id), do: {:error, :unsupported}

    def stop_capture(_capture_id, _owner_id, _administrator?),
      do: {:error, :unsupported}
  end

  setup do
    caller = self()

    start_supervised!(%{
      id: :audit,
      start:
        {:opendsc_audit, :start_link,
         [
           %{
             write: fn name, fields, _ ->
               send(caller, {:journal, name, fields})
               :ok
             end,
             recover: fn _ -> {:ok, []} end,
             sequence: OpenDSC.Management.TestServices.audit_sequence()
           }
         ]},
      restart: :temporary
    })

    :ok
  end

  test "unavailable F14/F17 providers return audited unavailability, never fabricated success" do
    for {method, path, operation} <- [
          {:post, "/v1/captures", "startCapture"},
          {:delete, "/v1/captures/abcdef0123456789abcdef0123456789", "stopCapture"},
          {:get, "/v1/keys", "listKeyMetadata"},
          {:post, "/v1/keys/rotate", "rotateKey"}
        ] do
      reply =
        case operation do
          "startCapture" ->
            request(method, path, "a", %{"peer_id" => "peer-a", "masking_mode" => "masked"})

          _ ->
            request(method, path, "a")
        end

      assert reply.status == 503
      assert JSON.decode!(reply.resp_body)["code"] == "unsupported_capability"

      assert_receive {:journal, "audit.intent",
                      %{operation: ^operation, actor_role: :administrator}}

      assert_receive {:journal, "audit.outcome", %{operation: ^operation, result: :failed}}
      refute reply.resp_body =~ "key_material"
      refute reply.resp_body =~ "capture_id"
    end
  end

  test "roles and authoritative ownership fail closed before capability dispatch" do
    for {method, path} <- [
          {:post, "/v1/captures"},
          {:delete, "/v1/captures/abcdef0123456789abcdef0123456789"},
          {:get, "/v1/keys"},
          {:post, "/v1/keys/rotate"}
        ] do
      assert request(method, path, "v").status == 403
    end

    assert request(:post, "/v1/captures", "o", %{
             "peer_id" => "peer-a",
             "masking_mode" => "masked"
           }).status == 503

    assert request(:delete, "/v1/captures/abcdef0123456789abcdef0123456789", "o").status == 403
    assert request(:get, "/v1/keys", "o").status == 403
    assert request(:post, "/v1/keys/rotate", "o").status == 403
  end

  test "unavailable privileged operations still require audit admission and version preconditions" do
    missing =
      conn(:post, "/v1/keys/rotate")
      |> Map.put(:scheme, :https)
      |> put_req_header("authorization", "Bearer " <> String.duplicate("a", 43))
      |> Router.call(Router.init(provider: Provider))

    assert missing.status == 428
    GenServer.stop(:opendsc_audit)
    assert request(:get, "/v1/keys", "a").status == 503

    assert request(:post, "/v1/captures", "o", %{
             "peer_id" => "peer-a",
             "masking_mode" => "masked"
           }).status == 503

    assert JSON.decode!(request(:get, "/v1/keys", "a").resp_body)["code"] == "audit_unavailable"
  end

  test "DOIC provisioning validates mode and fails closed at the audited boundary" do
    path = "/v1/doic/sequence-ledger/provision"

    for role <- ["v", "o"] do
      assert request(:post, path, role, %{"mode" => "fresh"}).status == 403
    end

    for body <- [
          %{},
          %{"mode" => "other"},
          %{"mode" => "fresh", "identity" => "caller-selected.example"},
          %{"mode" => "recover", "evidence" => %{}}
        ] do
      assert request(:post, path, "a", body).status == 400
    end

    for mode <- ["fresh", "recover"] do
      reply = request(:post, path, "a", %{"mode" => mode})
      assert reply.status == 503
      assert JSON.decode!(reply.resp_body)["code"] == "unsupported_capability"
    end

    assert request(:post, path <> "?identity=attacker", "a", %{"mode" => "recover"}).status ==
             400

    assert_receive {:journal, "audit.intent",
                    %{operation: "provisionDoicSequenceLedger", actor_role: :administrator}}

    GenServer.stop(:opendsc_audit)
    reply = request(:post, path, "a", %{"mode" => "fresh"})
    assert reply.status == 503
    assert JSON.decode!(reply.resp_body)["code"] == "audit_unavailable"
  end

  defp request(method, path, token, body \\ nil) do
    connection =
      if is_map(body),
        do: conn(method, path, JSON.encode!(body)),
        else: conn(method, path)

    connection
    |> Map.put(:scheme, :https)
    |> put_req_header("authorization", "Bearer " <> String.duplicate(token, 43))
    |> put_req_header("if-match", ~s("1"))
    |> maybe_json_header(body)
    |> Router.call(Router.init(provider: Provider))
  end

  defp maybe_json_header(conn, body) when is_map(body),
    do: put_req_header(conn, "content-type", "application/json")

  defp maybe_json_header(conn, _), do: conn
end
