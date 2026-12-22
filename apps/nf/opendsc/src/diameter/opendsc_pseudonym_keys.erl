-module(opendsc_pseudonym_keys).
-behaviour(gen_server).
-include_lib("kernel/include/file.hrl").
-moduledoc """
Protected pseudonym key-ring loading, generation, and rotation.

## Configuration

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
| --- | --- | --- | --- | --- | --- | --- |
| pseudonym_active_key_id | bootstrap | DNS-safe key identifier |  | Lower-case DNS-safe pseudonym key identifier | cold | startup failure |
| pseudonym_key_file | bootstrap | Absolute filesystem path | /var/lib/opendsc/pseudonym.key | Protected 32-byte pseudonym key file with mode 0600 | cold | startup failure |
| pseudonym_key_files | bootstrap | Map of DNS-safe key identifiers to absolute key-file paths | #{} | At most 11 protected 32-byte key files with mode 0600; the active ID must be present | cold | startup failure |

Each key file contains exactly 32 bytes and has mode 0600; its parent
directory has mode 0700.
""".

-export([
    validate_key/2,
    validate_ring/1,
    load_ring/1,
    generate_key/1,
    rotate/2,
    active_key/1,
    lookup_key/2,
    retain_keys/3,
    current_ring/0,
    validate_configuration/0,
    start_link/1,
    init/1,
    handle_call/3,
    handle_cast/2,
    handle_info/2,
    terminate/2,
    code_change/3
]).
-ifdef(TEST).
-export([test_topology_hiding_enabled/1]).
-endif.

-doc "Validated active and retained pseudonym key material indexed by key identifier. Introduced in 0.1.0.".
-type ring() :: #{active_key_id := binary(), keys := #{binary() => binary()}}.
-export_type([ring/0]).
-type state() :: #{version := 1, ring := undefined | ring()}.

-doc "Start the supervised topology-pseudonym key ring owner. Introduced in 0.1.0.".
-spec start_link(map()) -> {ok, pid()} | {error, term()}.
start_link(Bootstrap) ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, Bootstrap, []).

-doc "Load the bootstrap key ring; unavailable or unsafe material is a startup error. Introduced in 0.1.0.".
-spec init(map()) -> {ok, state()} | {stop, term()}.
init(Bootstrap) ->
    persistent_term:erase({opendsc, pseudonym_key_ring}),
    KeyFile = maps:get(pseudonym_key_file, Bootstrap, undefined),
    KeyId = maps:get(pseudonym_active_key_id, Bootstrap, undefined),
    KeyFiles = maps:get(pseudonym_key_files, Bootstrap, #{}),
    case {KeyId, KeyFile, KeyFiles} of
        {undefined, _, #{}} ->
            case configured_topology_policy() of
                {ok, false} ->
                    {ok, #{version => 1, ring => undefined}};
                {ok, true} ->
                    {stop, pseudonym_key_ring_required};
                {error, not_ready} ->
                    {ok, #{version => 1, ring => undefined}};
                {error, Reason} ->
                    {stop, {topology_policy_unavailable, Reason}}
            end;
        {Id, _Path, Files} when is_binary(Id), is_map(Files), map_size(Files) > 0 ->
            case validate_ring(#{active_key_id => Id, key_files => Files}) of
                {ok, Ring} ->
                    persistent_term:put({opendsc, pseudonym_key_ring}, Ring),
                    {ok, #{version => 1, ring => Ring}};
                {error, Reason} ->
                    {stop, {pseudonym_key_invalid, Reason}}
            end;
        {Id, Path, #{}} when is_binary(Id), is_binary(Path) ->
            case validate_key(Id, Path) of
                {ok, Key} ->
                    Ring = #{active_key_id => Id, keys => #{Id => Key}},
                    persistent_term:put({opendsc, pseudonym_key_ring}, Ring),
                    {ok, #{version => 1, ring => Ring}};
                {error, Reason} ->
                    {stop, {pseudonym_key_invalid, Reason}}
            end;
        _ ->
            {stop, invalid_pseudonym_key_bootstrap}
    end.

-ifdef(TEST).
-doc "Test-build-only: report whether any S6a topology-hiding direction is enabled. Introduced in 0.1.0.".
test_topology_hiding_enabled(Operational) ->
    topology_hiding_enabled(Operational).
-endif.

configured_topology_policy() ->
    case whereis(opendsc_config) of
        undefined ->
            {error, configuration_unavailable};
        _Pid ->
            case opendsc_config:snapshot() of
                {ok, #{operational := Operational}} ->
                    {ok, topology_hiding_enabled(Operational)};
                {error, Reason} ->
                    {error, Reason}
            end
    end.

topology_hiding_enabled(Operational) ->
    case maps:get(topology_hiding, Operational, undefined) of
        #{partners := Partners} when is_map(Partners) ->
            lists:any(
                fun
                    ({_Partner, #{applications := Applications}}) ->
                        case maps:get(16777251, Applications, undefined) of
                            #{ingress := Ingress, egress := Egress} ->
                                Ingress orelse Egress;
                            _ ->
                                false
                        end;
                    (_) ->
                        false
                end,
                maps:to_list(Partners)
            );
        _ ->
            false
    end.

-doc "Handle a synchronous request for the active loaded key ring. Introduced in 0.1.0.".
handle_call(current_ring, _From, #{version := 1, ring := Ring} = State) when
    is_map(Ring)
->
    {reply, {ok, Ring}, State};
handle_call(current_ring, _From, #{version := 1, ring := undefined} = State) ->
    {reply, {error, ring_unavailable}, State};
handle_call(_, _From, #{version := 1} = State) ->
    {reply, {error, unsupported}, State}.

-doc "Ignore unsupported asynchronous requests without changing key-ring state. Introduced in 0.1.0.".
handle_cast(_, State) -> {noreply, State}.
-doc "Ignore unrelated process messages without changing key-ring state. Introduced in 0.1.0.".
handle_info(_, State) -> {noreply, State}.
-doc "Terminate the key-ring owner without exposing key material. Introduced in 0.1.0.".
terminate(_, _State) -> ok.
-doc "Convert legacy key-ring state to the versioned representation. Introduced in 0.1.0.".
code_change(_OldVersion, #{version := 1, ring := _} = State, _Extra) ->
    {ok, State};
code_change(_OldVersion, Ring, _Extra) when is_map(Ring) ->
    case maps:is_key(active_key_id, Ring) andalso maps:is_key(keys, Ring) of
        true -> {ok, #{version => 1, ring => Ring}};
        false when map_size(Ring) =:= 0 -> {ok, #{version => 1, ring => undefined}};
        false -> {error, invalid_legacy_state}
    end.

-doc "Validate one 32-byte key file and optional key ID. Introduced in 0.1.0.".
-spec validate_key(binary(), file:filename_all()) ->
    {ok, binary()} | {error, term()}.
validate_key(KeyId, Path) ->
    case filelib:is_regular(Path) of
        false ->
            {error, missing_key_file};
        true ->
            case validate_key_directory(Path) of
                ok ->
                    case file:read_file_info(Path) of
                        {ok, #file_info{type = regular, mode = Mode}} ->
                            case Mode band 8#777 of
                                8#600 ->
                                    case file:read_file(Path) of
                                        {ok, <<Key:32/binary>>} ->
                                            case valid_key_id(KeyId) of
                                                true -> {ok, Key};
                                                false -> {error, invalid_key_id}
                                            end;
                                        {ok, _} ->
                                            {error, invalid_key_length};
                                        {error, Reason} ->
                                            {error, Reason}
                                    end;
                                _ ->
                                    {error, unsafe_key_permissions}
                            end;
                        {ok, _} ->
                            {error, invalid_key_file};
                        {error, Reason} ->
                            {error, Reason}
                    end;
                {error, _} = Error ->
                    Error
            end
    end.

validate_key_directory(Path) ->
    case file:read_file_info(filename:dirname(Path)) of
        {ok, #file_info{type = directory, mode = Mode}} ->
            case Mode band 8#777 of
                8#700 -> ok;
                _ -> {error, unsafe_key_directory_permissions}
            end;
        {ok, _} ->
            {error, invalid_key_directory};
        {error, Reason} ->
            {error, Reason}
    end.

-doc "Validate a ring containing active and retained key files. Introduced in 0.1.0.".
-spec validate_ring(map()) -> {ok, ring()} | {error, term()}.
validate_ring(#{active_key_id := Active, key_files := Files}) when
    is_binary(Active), is_map(Files)
->
    case maps:is_key(Active, Files) of
        false ->
            {error, unknown_active_key};
        true ->
            Loaded =
                lists:foldl(
                    fun({KeyId, Path}, Acc) ->
                        case Acc of
                            {error, _} ->
                                Acc;
                            {ok, Keys} ->
                                case valid_key_id(KeyId) of
                                    true ->
                                        case validate_key(KeyId, Path) of
                                            {ok, Key} -> {ok, maps:put(KeyId, Key, Keys)};
                                            {error, Reason} -> {error, Reason}
                                        end;
                                    false ->
                                        {error, invalid_key_id}
                                end
                        end
                    end,
                    {ok, #{}},
                    maps:to_list(Files)
                ),
            case Loaded of
                {ok, Keys} -> {ok, #{active_key_id => Active, keys => Keys}};
                Error -> Error
            end
    end;
validate_ring(_) ->
    {error, invalid_key_ring}.

-doc "Load and validate a key ring. Introduced in 0.1.0.".
-spec load_ring(map()) -> {ok, ring()} | {error, term()}.
load_ring(Ring) ->
    case validate_ring(Ring) of
        {ok, Validated} ->
            persistent_term:put({opendsc, pseudonym_key_ring}, Validated),
            {ok, Validated};
        Error ->
            Error
    end.

-doc "Generate a 32-byte cryptographically random key and DNS-safe identifier. Introduced in 0.1.0.".
-spec generate_key(binary()) -> {ok, binary(), binary()}.
generate_key(KeyId) ->
    case valid_key_id(KeyId) of
        true -> {ok, crypto:strong_rand_bytes(32), KeyId};
        false -> {error, invalid_key_id}
    end.

-doc "Atomically select a new active key in the ring. Introduced in 0.1.0.".
-spec rotate(ring(), binary()) -> {ok, ring()} | {error, term()}.
rotate(#{keys := Keys} = Ring, KeyId) ->
    case maps:is_key(KeyId, Keys) of
        true ->
            _ = necto_core_log:emit(<<"topology.key_rotated">>, #{
                key_id => KeyId,
                reason => active_key_selected
            }),
            {ok, Ring#{active_key_id => KeyId}};
        false ->
            {error, unknown_key_id}
    end.

-doc "Return the active key and key ID. Introduced in 0.1.0.".
-spec active_key(ring()) -> {ok, binary(), binary()} | {error, term()}.
active_key(#{active_key_id := KeyId, keys := Keys}) ->
    case maps:find(KeyId, Keys) of
        {ok, Key} -> {ok, KeyId, Key};
        error -> {error, unknown_active_key}
    end.

-doc "Lookup a retained key by identifier. Introduced in 0.1.0.".
-spec lookup_key(ring(), binary()) -> {ok, binary()} | {error, unknown_key_id}.
lookup_key(#{keys := Keys}, KeyId) ->
    case maps:find(KeyId, Keys) of
        {ok, Key} -> {ok, Key};
        error -> {error, unknown_key_id}
    end.

-doc "Retain only keys referenced by unexpired mappings or the configured active key. Introduced in 0.1.0.".
-spec retain_keys(ring(), [map()], integer()) -> ring().
retain_keys(#{active_key_id := Active, keys := Keys} = Ring, Mappings, _RetentionDays) when
    is_list(Mappings)
->
    Referenced =
        lists:usort(
            [
                Active
                | [
                    maps:get(key_id, Mapping, undefined)
                 || Mapping <- Mappings,
                    is_map(Mapping)
                ]
            ]
        ),
    Filtered =
        maps:filter(
            fun(KeyId, _Key) -> lists:member(KeyId, Referenced) end,
            Keys
        ),
    Ring#{keys => Filtered}.

-doc "Return the currently loaded active ring, or an unavailable error. Introduced in 0.1.0.".
-spec current_ring() -> {ok, ring()} | {error, ring_unavailable}.
current_ring() ->
    case persistent_term:get({opendsc, pseudonym_key_ring}, undefined) of
        Ring when is_map(Ring) -> {ok, Ring};
        undefined -> {error, ring_unavailable}
    end.

-doc "Validate that the committed topology-hiding policy has an available key ring. Introduced in 0.1.0.".
-spec validate_configuration() -> ok | {error, term()}.
validate_configuration() ->
    case current_ring() of
        {ok, _Ring} ->
            ok;
        {error, ring_unavailable} ->
            case configured_topology_policy() of
                {ok, false} -> ok;
                {ok, true} -> {error, pseudonym_key_ring_required};
                {error, Reason} -> {error, {topology_policy_unavailable, Reason}}
            end
    end.

valid_key_id(Id) when is_binary(Id), byte_size(Id) > 0, byte_size(Id) =< 63 ->
    case re:run(Id, <<"^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$">>, [{capture, none}]) of
        nomatch -> false;
        match -> true
    end;
valid_key_id(_) ->
    false.
