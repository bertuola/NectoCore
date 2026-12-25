-module(necto_test_manifest_provider).
-moduledoc "Test replacement provider for manifest-independent core tests.".
-export([manifest/1, provider/4]).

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
