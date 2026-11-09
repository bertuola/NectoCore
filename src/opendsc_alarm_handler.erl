-module(opendsc_alarm_handler).
-moduledoc <<
    "Forward SASL alarm notifications to the supervised alarm state owner.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-behaviour(gen_event).
-export([init/1, handle_event/2, handle_call/2, handle_info/2, terminate/2, code_change/3]).

-doc "Initialize the SASL event handler. Introduced in F5 (unreleased).".
init({Owner, {alarm_handler, Alarms}}) when is_pid(Owner), is_list(Alarms) ->
    gen_server:cast(Owner, {alarm_event, {initial_alarms, Alarms}}),
    {ok, #{owner => Owner, touched => complete}};
init({mirror, Owner}) when is_pid(Owner) ->
    {ok, #{owner => Owner, touched => #{}, mode => mirror}};
init(Owner) when is_pid(Owner) ->
    {ok, #{owner => Owner, touched => complete}}.

-doc "Forward a supported alarm event from the SASL event handler. Introduced in F5 (unreleased).".
handle_event(
    {set_alarm, {{opendsc_alarm, _, _} = Id, Description}},
    #{mode := mirror, owner := Owner} = State
) ->
    gen_server:cast(Owner, {namespace_set, self(), Id, Description}),
    {ok, touch(Id, State)};
handle_event(
    {clear_alarm, {opendsc_alarm, _, _} = Id},
    #{mode := mirror, owner := Owner} = State
) ->
    gen_server:cast(Owner, {namespace_clear, self(), Id}),
    {ok, touch(Id, State)};
handle_event({set_alarm, {Id, _}} = Event, #{owner := Owner} = State) ->
    forward(Owner, Event, State),
    {ok, touch(Id, State)};
handle_event({clear_alarm, Id} = Event, #{owner := Owner} = State) ->
    forward(Owner, Event, State),
    {ok, touch(Id, State)};
handle_event(_, State) ->
    {ok, State}.

-doc "Handle a synchronous request to the SASL event handler. Introduced in F5 (unreleased).".
handle_call(
    {environment_sample, Owner, Worker, Generation, Result},
    #{mode := mirror, owner := Owner} = State
) when is_pid(Worker), is_reference(Generation) ->
    gen_server:cast(Owner, {environment_sample, self(), Worker, Generation, Result}),
    {ok, ok, State};
handle_call({initial_alarms, Alarms}, #{owner := Owner, touched := Touched} = State) when
    is_list(Alarms), is_map(Touched)
->
    Untouched = [
        Alarm
     || {Id, _} = Alarm <- Alarms,
        not is_opendsc_identity(Id),
        not maps:is_key(Id, Touched)
    ],
    forward(Owner, {initial_alarms, Untouched}, State),
    {ok, ok, State#{touched => complete}};
handle_call(_, State) ->
    {ok, {error, unsupported}, State}.

-doc "Handle an ordinary message delivered to the SASL event handler. Introduced in F5 (unreleased).".
handle_info(_, State) -> {ok, State}.

-doc "Terminate the SASL event handler. Introduced in F5 (unreleased).".
terminate(_, _) -> ok.

-doc "Preserve the SASL event handler state during a code change. Introduced in F5 (unreleased).".
code_change(_, State, _) -> {ok, State}.

forward(Owner, Event, #{mode := mirror}) ->
    gen_server:cast(Owner, {alarm_event, self(), Event});
forward(Owner, Event, _) ->
    gen_server:cast(Owner, {alarm_event, Event}).

touch(_, #{touched := complete} = State) ->
    State;
touch(Id, #{touched := Touched} = State) ->
    State#{touched => Touched#{Id => true}}.

is_opendsc_identity({opendsc_alarm, _, _}) -> true;
is_opendsc_identity(_) -> false.
