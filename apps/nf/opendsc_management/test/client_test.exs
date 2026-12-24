defmodule OpenDSC.Management.ClientCredentialsTest do
  use ExUnit.Case, async: true
  use ExUnitProperties
  alias OpenDSC.Management.Client.Credentials
  @token String.duplicate("t", 43)

  setup do
    directory =
      Path.join(System.tmp_dir!(), "f15-client-" <> Base.encode16(:crypto.strong_rand_bytes(16)))

    File.mkdir!(directory)
    File.chmod!(directory, 0o700)
    on_exit(fn -> File.rm_rf!(directory) end)
    file = Path.join(directory, "token")
    File.write!(file, @token <> "\n")
    File.chmod!(file, 0o600)
    %{token_path: file, directory: directory}
  end

  test "credentials use exactly one explicit environment/file source", %{token_path: file} do
    assert Credentials.load(%{}, @token) == {:ok, @token}
    assert Credentials.load(%{token_file: file}, nil) == {:ok, @token}
    assert Credentials.load(%{}, nil) == {:error, :credentials_required}
    assert Credentials.load(%{token_file: file}, @token) == {:error, :conflicting_credentials}

    assert Credentials.load(%{token_file: file <> "-absent"}, nil) ==
             {:error, :invalid_credentials}
  end

  test "token files must be owned protected regular files, never links or oversized data",
       %{token_path: file, directory: directory} do
    File.chmod!(file, 0o640)
    assert Credentials.load(%{token_file: file}, nil) == {:error, :invalid_credentials}
    File.chmod!(file, 0o600)
    link = Path.join(directory, "link")
    File.ln_s!(file, link)
    assert Credentials.load(%{token_file: link}, nil) == {:error, :invalid_credentials}
    File.rm!(link)
    File.ln!(file, link)
    assert Credentials.load(%{token_file: file}, nil) == {:error, :invalid_credentials}
    File.rm!(link)
    File.write!(file, String.duplicate("s", 4096))
    assert Credentials.load(%{token_file: file}, nil) == {:error, :invalid_credentials}
    assert Credentials.load(%{token_file: directory}, nil) == {:error, :invalid_credentials}
  end

  property "malformed bearer sources produce fixed errors without token reflection" do
    check all(bytes <- binary(max_length: 128), max_runs: 200) do
      assert Credentials.load(%{}, <<0>> <> bytes) == {:error, :invalid_credentials}
      assert Credentials.load(%{}, "!" <> bytes) == {:error, :invalid_credentials}

      assert Credentials.load(%{token_file: <<0>> <> bytes}, nil) ==
               {:error, :invalid_credentials}
    end
  end
end
