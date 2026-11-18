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
             recover: fn _ -> {:ok, []} end
           }
         ]},
      restart: :temporary
    })

    :ok
  end

  test "absent F14/F17 providers return audited unavailability, never fabricated success" do
    for {method, path, operation} <- [
          {:post, "/v1/captures", "startCapture"},
          {:delete, "/v1/captures/id", "stopCapture"},
          {:get, "/v1/keys", "listKeyMetadata"},
          {:post, "/v1/keys/rotate", "rotateKey"}
        ] do
      reply = request(method, path, "a")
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
          {:delete, "/v1/captures/id"},
          {:get, "/v1/keys"},
          {:post, "/v1/keys/rotate"}
        ] do
      assert request(method, path, "v").status == 403
    end

    assert request(:post, "/v1/captures", "o").status == 503
    assert request(:delete, "/v1/captures/id", "o").status == 403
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
    assert request(:post, "/v1/captures", "o").status == 503
    assert JSON.decode!(request(:get, "/v1/keys", "a").resp_body)["code"] == "audit_unavailable"
  end

  defp request(method, path, token) do
    conn(method, path)
    |> Map.put(:scheme, :https)
    |> put_req_header("authorization", "Bearer " <> String.duplicate(token, 43))
    |> put_req_header("if-match", ~s("1"))
    |> Router.call(Router.init(provider: Provider))
  end
end
