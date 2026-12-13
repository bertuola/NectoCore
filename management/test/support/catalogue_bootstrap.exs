defmodule OpenDSC.Management.TestCatalogueBootstrap do
  @catalogue_metadata [:owner, :event_providers, :alarm_providers]

  def reload!(apps) do
    running = MapSet.new(Application.started_applications(), fn {app, _, _} -> app end)

    for app <- apps, MapSet.member?(running, app) do
      raise "cannot reload running application #{inspect(app)}"
    end

    environments = Enum.map(apps, &{&1, Application.get_all_env(&1)})

    for app <- apps do
      case Application.unload(app) do
        :ok -> :ok
        {:error, {:not_loaded, ^app}} -> :ok
        {:error, reason} -> raise "cannot unload #{inspect(app)}: #{inspect(reason)}"
      end
    end

    for app <- apps do
      case Application.load(app) do
        :ok -> :ok
        {:error, {:already_loaded, ^app}} -> :ok
        {:error, reason} -> raise "cannot load #{inspect(app)}: #{inspect(reason)}"
      end
    end

    restored_environments =
      Enum.map(environments, fn {app, previous} ->
        current = Application.get_all_env(app)

        if Enum.any?(@catalogue_metadata, fn key ->
             Keyword.has_key?(previous, key) and
               Keyword.fetch(previous, key) != Keyword.fetch(current, key)
           end) do
          IO.puts(
            :stderr,
            "refreshed fixed catalogue metadata for #{inspect(app)} from its application specification"
          )
        end

        {app, Keyword.drop(previous, @catalogue_metadata)}
      end)

    Application.put_all_env(restored_environments)
  end
end
