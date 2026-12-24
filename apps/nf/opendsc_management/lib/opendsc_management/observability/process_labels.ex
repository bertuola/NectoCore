defmodule OpenDSC.Management.Observability.ProcessLabels do
  @moduledoc false

  @max_processes 256
  @labelled_roles [:configuration_manager, :peer_registry]

  def labels(pids \\ Process.list()) when is_list(pids) do
    pids
    |> Enum.take(@max_processes)
    |> Enum.reduce(%{}, fn pid, acc ->
      case safe_label(pid) do
        nil -> acc
        label -> Map.put(acc, pid, label)
      end
    end)
  end

  defp safe_label(pid) do
    case Process.get_label(pid) do
      {role, identifier}
      when role in [:opendsc_peer, :opendsc_backend] and is_binary(identifier) ->
        {role, identifier}

      role when role in @labelled_roles ->
        role

      _ ->
        nil
    end
  rescue
    ArgumentError -> nil
  end
end
