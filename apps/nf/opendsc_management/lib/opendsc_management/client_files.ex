defmodule OpenDSC.Management.Client.Files do
  @moduledoc """
  Shared Linux descriptor and ownership checks for CLI credential files.

  No core operations or diagnostics are performed. Owners are determined from
  procfs, not environment variables. Output ancestors must be real directories
  controlled by the process user or root; only root-owned sticky directories
  may be group/other writable.
  """
  import Bitwise, only: [band: 2]

  @doc "Determine the process UID from Linux procfs."
  def owner do
    case File.stat("/proc/self") do
      {:ok, %{uid: uid}} -> {:ok, uid}
      {:error, _} -> {:error, :credential_source_unavailable}
    end
  end

  @doc "Read descriptor metadata without reopening a pathname."
  def descriptor(device) do
    case :file.read_file_info(device) do
      {:ok, record} -> {:ok, File.Stat.from_record(record)}
      {:error, _} = failure -> failure
    end
  end

  @doc "Check owner, regular-file type, exact permissions, link count and bounded size."
  def protected?(%{type: :regular, uid: uid, mode: mode, links: 1, size: size}, uid, sizes),
    do: band(mode, 0o7777) == 0o600 and size in sizes

  def protected?(_, _, _), do: false

  @doc "Compare filesystem identities, including both device identifiers."
  def same?(left, right),
    do:
      {left.major_device, left.minor_device, left.inode} ==
        {right.major_device, right.minor_device, right.inode}

  @doc "Reject symlinked, untrusted-owner or unsafe-writable output ancestors."
  def ancestors(directory, uid) do
    if Path.type(directory) == :absolute,
      do: walk(directory, uid),
      else: {:error, :token_output_unavailable}
  end

  @doc "Synchronize directory entries and surface both sync and close errors."
  def sync_directory(directory) do
    case :file.open(directory, [:read, :raw, :directory]) do
      {:ok, device} ->
        synced = :file.sync(device)
        closed = :file.close(device)
        if synced == :ok and closed == :ok, do: :ok, else: {:error, :token_output_unavailable}

      {:error, _} ->
        {:error, :token_output_unavailable}
    end
  end

  defp walk(directory, uid) do
    with {:ok, %{type: :directory, uid: owner, mode: mode}} <- File.lstat(directory),
         true <- owner in [0, uid],
         true <- band(mode, 0o022) == 0 or (owner == 0 and band(mode, 0o1000) != 0) do
      if directory == "/", do: :ok, else: walk(Path.dirname(directory), uid)
    else
      _ -> {:error, :token_output_unavailable}
    end
  end
end
