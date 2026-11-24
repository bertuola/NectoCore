-module(opendsc_audit_test_support).

-export([seed_administrator/1, start_owner/0, apply/2, rollback/2]).

seed_administrator(Document) ->
    Digest = binary:encode_hex(crypto:hash(sha256, token()), lowercase),
    Document#{
        <<"management_users">> => [
            #{
                <<"user_id">> => <<"diameter-test-admin">>,
                <<"role">> => <<"administrator">>,
                <<"enabled">> => true,
                <<"tokens">> => [
                    #{
                        <<"token_id">> => <<"seed">>,
                        <<"token_digest">> => Digest,
                        <<"created_at">> => 1
                    }
                ]
            }
        ]
    }.

start_owner() ->
    Child = #{
        id => audit,
        start =>
            {opendsc_audit, start_link, [
                #{
                    write => fun(_, _, _) -> ok end,
                    recover => fun(_) -> {ok, []} end,
                    sequence => opendsc_audit:sequence_test()
                }
            ]},
        restart => temporary,
        type => worker,
        modules => [opendsc_audit]
    },
    {ok, _} = supervisor:start_child(opendsc_audit_sup, Child),
    ok.

apply(Version, Document) ->
    opendsc_config:command(token(), {apply, Version, Document}).

rollback(Version, Target) ->
    opendsc_config:command(token(), {rollback, Version, Target}).

token() ->
    <<"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA">>.
