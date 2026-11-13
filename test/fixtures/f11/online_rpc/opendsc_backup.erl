-module(opendsc_backup).

-export([create/1, last_options/0]).

create(Options) ->
    persistent_term:put({?MODULE, last_options}, Options),
    {ok, #{backup_id => <<"rpc-test">>}}.

last_options() ->
    persistent_term:get({?MODULE, last_options}, undefined).
