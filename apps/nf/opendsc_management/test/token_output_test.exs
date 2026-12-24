defmodule OpenDSC.Management.TokenOutputTest do
  use ExUnit.Case, async: true
  import Bitwise, only: [band: 2]
  alias OpenDSC.Management.TokenOutput
  @token String.duplicate("t", 43)

  setup do
    directory =
      Path.join(
        System.tmp_dir!(),
        "f15-delivery-" <> Base.encode16(:crypto.strong_rand_bytes(16))
      )

    File.mkdir!(directory)
    File.chmod!(directory, 0o700)
    on_exit(fn -> File.rm_rf!(directory) end)
    %{destination: Path.join(directory, "new-token"), directory: directory}
  end

  test "reserves a new protected file before issuance and synchronizes one-time delivery", %{
    destination: path
  } do
    assert {:ok, reservation} = TokenOutput.reserve(path)
    stat = File.stat!(path)
    assert band(stat.mode, 0o7777) == 0o600
    assert stat.links == 1
    assert stat.size == 0
    assert TokenOutput.complete(reservation, @token) == :ok
    assert File.read!(path) == @token <> "\n"
    assert band(File.stat!(path).mode, 0o7777) == 0o600
  end

  test "existing files and symlinks are never overwritten or chmodded", %{
    destination: path,
    directory: directory
  } do
    File.write!(path, "original")
    File.chmod!(path, 0o640)
    assert TokenOutput.reserve(path) == {:error, :token_output_exists}
    assert File.read!(path) == "original"
    assert band(File.stat!(path).mode, 0o7777) == 0o640
    link = Path.join(directory, "link")
    File.ln_s!(path, link)
    assert TokenOutput.reserve(link) == {:error, :token_output_exists}
    assert File.read!(path) == "original"
    assert Enum.sort(File.ls!(directory)) == ["link", "new-token"]
  end

  test "failed requests release only their own empty reservation", %{destination: path} do
    {:ok, reservation} = TokenOutput.reserve(path)
    assert TokenOutput.abort(reservation) == :ok
    refute File.exists?(path)
    {:ok, second} = TokenOutput.reserve(path)
    File.rm!(path)
    File.write!(path, "replacement")
    File.chmod!(path, 0o600)
    assert TokenOutput.complete(second, @token) == {:error, :token_delivery_failed}
    assert File.read!(path) == "replacement"
  end

  test "untrusted parent permissions reject delivery before an HTTP request", %{
    directory: directory
  } do
    File.chmod!(directory, 0o777)

    assert TokenOutput.reserve(Path.join(directory, "unsafe")) ==
             {:error, :token_output_unavailable}

    assert File.ls!(directory) == []
  end
end
