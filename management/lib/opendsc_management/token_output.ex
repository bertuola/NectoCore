defmodule OpenDSC.Management.TokenOutput do
  @moduledoc """
  Exclusive CLI one-time-token delivery without a readable creation window.

  Before HTTP, create an empty file inside a private directory, set mode 0600,
  then hard-link it atomically to the requested new destination. Existing paths
  are never opened or modified. Keep the original descriptor through delivery,
  verify its pathname identity, write once and synchronize before success.
  Failures after issuance must never trigger automatic replay.

  ## Configuration

  `reserve/1` takes the required `--token-output` pathname. Ancestors must pass
  the shared Linux ownership checks. No process-wide umask is changed. Aborting
  removes only this reservation's own still-empty file; failed delivery can
  leave a protected partial file for explicit operator recovery.
  """
  alias OpenDSC.Management.Client.Files

  @doc "Reserve an exclusive mode-0600 destination before issuing a credential."
  def reserve(path) when is_binary(path) and byte_size(path) in 1..4096 do
    with true <- String.valid?(path) and not String.contains?(path, <<0>>),
         {:ok, uid} <- Files.owner(),
         destination = Path.expand(path),
         :ok <- Files.ancestors(Path.dirname(destination), uid) do
      directory =
        Path.join(
          Path.dirname(destination),
          ".opendsc-token-" <> Base.encode16(:crypto.strong_rand_bytes(16))
        )

      case File.mkdir(directory) do
        :ok -> prepare(directory, destination, uid)
        {:error, _} -> {:error, :token_output_unavailable}
      end
    else
      _ -> {:error, :token_output_unavailable}
    end
  end

  def reserve(_), do: {:error, :token_output_unavailable}

  @doc "Write a validated token through its verified descriptor and synchronize delivery."
  def complete(reservation, token) do
    result =
      with true <- is_binary(token) and byte_size(token) == 43,
           true <- Regex.match?(~r/\A[A-Za-z0-9_-]{43}\z/, token),
           :ok <- verify(reservation, 0..0),
           :ok <- :file.write(reservation.device, token <> "\n"),
           :ok <- :file.sync(reservation.device),
           :ok <- verify(reservation, 44..44) do
        :ok
      else
        _ -> {:error, :token_delivery_failed}
      end

    case {result, :file.close(reservation.device)} do
      {:ok, :ok} -> :ok
      _ -> {:error, :token_delivery_failed}
    end
  end

  @doc "Close and remove only this reservation's own empty destination after a failed request."
  def abort(reservation) do
    checked = verify(reservation, 0..0)
    closed = :file.close(reservation.device)

    with :ok <- checked,
         :ok <- closed,
         :ok <- File.rm(reservation.path) do
      :ok
    else
      _ -> {:error, :token_output_unavailable}
    end
  end

  defp prepare(directory, destination, uid) do
    temporary = Path.join(directory, "credential")

    with :ok <- File.chmod(directory, 0o700),
         {:ok, device} <- :file.open(temporary, [:write, :exclusive, :raw, :binary]) do
      case File.chmod(temporary, 0o600) do
        :ok -> link(device, temporary, directory, destination, uid)
        {:error, _} -> failed(device, temporary, directory, :token_output_unavailable)
      end
    else
      _ ->
        case cleanup(temporary, directory) do
          :ok -> {:error, :token_output_unavailable}
          {:error, _} -> {:error, :token_output_unavailable}
        end
    end
  end

  defp link(device, temporary, directory, destination, uid) do
    case :file.make_link(temporary, destination) do
      :ok ->
        with :ok <- cleanup(temporary, directory),
             {:ok, identity} <- Files.descriptor(device),
             reservation = %{device: device, path: destination, uid: uid, identity: identity},
             :ok <- verify(reservation, 0..0),
             :ok <- Files.sync_directory(Path.dirname(destination)) do
          {:ok, reservation}
        else
          _ -> failed(device, temporary, directory, :token_output_unavailable)
        end

      {:error, :eexist} ->
        failed(device, temporary, directory, :token_output_exists)

      {:error, _} ->
        failed(device, temporary, directory, :token_output_unavailable)
    end
  end

  defp failed(device, temporary, directory, reason) do
    closed = :file.close(device)
    cleaned = cleanup(temporary, directory)

    if closed == :ok and cleaned == :ok,
      do: {:error, reason},
      else: {:error, :token_output_unavailable}
  end

  defp cleanup(temporary, directory) do
    with :ok <- remove(temporary, &File.rm/1), do: remove(directory, &File.rmdir/1)
  end

  defp remove(path, function) do
    case function.(path) do
      :ok -> :ok
      {:error, :enoent} -> :ok
      {:error, _} = failure -> failure
    end
  end

  defp verify(reservation, sizes) do
    with {:ok, opened} <- Files.descriptor(reservation.device),
         {:ok, named} <- File.lstat(reservation.path),
         true <- Files.same?(reservation.identity, opened) and Files.same?(opened, named),
         true <- Files.protected?(opened, reservation.uid, sizes),
         true <- Files.protected?(named, reservation.uid, sizes) do
      :ok
    else
      _ -> {:error, :token_delivery_failed}
    end
  end
end
