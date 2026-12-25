-module(necto_manifest_provider).
-moduledoc """
Resolve static manifest providers with a compatibility fallback to legacy
application-environment keys.

When a manifest provider is absent or unreadable, the existing application
environment value remains the fallback and emits a payload-free warning.
""".
-export([manifest/1, provider/4]).

-doc "Load an application's static manifest from its priv directory.".
-spec manifest(atom()) -> {ok, map()} | {error, term()}.
manifest(Application) ->
    case code:priv_dir(Application) of
        {error, bad_name} ->
            {error, {manifest_unavailable, Application}};
        Priv ->
            Path = filename:join(Priv, "necto.manifest.json"),
            case file:read_file(Path) of
                {ok, Bytes} ->
                    try
                        {ok, json:decode(Bytes)}
                    catch
                        _:_ -> {error, {malformed_manifest, Application}}
                    end;
                {error, Reason} ->
                    {error, {manifest_unavailable, Application, Reason}}
            end
    end.

-doc "Resolve a manifest provider before the legacy application environment.".
-spec provider(atom(), binary(), atom(), term()) -> term().
provider(Application, Key, EnvironmentKey, Default) ->
    case manifest(Application) of
        {ok, #{<<"providers">> := Providers}} ->
            case maps:get(Key, Providers, undefined) of
                Provider when is_binary(Provider) ->
                    binary_to_atom_safe(Provider);
                _ ->
                    legacy(Application, EnvironmentKey, Default)
            end;
        {error, _} ->
            legacy(Application, EnvironmentKey, Default)
    end.

legacy(Application, EnvironmentKey, Default) ->
    case application:get_env(Application, EnvironmentKey) of
        {ok, Provider} ->
            logger:warning("manifest provider fallback", #{
                application => Application,
                environment_key => EnvironmentKey,
                reason => legacy_application_environment
            }),
            Provider;
        undefined ->
            Default
    end.

binary_to_atom_safe(Binary) ->
    try
        binary_to_existing_atom(Binary, utf8)
    catch
        error:badarg -> binary_to_atom(Binary, utf8)
    end.
