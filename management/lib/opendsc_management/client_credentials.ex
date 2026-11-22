defmodule OpenDSC.Management.Client.Credentials do
  @moduledoc """
  Strict CLI bearer-source handling with bounded, descriptor-verified file reads.

  At most one source is accepted: `OPENDSC_TOKEN` or an explicit token file.
  With neither, `load/2` returns `{:error, :credentials_required}` and the
  client sends no Authorization header (servers with `auth` `"none"`).
  Linux token files must be owned by the current process user, regular,
  single-link and exactly mode 0600. Path and open-descriptor identities are
  checked before and after a read of at most 45 bytes. One trailing LF is
  allowed in files, not environment values. No fallback or diagnostic contains
  the credential, filename or native file error.

  ## Configuration

  The caller supplies parsed `token_file` configuration. `load/2` accepts an
  explicit environment value for isolated tests; production defaults to
  `OPENDSC_TOKEN`. Linux procfs must be available to establish the process UID;
  its absence is an explicit credential-source failure.
  """
  alias OpenDSC.Management.Client.Files

  @doc "Read exactly one protected credential source without output or authority caching."
  def load(options, environment_token \\ System.get_env("OPENDSC_TOKEN")) when is_map(options) do
    case {Map.get(options, :token_file), environment_token} do
      {nil, nil} ->
        {:error, :credentials_required}

      {nil, token} ->
        token(token)

      {path, nil} when is_binary(path) and byte_size(path) in 1..4096 ->
        if String.valid?(path) and not String.contains?(path, <<0>>),
          do: from_file(path),
          else: {:error, :invalid_credentials}

      {path, value} when not is_nil(path) and not is_nil(value) ->
        {:error, :conflicting_credentials}

      _ ->
        {:error, :invalid_credentials}
    end
  end

  defp from_file(path) do
    case Files.owner() do
      {:ok, uid} ->
        with {:ok, before} <- File.lstat(path),
             true <- Files.protected?(before, uid, 43..44),
             {:ok, device} <- :file.open(String.to_charlist(path), [:read, :raw, :binary]) do
          result = read(device, path, before, uid)

          case :file.close(device) do
            :ok -> result
            {:error, _} -> {:error, :invalid_credentials}
          end
        else
          _ -> {:error, :invalid_credentials}
        end

      {:error, _} ->
        {:error, :credential_source_unavailable}
    end
  end

  defp read(device, path, before, uid) do
    with {:ok, opened} <- Files.descriptor(device),
         true <- Files.same?(before, opened) and Files.protected?(opened, uid, 43..44),
         {:ok, bytes} <- :file.read(device, 45),
         {:ok, after_read} <- Files.descriptor(device),
         {:ok, named} <- File.lstat(path),
         true <-
           Files.same?(before, after_read) and Files.same?(before, named) and
             Files.protected?(after_read, uid, 43..44) and Files.protected?(named, uid, 43..44) do
      case bytes do
        <<value::binary-size(43), "\n">> -> token(value)
        value -> token(value)
      end
    else
      _ -> {:error, :invalid_credentials}
    end
  end

  defp token(value) when is_binary(value) and byte_size(value) == 43 do
    if Regex.match?(~r/\A[A-Za-z0-9_-]{43}\z/, value),
      do: {:ok, value},
      else: {:error, :invalid_credentials}
  end

  defp token(_), do: {:error, :invalid_credentials}
end
