-module(necto_alarm_sup).
-moduledoc <<
    "Supervise the alarm owner, SASL adapter and alarm API.\n\n",
    "## Configuration\n\n",
    "| Parameter | Source | Type | Default | Valid values | Change class | Effect |\n",
    "| --- | --- | --- | --- | --- | --- | --- |\n",
    "| alarm_history_limit | bootstrap | Integer | 1000 | 1 through 100000 | cold | startup failure |\n",
    "| alarm_history_disk_limit | bootstrap | Integer | 100000 | 1 through 1000000 and at least alarm_history_limit | cold | startup failure |\n",
    "| alarm_history_path | bootstrap | Absolute filesystem path | required | Private Linux path outside the release | cold | startup failure |\n",
    "| peers[].id | peer_file | Nonempty UTF-8 string | required | At most 4096 bytes without NUL; unique within the file; duplicates and unknown fields reject the complete document | warm | document rejection |\n",
    "| routes | peer_file | Array | [] | Optional array; non-array fails whole-file validation | hot | document rejection |\n",
    "| routes[].realm | peer_file | Diameter identity | required | Case-insensitive realm key; same Application-Id may have distinct ordered match expressions | hot | document rejection |\n"
>>.
-behaviour(supervisor).
-export([start_link/0, start_link/2, init/1]).
-ifdef(TEST).
-export([start_test_link/2]).
-endif.

-doc "Start the linked alarm subsystem from the latest manager-owned configuration snapshot. Introduced in 0.1.0. Unreleased F10 addition.".
-spec start_link() -> {ok, pid()} | {error, term()} | ignore.
start_link() ->
    Provider = necto_config_provider:configured_provider(),
    case Provider:runtime_config() of
        {ok, Config, Operational, _PeerRevisions} ->
            start_link(Config, maps:get(peers, Operational));
        {error, _} = Error ->
            Error
    end.

-doc "Start the linked alarm subsystem with validated configuration and peers. Introduced in F5 (unreleased).".
-spec start_link(map(), [map()]) -> {ok, pid()} | {error, term()}.
start_link(Config, Peers) ->
    Provider = necto_config_provider:configured_provider(),
    case validated_history(Config) of
        ok ->
            case os:type() of
                {unix, linux} -> start_linux(Config, Peers);
                _ -> Provider:alarm_history(Config, undefined)
            end;
        {error, _} = Error ->
            Error
    end.

start_linux(Config, Peers) ->
    Provider = necto_config_provider:configured_provider(),
    Path = maps:get(alarm_history_path, Config),
    case necto_alarm_roots:protected() of
        {ok, [ReleaseRoot | _]} ->
            case necto_alarm_history_path:validate_syntax(Path) of
                ok ->
                    Probe = necto_alarm_history_names:artifact(Path, ".probe"),
                    case necto_alarm_roots:validate_history(Probe) of
                        {ok, ReleaseRoot} ->
                            case recover_history(Path, ReleaseRoot) of
                                ok ->
                                    start_validated_linux(Path, ReleaseRoot, Config, Peers);
                                {error, Reason} ->
                                    {error, {history_recovery_failed, Reason}}
                            end;
                        {ok, _OtherRoot} ->
                            {error, protected_roots_invalid};
                        {error, Reason} ->
                            {error, {protected_roots_invalid, Reason}}
                    end;
                {error, _} ->
                    Provider:alarm_history(Config, ReleaseRoot)
            end;
        {error, Reason} ->
            {error, {protected_roots_invalid, Reason}}
    end.

start_validated_linux(Path, ReleaseRoot, Config, Peers) ->
    Provider = necto_config_provider:configured_provider(),
    case Provider:alarm_history(Config, ReleaseRoot) of
        {ok, _} ->
            case necto_alarm_roots:validate_history(Path) of
                {ok, ReleaseRoot} ->
                    check_sampler(Path, ReleaseRoot, Config, Peers);
                {ok, _OtherRoot} ->
                    {error, protected_roots_invalid};
                {error, Reason} ->
                    {error, {protected_roots_invalid, Reason}}
            end;
        {error, _} = Error ->
            Error
    end.

recover_history(Path, ReleaseRoot) ->
    Creation = necto_alarm_history_file:recover_create(Path, ReleaseRoot),
    Replacement = necto_alarm_history_install:recover(Path, ReleaseRoot),
    case {Creation, Replacement} of
        {{ok, _}, {ok, _}} ->
            ok;
        {{error, hardlink_path}, {ok, _}} ->
            case necto_alarm_history_path:validate(Path, ReleaseRoot) of
                ok -> ok;
                {error, Reason} -> {error, {Creation, {post_recovery_validation, Reason}}}
            end;
        _ ->
            {error, {Creation, Replacement}}
    end.

check_sampler(Path, ReleaseRoot, Config, Peers) ->
    Context = {Path, ReleaseRoot},
    case necto_alarm_disk_command:check_runtime(Context) of
        ok ->
            ProtectedConfig = Config#{alarm_history_release_root => ReleaseRoot},
            supervisor:start_link(
                {local, ?MODULE}, ?MODULE, {ProtectedConfig, Peers}
            );
        {error, Reason} ->
            {error, {disk_supervision_unavailable, Reason}}
    end.

-ifdef(TEST).
-doc "Start an isolated volatile alarm supervisor for tests only. Introduced in F5 (unreleased).".
start_test_link(Config, Peers) ->
    supervisor:start_link({local, ?MODULE}, ?MODULE, {Config, Peers}).
-endif.

validated_history(
    #{
        alarm_history_limit := Memory,
        alarm_history_disk_limit := Disk,
        alarm_history_path := _Path
    }
) when
    is_integer(Memory),
    Memory >= 1,
    Memory =< 100000,
    is_integer(Disk),
    Disk >= Memory,
    Disk =< 1000000
->
    ok;
validated_history(_) ->
    {error, invalid_history_configuration}.

-doc "Initialize the alarm subsystem supervisor. Introduced in F5 (unreleased).".
init({Config, Peers}) ->
    Provider = necto_config_provider:configured_provider(),
    StoreConfig = Config#{
        alarm_peers => [Id || #{id := Id} <- Peers],
        alarm_realms => lists:usort([
            Provider:identity_realm(Realm)
         || #{realm := Realm} <- maps:get(routes, Config, [])
        ])
    },
    {ok,
        {#{strategy => rest_for_one, intensity => 3, period => 10}, [
            #{id => store, start => {necto_alarm_store, start_link, [StoreConfig]}},
            #{
                id => adapter,
                start => {necto_alarm_adapter, start_link, [alarm_handler, necto_alarm_store]}
            },
            #{id => manager, start => {necto_alarm, start_link, []}},
            #{
                id => pseudonym_health,
                start => {necto_pseudonym_health, start_link, []}
            }
        ]}}.
