defmodule OpenDSCBackupCLI do
  @moduledoc """
  Release-local protected backup, restore and offline configuration migration.
  """

  @type cli_options :: %{
          optional(:mode) => :online | :offline,
          required(:release_root) => charlist(),
          required(:bootstrap_file) => charlist(),
          required(:diameter_file) => charlist(),
          required(:config_state_dir) => charlist(),
          optional(:key_file) => charlist(),
          optional(:global_file) => charlist(),
          optional(:token_file) => charlist(),
          optional(:output) => charlist(),
          optional(:input) => charlist(),
          optional(:external_files) => [map()]
        }

  @switches [
    mode: :string,
    output: :string,
    input: :string,
    key_file: :string,
    bootstrap_file: :string,
    diameter_file: :string,
    config_state_dir: :string,
    release_root: :string,
    global_file: :string,
    token_file: :string,
    node: :string,
    external: :keep
  ]

  @doc "Execute a backup, restore, verification or offline global migration; exit nonzero on invalid input or core failure."
  @spec main([binary()]) :: no_return()
  def main(args) do
    case parse(args) do
      {:ok, action, options} ->
        case execute(action, options) do
          {:ok, result} ->
            IO.puts("#{action} completed: #{inspect(result)}")
            System.halt(0)

          {:error, reason} ->
            IO.puts(:stderr, "#{action} failed: #{inspect(reason)}")
            System.halt(1)
        end

      {:error, message} ->
        IO.puts(:stderr, message)
        IO.puts(:stderr, usage())
        System.halt(2)

      {:help, message} ->
        IO.puts(message)
        System.halt(0)
    end
  end

  @doc false
  @spec parse([binary()]) ::
          {:ok,
           :create
           | :restore
           | :verify
           | :migrate_globals
           | :repair_listener_globals
           | :fresh_reset, map()}
          | {:help, binary()}
          | {:error, binary()}
  def parse(["create" | args]) do
    with {:ok, options} <- parse_options(args),
         {:ok, mode} <- parse_mode(options),
         :ok <- require_keys(options, [:output, :key_file]),
         {:ok, options} <- add_release_defaults(options),
         :ok <- reject_unknown_create_options(options),
         {:ok, external_files} <- parse_external_files(Keyword.get_values(options, :external)) do
      {:ok, :create, %{options: options, mode: mode, external_files: external_files}}
    end
  end

  def parse(["restore" | args]) do
    with {:ok, options} <- parse_options(args),
         :ok <- require_keys(options, [:input, :key_file]),
         {:ok, options} <- add_release_defaults(options),
         :ok <- reject_unknown_restore_options(options),
         {:ok, external_files} <- parse_external_files(Keyword.get_values(options, :external)) do
      {:ok, :restore, %{options: options, external_files: external_files}}
    end
  end

  def parse(["verify" | args]) do
    with {:ok, options} <- parse_options(args),
         :ok <- require_keys(options, [:input, :key_file]),
         :ok <- reject_options(options, [:input, :key_file, :release_root]),
         {:ok, root} <- existing_directory(options[:release_root] || release_root()) do
      {:ok, :verify, %{options: Keyword.put(options, :release_root, root)}}
    end
  end

  def parse(["migrate-globals" | args]) do
    with {:ok, options} <- parse_options(args),
         :ok <- require_keys(options, [:global_file, :output, :token_file]),
         :ok <-
           reject_options(options, [
             :global_file,
             :token_file,
             :output,
             :release_root,
             :bootstrap_file,
             :diameter_file,
             :config_state_dir
           ]),
         {:ok, options} <- add_release_defaults(options),
         :ok <- require_keys(options, [:bootstrap_file, :diameter_file, :config_state_dir]) do
      {:ok, :migrate_globals, %{options: options}}
    end
  end

  def parse(["repair-listener-globals" | args]) do
    parse_maintenance(args, :repair_listener_globals)
  end

  def parse(["fresh-reset" | args]) do
    parse_maintenance(args, :fresh_reset)
  end

  def parse(["--help"]), do: {:help, usage()}

  def parse(_),
    do:
      {:error,
       "Expected `create`, `restore`, `verify`, `migrate-globals`, `repair-listener-globals`, or `fresh-reset`."}

  defp parse_maintenance(args, action) do
    with {:ok, options} <- parse_options(args),
         :ok <- require_keys(options, [:output, :token_file]),
         :ok <-
           reject_options(options, [
             :token_file,
             :output,
             :release_root,
             :bootstrap_file,
             :diameter_file,
             :config_state_dir
           ]),
         {:ok, options} <- add_release_defaults(options),
         :ok <- require_keys(options, [:bootstrap_file, :diameter_file, :config_state_dir]) do
      {:ok, action, %{options: options}}
    end
  end

  @doc false
  @spec loopback_node?(binary()) :: boolean()
  def loopback_node?(value) when is_binary(value) and byte_size(value) <= 255 do
    case String.split(value, "@", parts: 2) do
      [name, host] when name != "" and host != "" ->
        loopback_host?(host)

      _ ->
        false
    end
  end

  def loopback_node?(_), do: false

  defp execute(:create, %{options: options, mode: mode, external_files: external_files}) do
    with {:ok, core_options} <- build_options(options, external_files),
         :ok <- load_release(options[:release_root]) do
      case mode do
        :offline ->
          with :ok <- register_catalogues(),
               :ok <- ensure_crypto_started() do
            apply(:opendsc_backup, :create, [Map.put(core_options, :mode, :offline)])
          end

        :online ->
          with {:ok, remote_node} <- start_rpc_node(options[:node]),
               result when result != {:badrpc, :nodedown} <-
                 :rpc.call(
                   remote_node,
                   :opendsc_backup,
                   :create,
                   [
                     Map.put(core_options, :mode, :online)
                   ],
                   300_000
                 ) do
            result
          else
            {:error, _} = error -> error
            {:badrpc, reason} -> {:error, {:rpc_failed, reason}}
          end
      end
    end
  end

  defp execute(:restore, %{options: options, external_files: external_files}) do
    with {:ok, core_options} <- build_options(options, external_files),
         :ok <- load_release(options[:release_root]),
         :ok <- register_catalogues(),
         :ok <- ensure_crypto_started() do
      apply(:opendsc_backup, :restore, [
        Map.put(core_options, :input, path(options[:input]))
      ])
    end
  end

  defp execute(:verify, %{options: options}) do
    core_options = %{
      input: path(options[:input]),
      key_file: path(options[:key_file])
    }

    with :ok <- load_release(options[:release_root]),
         :ok <- ensure_crypto_started() do
      apply(:opendsc_backup, :verify, [core_options])
    end
  end

  defp execute(action, %{options: options})
       when action in [:migrate_globals, :repair_listener_globals, :fresh_reset] do
    keys = [
      :output,
      :release_root,
      :bootstrap_file,
      :diameter_file,
      :config_state_dir
    ]

    core_options =
      Map.new(keys, fn key -> {key, path(Keyword.fetch!(options, key))} end)
      |> then(fn core ->
        case action do
          :migrate_globals ->
            Map.put(core, :global_file, path(Keyword.fetch!(options, :global_file)))

          :repair_listener_globals ->
            Map.put(core, :repair_listener_globals, true)

          :fresh_reset ->
            Map.put(core, :fresh_reset, true)
        end
      end)

    with :ok <- load_release(options[:release_root]),
         :ok <- ensure_crypto_started(),
         {:ok, token} <-
           apply(:opendsc_config_credentials, :read_token_file, [path(options[:token_file])]) do
      apply(:opendsc_config_migration, :prepare, [token, core_options])
    end
  end

  defp parse_options(args) do
    {options, positional, invalid} = OptionParser.parse(args, strict: @switches)

    cond do
      positional != [] -> {:error, "Unexpected positional arguments."}
      invalid != [] -> {:error, "Unknown or invalid command-line option."}
      true -> {:ok, options}
    end
  end

  defp add_release_defaults(options) do
    root = options[:release_root] || release_root()

    with {:ok, root} <- existing_directory(root),
         {:ok, bootstrap} <- bootstrap_path(root, options[:bootstrap_file]),
         {:ok, config} <- config_defaults(bootstrap, options) do
      defaults = [
        release_root: root,
        bootstrap_file: options[:bootstrap_file] || bootstrap,
        diameter_file: options[:diameter_file] || config[:diameter_file],
        config_state_dir: options[:config_state_dir] || config[:config_state_dir]
      ]

      {:ok, Keyword.merge(defaults, options)}
    end
  end

  defp config_defaults(bootstrap, options) do
    if is_binary(options[:diameter_file]) and is_binary(options[:config_state_dir]),
      do: {:ok, %{}},
      else: config_values(bootstrap)
  end

  defp build_options(options, external_files) do
    with :ok <- require_keys(options, [:bootstrap_file, :diameter_file, :config_state_dir]) do
      mapped = [
        release_root: path(options[:release_root]),
        bootstrap_file: path(options[:bootstrap_file]),
        diameter_file: path(options[:diameter_file]),
        config_state_dir: path(options[:config_state_dir]),
        key_file: path(options[:key_file]),
        external_files: external_files
      ]

      input = if options[:input], do: [input: path(options[:input])], else: []
      output = if options[:output], do: [output: path(options[:output])], else: []
      {:ok, Keyword.merge(mapped, input ++ output) |> Map.new()}
    end
  end

  defp parse_mode(options) do
    node_name = options[:node]

    case options[:mode] do
      "offline" ->
        {:ok, :offline}

      "online" when is_binary(node_name) ->
        if loopback_node?(node_name),
          do: {:ok, :online},
          else: {:error, "Online node must resolve to a loopback address."}

      "online" ->
        {:error, "Online create requires --node NAME@LOOPBACK_HOST."}

      _ ->
        {:error, "Create requires --mode online or --mode offline."}
    end
  end

  defp reject_unknown_create_options(options) do
    allowed = [
      :mode,
      :output,
      :key_file,
      :bootstrap_file,
      :diameter_file,
      :config_state_dir,
      :release_root,
      :node,
      :external
    ]

    reject_options(options, allowed)
  end

  defp reject_unknown_restore_options(options) do
    allowed = [
      :input,
      :key_file,
      :bootstrap_file,
      :diameter_file,
      :config_state_dir,
      :release_root,
      :external
    ]

    reject_options(options, allowed)
  end

  defp reject_options(options, allowed) do
    if Enum.all?(Keyword.keys(options), &(&1 in allowed)),
      do: :ok,
      else: {:error, "Option is not valid for this command."}
  end

  defp require_keys(options, keys) do
    case Enum.find(keys, &(not is_binary(options[&1]) or options[&1] == "")) do
      nil ->
        :ok

      missing ->
        {:error,
         "Missing required option: --#{missing |> Atom.to_string() |> String.replace("_", "-")}."}
    end
  end

  defp parse_external_files(values) do
    Enum.reduce_while(values, {:ok, []}, fn value, {:ok, acc} ->
      case String.split(value, "=", parts: 2) do
        [relative, source] when relative != "" and source != "" ->
          entry = %{relative_path: relative, path: path(source)}
          {:cont, {:ok, [entry | acc]}}

        _ ->
          {:halt, {:error, "--external requires ARCHIVE_PATH=LOCAL_PATH."}}
      end
    end)
    |> case do
      {:ok, files} -> {:ok, Enum.reverse(files)}
      error -> error
    end
  end

  defp config_values(bootstrap) do
    case :file.consult(path(bootstrap)) do
      {:ok, terms} ->
        env = for {:opendsc, values} <- terms, do: values

        case env do
          [values] ->
            peers = Keyword.get(values, :diameter_file)
            state = Keyword.get(values, :config_state_dir)

            if is_list(peers) and is_list(state),
              do:
                {:ok,
                 %{diameter_file: List.to_string(peers), config_state_dir: List.to_string(state)}},
              else: {:error, "Bootstrap config must define diameter_file and config_state_dir."}

          _ ->
            {:error, "Bootstrap config must contain one opendsc application entry."}
        end

      {:error, reason} ->
        {:error, "Cannot read bootstrap config: #{inspect(reason)}"}
    end
  end

  defp bootstrap_path(_root, explicit) when is_binary(explicit), do: existing_file(explicit)

  defp bootstrap_path(root, nil) do
    releases = Path.join(root, "releases")

    case Path.wildcard(Path.join(releases, "*/sys.config")) do
      [file] -> existing_file(file)
      [] -> {:error, "Cannot locate release sys.config; pass --bootstrap-file."}
      _ -> {:error, "Multiple release sys.config files found; pass --bootstrap-file."}
    end
  end

  defp existing_directory(value) do
    expanded = Path.expand(value)

    if File.dir?(expanded),
      do: {:ok, expanded},
      else: {:error, "Release root is not a directory."}
  end

  defp existing_file(value) do
    expanded = Path.expand(value)

    if File.regular?(expanded),
      do: {:ok, expanded},
      else: {:error, "Bootstrap file is not a regular file."}
  end

  defp release_root do
    script = :escript.script_name() |> List.to_string() |> Path.expand()
    script |> Path.dirname() |> Path.join("..") |> Path.expand()
  end

  defp load_release(root) do
    app_paths =
      root
      |> Path.join("lib/*/ebin")
      |> Path.wildcard()
      |> Enum.filter(&File.dir?/1)
      |> Enum.map(&String.to_charlist/1)

    case app_paths do
      [] ->
        {:error,
         "Release applications are unavailable; run this CLI from a release or pass --release-root."}

      paths ->
        :code.add_paths(paths)
        :ok
    end
  end

  defp register_catalogues do
    with :ok <- load_application(:opendsc),
         :ok <- load_application(:opendsc_diameter),
         {:module, :opendsc_assembly_app} <- :code.ensure_loaded(:opendsc_assembly_app) do
      apply(:opendsc_assembly_app, :register_catalogues, [])
    else
      {:error, reason} -> {:error, {:catalogue_registration_failed, reason}}
    end
  end

  defp load_application(app) do
    case Application.load(app) do
      :ok -> :ok
      {:error, {:already_loaded, ^app}} -> :ok
      {:error, reason} -> {:error, {app, reason}}
    end
  end

  defp start_rpc_node(node_name) do
    remote_node = String.to_atom(node_name)

    with true <- loopback_node?(node_name),
         :ok <- configure_loopback_listener(),
         :ok <- start_distribution(node_name),
         true <- :net_kernel.connect_node(remote_node) do
      {:ok, remote_node}
    else
      false ->
        {:error, :distribution_start_failed}

      {:error, reason} ->
        {:error, {:distribution_start_failed, reason}}
    end
  end

  defp start_distribution(node_name) do
    [_name, host] = String.split(node_name, "@", parts: 2)
    local_node_name = String.to_atom("#{cli_node_name()}@#{host}")

    case :net_kernel.start(local_node_name, %{name_domain: :longnames}) do
      {:ok, _pid} -> :ok
      {:error, {:already_started, _pid}} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp configure_loopback_listener do
    :application.set_env(:kernel, :inet_dist_use_interface, {127, 0, 0, 1})
    :ok
  end

  defp cli_node_name do
    String.to_atom("opendsc_backup_cli_#{System.unique_integer([:positive])}")
  end

  defp loopback_host?(host) do
    case :inet.parse_address(String.to_charlist(host)) do
      {:ok, {127, _, _, _}} -> true
      _ -> false
    end
  end

  defp ensure_crypto_started do
    case Application.ensure_all_started(:crypto) do
      {:ok, _} -> :ok
      {:error, reason} -> {:error, {:crypto_start_failed, reason}}
    end
  end

  defp path(value), do: String.to_charlist(value)

  defp usage do
    """
    Usage:
      opendsc-backup create --mode offline|online --output PATH --key-file PATH [--node NAME@LOOPBACK_HOST]
      opendsc-backup restore --input PATH --key-file PATH
      opendsc-backup verify --input PATH --key-file PATH
      opendsc-backup migrate-globals --global-file PATH --output NEW_DIRECTORY --token-file PATH
      opendsc-backup repair-listener-globals --output NEW_DIRECTORY --token-file PATH
      opendsc-backup fresh-reset --output NEW_DIRECTORY --token-file PATH

    Optional paths: --release-root, --bootstrap-file, --diameter-file, --config-state-dir.
    Repeat --external ARCHIVE_PATH=LOCAL_PATH to include or restore external files.
    Migration requires an existing administrator and opendsc.service maintenance execution.
    Source configuration/history/LKG remain unchanged; native audit and its sequence counter advance.
    Audit uncertainty forbids activation or automatic replay of the prepared tree.
    --global-file contains the complete JSON global object, without an enclosing "global" key.
    Listener repair removes obsolete global listen_address/listen_port without changing peers.
    Fresh reset retains current global identity/timers and management credentials, but discards
    peers, routes and prior configuration history. It never activates the prepared tree.
    """
  end
end
