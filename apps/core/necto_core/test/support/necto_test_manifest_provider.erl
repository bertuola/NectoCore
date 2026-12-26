-module(necto_test_manifest_provider).
-moduledoc "Test replacement provider for manifest-independent core tests.".
-export([manifest/1, provider/4, with_provider/1, assert_dra_modules_unloaded/0]).

-doc "Return a minimal manifest for core test applications.".
-spec manifest(atom()) -> {ok, map()}.
manifest(Application) ->
    {ok, #{
        <<"name">> => atom_to_binary(Application, utf8),
        <<"kind">> => <<"core">>,
        <<"redundancy">> => #{
            <<"modes">> => [<<"A">>],
            <<"default">> => <<"A">>
        },
        <<"providers">> => #{}
    }}.

-doc "Return test provider replacements without loading DRA modules.".
-spec provider(atom(), binary(), atom(), term()) -> term().
provider(necto_core, <<"config_provider">>, _, _) -> necto_test_config_provider;
provider(_, _, _, Default) -> Default.

-doc "Run a test with this module replacing the core manifest provider.".
-spec with_provider(fun(() -> Result)) -> Result when Result :: term().
with_provider(Fun) ->
    Previous = application:get_env(necto_core, test_manifest_provider),
    ok = application:set_env(necto_core, test_manifest_provider, ?MODULE),
    try
        Fun()
    after
        case Previous of
            {ok, Provider} -> ok = application:set_env(necto_core, test_manifest_provider, Provider);
            undefined -> ok = application:unset_env(necto_core, test_manifest_provider)
        end
    end.

-doc "Fail if a DRA application module has been loaded into a core test VM.".
-spec assert_dra_modules_unloaded() -> ok.
assert_dra_modules_unloaded() ->
    Modules = [
        opendsc,
        opendsc_config,
        opendsc_registry,
        opendsc_diameter_events,
        opendsc_diameter_alarms,
        opendsc_catalogue_compat
    ],
    Available = [Module || Module <- Modules, code:which(Module) =/= non_existing],
    case Available of
        [] -> ok;
        _ -> error({dra_modules_on_code_path, Available})
    end.
