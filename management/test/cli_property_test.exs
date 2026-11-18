defmodule OpenDSC.Management.CLIPropertyTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias OpenDSC.Management.CLI

  property "generated invalid roles are rejected locally without reflecting input or sending requests" do
    check all(value <- binary(max_length: 128), max_runs: 200) do
      role = "invalid-" <> Base.encode16(value, case: :lower)

      assert {2, "", output} =
               CLI.run(
                 ["--base-url", "https://localhost", "tokens", "create", "user", role],
                 environment_token: nil
               )

      refute output =~ role
    end
  end
end
