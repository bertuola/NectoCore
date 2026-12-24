defmodule OpenDSC.Management.CLIOutputTest do
  use ExUnit.Case, async: true
  alias OpenDSC.Management.CLIOutput

  test "preserves applied versions and persistence without overstating pending results" do
    result = %{
      status: 200,
      body: %{"version" => 12, "outcome" => "applied", "persisted" => false}
    }

    assert {0, output, ""} = CLIOutput.render({:ok, result}, :json)
    assert JSON.decode!(IO.iodata_to_binary(output)) == result.body

    assert {3, "", error} =
             CLIOutput.render({:ok, %{result | body: %{"outcome" => "pending"}}}, :text)

    assert IO.iodata_to_binary(error) =~ "pending"
  end

  test "cold rejections preserve REST codes and uncertain failures cannot exit successfully" do
    cold = %{
      "code" => "restart_required",
      "status" => 409,
      "restart_required" => true,
      "outcome" => "not_applied"
    }

    assert {1, "", output} = CLIOutput.render({:error, cold}, :json)
    assert JSON.decode!(IO.iodata_to_binary(output)) == cold
    uncertain = %{"code" => "operation_uncertain", "status" => 504, "outcome" => "uncertain"}
    assert {3, "", _} = CLIOutput.render({:error, uncertain}, :text)
  end

  test "raw credentials and untrusted errors are not printable in either format" do
    secret = String.duplicate("s", 43)

    for format <- [:json, :text],
        result <- [
          {:ok, %{status: 201, body: %{"token" => secret}}},
          {:ok, %{status: 200, body: %{"items" => [%{"token_digest" => secret}]}}},
          {:error,
           %{
             "code" => "invalid_input",
             "status" => 422,
             "reasons" => [%{"field" => "routes", "reason" => secret, "payload" => secret}]
           }},
          {:error, %{"code" => secret, "status" => 500, "detail" => secret}},
          {:error, {:provider_exception, secret}}
        ] do
      assert {code, "", error} = CLIOutput.render(result, format)
      assert code != 0
      refute IO.iodata_to_binary(error) =~ secret
    end
  end

  test "one-time tokens cannot escape through a different response field" do
    secret = String.duplicate("s", 43)

    assert {3, "", error} =
             CLIOutput.render({:ok, %{status: 201, body: %{"user_id" => secret}}}, :json,
               forbidden: [secret]
             )

    refute IO.iodata_to_binary(error) =~ secret
  end

  test "local cleanup warnings preserve both the REST code and valid JSON output" do
    result = {:error, %{"code" => "authorization_denied", "status" => 403}}

    assert {1, "", output} =
             CLIOutput.render(result, :json, warning: :token_output_cleanup_failed)

    assert JSON.decode!(IO.iodata_to_binary(output)) ==
             %{
               "code" => "authorization_denied",
               "status" => 403,
               "cli_warning" => "token_output_cleanup_failed"
             }
  end
end
