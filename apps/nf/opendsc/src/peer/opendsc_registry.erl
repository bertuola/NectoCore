-module(opendsc_registry).
-behaviour(gen_server).
-moduledoc <<
    "Serialized connection associations, inbound reservations, and terminal lifecycle events. The registry owns connection state in a private ETS table and emits only allowlisted diagnostics.\n\n",
    "## Configuration\n\n",
    "| Parameter | Source | Type | Default | Valid values | Change class | Effect |\n",
    "| --- | --- | --- | --- | --- | --- | --- |\n",
    "| global.origin_host | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | warm | document rejection |\n",
    "| global.origin_realm | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | warm | document rejection |\n",
    "| global.tc_ms | peer_file | Positive integer (ms) | required | Greater than zero | warm | document rejection |\n",
    "| global.tw_ms | peer_file | Integer (ms) | required | 6000 or greater | warm | document rejection |\n",
    "| global.capx_timeout_ms | peer_file | Positive integer (ms) | required | Greater than zero | warm | document rejection |\n",
    "| global.dpa_timeout_ms | peer_file | Positive integer (ms) | required | Greater than zero | warm | document rejection |\n",
    "| peers[].id | peer_file | Nonempty UTF-8 string | required | At most 4096 bytes without NUL; unique within the file; duplicates and unknown fields reject the complete document | warm | document rejection |\n",
    "| peers[].diameter_host | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot; duplicate hosts are case-insensitive | warm | document rejection |\n",
    "| peers[].diameter_realm | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | warm | document rejection |\n",
    "| peers[].direction | peer_file | Enum | required | inbound or outbound; unknown JSON fields reject the complete document | warm | document rejection |\n",
    "| peers[].enabled | peer_file | Boolean | true | true enables the peer; false retires outbound attempts and inbound admission; OTP retires active transports | warm | document rejection |\n",
    "| peers[].address | peer_file | Literal IP address | required | IPv4 or IPv6 accepted by inet:parse_address/1; exactly one of address or addresses | warm | document rejection |\n",
    "| peers[].port | peer_file | Integer | required | Outbound only, 1 through 65535; forbidden for inbound peers | warm | document rejection |\n",
    "| peers[].local_address | peer_file | Literal IP address | required | Required for every peer, inbound or outbound; exactly one of local_address or local_addresses; family must match address | warm | document rejection |\n",
    "| peers[].local_port | peer_file | Integer | inbound required, outbound 0 | Inbound 1 through 65535; outbound 0 through 65535 with 0 selecting an ephemeral port | warm | document rejection |\n",
    "| peers[].addresses | peer_file | Array of literal IP addresses | none | SCTP only; one or two distinct addresses of one family; exclusive with address; count must equal local_addresses | warm | document rejection |\n",
    "| peers[].local_addresses | peer_file | Array of literal IP addresses | none | SCTP only; one or two distinct addresses of one family; exclusive with local_address | warm | document rejection |\n",
    "| peers[].transport | peer_file | Enum | tcp | tcp or sctp | warm | document rejection |\n",
    "| peers[].sctp_parameters | peer_file | Nonempty string | optional | SCTP peers only; name of a sctp_parameter_sets entry or default; omitted selects the built-in default set | warm | document rejection |\n",
    "| routes | peer_file | Array | [] | Optional array; non-array fails whole-file validation | hot | document rejection |\n",
    "| routes[].realm | peer_file | Diameter identity | required | Case-insensitive realm key; same Application-Id may have distinct ordered match expressions | hot | document rejection |\n",
    "| routes[].peer_id | peer_file | Nonempty string | optional | Legacy alternative to peers; exact id of a retained valid peer | hot | document rejection |\n",
    "| routes[].peers | peer_file | Array of candidates | required with peer id alternative | Nonempty; at most four named-route candidates; unique exact retained peer IDs | hot | document rejection |\n"
>>.
-type identifier_context() :: #{
    peer_id := opendsc_config:peer_id(),
    peer_origin_host := opendsc_config:host(),
    peer_origin_realm := opendsc_config:realm(),
    configured_origin_host := opendsc_config:host(),
    configured_origin_realm := opendsc_config:realm()
}.
-type doic_error() :: atom() | {uncertain, term()}.
-define(DOIC_CALL_TIMEOUT_MS, 5000).
-define(DOIC_EVENT_TIMEOUT_MS, 100).
-export([
    start_link/0, start_link/1,
    begin_owner/3, begin_owner/4,
    attach/2,
    sctp_accepted/1,
    endpoints/6,
    sctp_endpoints/7,
    admit/3,
    disconnect/6
]).
-export([stopping/0, service_event/1, peer_up/1, request_rejected/3, request_rejected/4]).
-export([
    metadata/2,
    socket_failed/2,
    connect_start_failed/2,
    local_socket_started/1,
    connect_start_result/1,
    close_owned/0,
    await_terminal/1
]).
-export([
    routing_peer/2,
    routing_peer/3,
    routing_authorized/3,
    routing_owners/1,
    routing_context/1,
    routing_transport/1,
    peer_process_context/0,
    peer_snapshot/3,
    transport_context/1,
    path_context/2,
    routing_event/3,
    doic_routing_event/3
]).
-export([stage_peer/3, abort_change/1, retire_transport/1, retire_transport/2, await_transport/2]).
-export([
    adopt_doic_publication/1,
    begin_doic_publication/2,
    end_doic_publication/2,
    doic_publication_status/0,
    doic_apply/4,
    doic_lookup/3,
    doic_route_conditions/3,
    doic_candidate_conditions/2,
    doic_select/4
]).
-export([
    prepare_listener/0, listener_result/1, await_listener/0, quiescent/0, service_configuration/1
]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-ifdef(TEST).
-export([test_doic_clock/1]).
-define(DOIC_CLOCK_KEY, {?MODULE, doic_clock}).

-doc "Test-build-only: install or clear a monotonic clock for DOIC expiry and recovery. Introduced in 0.1.0.".
-spec test_doic_clock(undefined | fun((doic, clock) -> integer())) -> ok.
test_doic_clock(undefined) ->
    opendsc_test_hook:clear(?DOIC_CLOCK_KEY);
test_doic_clock(Hook) when is_function(Hook, 2) ->
    opendsc_test_hook:install(?DOIC_CLOCK_KEY, Hook).

doic_now() ->
    case opendsc_test_hook:dispatch(?DOIC_CLOCK_KEY, [doic, clock]) of
        undefined -> erlang:monotonic_time(millisecond);
        Time when is_integer(Time) -> Time
    end.
-else.
doic_now() -> erlang:monotonic_time(millisecond).
-endif.

-doc "Start from the latest manager-owned configuration snapshot. Returns the linked server pid or start error. Introduced in 0.1.0. Unreleased F10 addition.".
-spec start_link() -> {ok, pid()} | ignore | {error, term()}.
start_link() ->
    case opendsc_config:runtime_config() of
        {ok, Config, Operational, _PeerRevisions} ->
            start_link({Config, maps:get(peers, Operational)});
        {error, _} = Error ->
            Error
    end.

-doc "Start the locally registered gen_server with decoded peers and optional validated configuration. Returns the linked server pid or start error. Introduced in 0.1.0.".
-spec start_link(
    [opendsc_config:peer()]
    | {opendsc_config:config(), [opendsc_config:peer()]}
) -> {ok, pid()} | ignore | {error, term()}.
start_link(Peers) -> gen_server:start_link({local, ?MODULE}, ?MODULE, Peers, []).

-doc "Synchronize an empty registry with the authority's already-published generation. Only the registered configuration authority may call it. Introduced in 0.1.0.".
-spec adopt_doic_publication(pos_integer()) -> ok | {error, doic_error()}.
adopt_doic_publication(Version) ->
    doic_call({adopt_doic_publication, Version}).

-doc "Enter a DOIC publication transition and pause routing checks until overload conditions are revalidated. Only the registered configuration authority may call it. Introduced in 0.1.0.".
-spec begin_doic_publication(reference(), pos_integer()) -> ok | {error, doic_error()}.
begin_doic_publication(Token, Version) ->
    doic_call({begin_doic_publication, Token, Version}).

-doc "Finish a DOIC transition only after the matching snapshot is published. Only the initiating configuration authority may call this function. Introduced in 0.1.0.".
-spec end_doic_publication(reference(), pos_integer()) -> ok | {error, doic_error()}.
end_doic_publication(Token, Version) ->
    doic_call({end_doic_publication, Token, Version}).

-doc "Return the published DOIC generation, or an explicit error while it is unavailable or transitioning. This transition primitive is not an authorization or routing decision. Introduced in 0.1.0.".
-spec doic_publication_status() -> {ok, pos_integer()} | {error, doic_error()}.
doic_publication_status() ->
    doic_call(doic_publication_status).

-doc "Apply a normalized received overload report only for the currently authorized, connected transaction source. Introduced in 0.1.0.".
-spec doic_apply(pid(), opendsc_config:peer_id(), map(), map()) ->
    {ok, applied | ignored} | {error, doic_error()}.
doic_apply(Owner, PeerId, Context, Report) ->
    Deadline = erlang:monotonic_time(millisecond) + ?DOIC_CALL_TIMEOUT_MS,
    doic_call({doic_apply, Owner, PeerId, Context, Report, Deadline}).

-doc "Read the transient overload condition and any recovery for an application and target; unavailable or transitioning state is explicit. Introduced in 0.1.0.".
-spec doic_lookup(non_neg_integer(), host | realm | peer, binary()) ->
    {ok, map() | not_found} | {error, doic_error()}.
doic_lookup(Application, Scope, Target) ->
    doic_call({doic_lookup, Application, Scope, Target}).

-doc """
Read Host, Realm and Peer conditions in one serialized, currently authorized
route check. The result is a snapshot, not a reservation against later
configuration changes. Introduced in 0.1.0.
""".
-spec doic_route_conditions(pid(), opendsc_config:peer_id(), map()) ->
    {ok, #{host := map() | not_found, realm := map() | not_found, peer := map() | not_found}}
    | {error, doic_error()}.
doic_route_conditions(Owner, PeerId, Context) ->
    doic_call({doic_route_conditions, Owner, PeerId, Context}).

-doc """
Read overload conditions and authorization for all proposed route candidates
in one serialized registry operation. Candidate denials are explicit;
publication transitions pause the entire batch. The result is a snapshot,
not a reservation. `sampled_at` is the shared monotonic millisecond timestamp
for expiry and recovery calculations. Introduced in 0.1.0.
""".
-spec doic_candidate_conditions([{pid(), opendsc_config:peer_id()}], map()) ->
    {ok, #{
        sampled_at := integer(),
        candidates := [{pid(), opendsc_config:peer_id(), {ok, map()} | {error, unauthorized}}]
    }}
    | {error, doic_error()}.
doic_candidate_conditions(Candidates, Context) ->
    doic_call({doic_candidate_conditions, Candidates, Context}).

-doc """
Authorize and sample a candidate batch, then perform weighted selection
within the registry's publication boundary. Scope draws must be independent
uniform basis-point samples. A selected connection can still retire after
the decision; callers must handle transport failure. Introduced in 0.1.0.
""".
-spec doic_select([{pid(), opendsc_config:peer_id()}], [map()], map(), {0..9999, 0..9999, 0..9999}) ->
    {ok, #{selected := none | {pid(), map()}, abated := list(), denied := list()}}
    | {error, doic_error()}.
doic_select(Candidates, Pool, Context, Draws) ->
    doic_call({doic_select, Candidates, Pool, Context, Draws}).

doic_call(Request) ->
    case whereis(?MODULE) of
        undefined ->
            {error, unavailable};
        Registry ->
            try gen_server:call(Registry, Request, ?DOIC_CALL_TIMEOUT_MS) of
                Result -> Result
            catch
                exit:{Reason, {gen_server, call, _}} -> {error, {uncertain, Reason}}
            end
    end.

-doc "Associate an owner process with a transport reference and accept/connect role. Returns ok or a stopping error. Introduced in 0.1.0.".
begin_owner(Owner, Ref, Type) -> begin_owner(Owner, Ref, Type, undefined).
-doc "Synchronously associate an owner process and transport Ref with an optional configured peer or staged generation token before transport start; returns ok or an explicit error. Introduced in 0.1.0.".
begin_owner(Owner, Ref, Type, Peer) ->
    gen_server:call(?MODULE, {begin_owner, Owner, Ref, Type, Peer}).
-doc "Attach the TCP process to its previously registered owner and return ok. Introduced in 0.1.0.".
attach(Owner, Tcp) -> gen_server:call(?MODULE, {attach, Owner, Tcp}).
-doc "Mark an accepted SCTP association before endpoint discovery so early closure retains an anonymous lifecycle record. Returns ok or an explicit error. Introduced in 0.1.0.".
-spec sctp_accepted(pid()) -> ok | {error, missing_sctp_accept_owner}.
sctp_accepted(Transport) -> gen_server:call(?MODULE, {sctp_accepted, Transport}).
-doc "Record the accepted socket and actual local/remote endpoints for a TCP process. Returns ok. Introduced in 0.1.0.".
endpoints(Tcp, Socket, Local, LPort, Remote, RPort) ->
    gen_server:call(?MODULE, {endpoints, Tcp, Socket, Local, LPort, Remote, RPort}).
-doc "Record a definitive outbound transport-start failure before a transport process can be attached; returns ok or an explicit owner error. Introduced in 0.1.0.".
-spec connect_start_failed(pid(), term()) -> ok | {error, unknown_connect_owner}.
connect_start_failed(Owner, Reason) ->
    gen_server:call(?MODULE, {connect_start_failed, Owner, Reason}).
-doc "Record actual SCTP address sets for a live registered transport; refreshes do not repeat association-up events. Returns ok or {error, closed_owner}. Introduced in 0.1.0.".
sctp_endpoints(Pid, Socket, Locals, LPort, Remotes, RPort, Device) ->
    gen_server:call(
        ?MODULE, {sctp_endpoints, Pid, Socket, Locals, LPort, Remotes, RPort, Device}
    ).
-doc "Evaluate observed peer identity and endpoint against configured peers; returns ok, discard, or Diameter result code 3010. Introduced in 0.1.0.".
-spec admit(pid(), opendsc_config:host(), opendsc_config:realm()) ->
    ok | discard | 3010.
admit(Owner, Host, Realm) -> gen_server:call(?MODULE, {admit, Owner, Host, Realm}).
-doc "Observe a sent or received base-protocol disconnect message and update connection lifecycle state. Returns ok. Introduced in 0.1.0.".
disconnect(Tcp, Direction, Request, Hop, End, Cause) ->
    gen_server:call(?MODULE, {disconnect, Tcp, Direction, Request, Hop, End, Cause}).
-doc "Reject new connection associations and return ok. Introduced in 0.1.0.".
stopping() -> gen_server:call(?MODULE, stopping).
-doc "Process a Diameter service event and update peer lifecycle state; unknown events are ignored. Returns ok. Introduced in 0.1.0.".
service_event(Info) -> gen_server:call(?MODULE, {service_event, Info}).
-doc "Record successful peer admission and return ok. Introduced in 0.1.0.".
peer_up(Owner) -> gen_server:call(?MODULE, {peer_up, Owner}).
-doc "Record a rejected request using default result 3002. Returns ok. Introduced in 0.1.0.".
request_rejected(Owner, Command, App) -> request_rejected(Owner, Command, App, 3002).
-doc "Record a rejected request with its command, application, and result code. Returns ok. Introduced in 0.1.0.".
request_rejected(Owner, Command, App, Result) ->
    gen_server:call(?MODULE, {request_rejected, Owner, Command, App, Result}).
-doc "Attach allowlisted capability metadata to an associated owner; returns ok even if the association is missing, after emitting an integration diagnostic. Introduced in 0.1.0.".
metadata(Owner, Fields) -> gen_server:call(?MODULE, {metadata, Owner, Fields}).
-doc "Check a revisionless legacy owner against its admitted peer ID; generation-bound owners are denied and must use routing_peer/3. The caller must additionally check public Diameter connection watchdog state and exchanged application capabilities. Introduced in 0.1.0. Unreleased F3 addition.".
-spec routing_peer(diameter:peer_ref(), opendsc_config:peer_id()) -> boolean().
routing_peer(Owner, PeerId) ->
    gen_server:call(?MODULE, {routing_peer, Owner, PeerId}).
-doc "Check that an admitted transport owner matches the selected peer definition revision and is not retiring. The caller must additionally enforce its captured snapshot and public Diameter connection/capability state. Introduced in 0.1.0. Unreleased F10 addition.".
-spec routing_peer(diameter:peer_ref(), opendsc_config:peer_id(), term()) -> boolean().
routing_peer(Owner, PeerId, Revision) ->
    gen_server:call(?MODULE, {routing_peer, Owner, PeerId, Revision}).

-doc "Check current screening policy and both associations atomically with configuration publication. Returns false if authorization cannot be established. Introduced in 0.1.0.".
-spec routing_authorized(diameter:peer_ref(), opendsc_config:peer_id(), map()) -> boolean().
routing_authorized(Owner, PeerId, Context) ->
    gen_server:call(?MODULE, {routing_authorized, Owner, PeerId, Context}).
-doc "Return admitted owners for a configured peer ID, including staged-generation owners; callers must use routing_peer/3 for revision eligibility. Candidates still require public Diameter connection watchdog and capability checks. Introduced in 0.1.0. Unreleased F3 addition.".
-spec routing_owners(opendsc_config:peer_id()) -> [diameter:peer_ref()].
routing_owners(Id) -> gen_server:call(?MODULE, {routing_owners, Id}).
-doc "Snapshot only allowlisted ingress diagnostics for request-local late-failure observations; never return connectivity or payload state. Introduced in 0.1.0. Unreleased F3 addition.".
-spec routing_context(diameter:peer_ref()) -> map().
routing_context(Owner) -> gen_server:call(?MODULE, {routing_context, Owner}).
-doc "Return the observed transport for a registered owner, or undefined if unknown. Introduced in 0.1.0.".
-spec routing_transport(diameter:peer_ref()) -> tcp | sctp | undefined.
routing_transport(Owner) -> gen_server:call(?MODULE, {routing_transport, Owner}).
-doc "Return the current caller's admitted peer context for assigning its internal process label. Introduced in 0.1.0.".
-spec peer_process_context() -> map().
peer_process_context() -> gen_server:call(?MODULE, peer_process_context).
-doc """
Join validated configured peers/revisions with serialized registry observations
and a trusted `opendsc_service:peer_connections/0` result. Only allowlisted
configuration, an administrative state and an observed state are returned,
never owners, sockets or capabilities. A disabled configured peer is always
reported as disconnected regardless of stale owner observations.
Connected requires current admission, revision, up observation and public
Diameter liveness. Retiring owners are closing; other tracked owners are
connecting, including watchdog recovery; absent/terminal owners are
disconnected. An inbound acceptor waiting for a socket is not a connection.
The caller must fence configuration/service-owner changes
around this query, as `opendsc:peers/0` does. Stopping is explicitly not ready.
A connected peer also carries `negotiated_applications`: the sorted local,
remote and common Application-Id lists from its CER/CEA exchange.
Introduced in 0.1.0. F15 addition.
""".
-spec peer_snapshot([opendsc_config:peer()], map(), #{pid() => true}) ->
    {ok, [
        #{
            configured := map(),
            administrative_state := enabled | disabled,
            state := connected | disconnected | connecting | closing,
            negotiated_applications => #{
                local := [non_neg_integer()],
                remote := [non_neg_integer()],
                common := [non_neg_integer()]
            }
        }
    ]}
    | {error, invalid_request | not_ready}.
peer_snapshot(Peers, Revisions, Live) when is_list(Peers), is_map(Revisions), is_map(Live) ->
    case
        lists:all(
            fun
                (#{id := Id}) -> is_binary(Id) andalso maps:is_key(Id, Revisions);
                (_) -> false
            end,
            Peers
        )
    of
        true -> gen_server:call(?MODULE, {peer_snapshot, Peers, Revisions, Live});
        false -> {error, invalid_request}
    end;
peer_snapshot(_, _, _) ->
    {error, invalid_request}.
-doc "Snapshot only allowlisted diagnostics for a registered transport process, including its admitted peer identity; never return connectivity or payload state. Introduced in 0.1.0.".
-spec transport_context(pid()) -> map().
transport_context(Transport) -> gen_server:call(?MODULE, {transport_context, Transport}).
-doc "Check an SCTP path for a registered transport or its owner against serialized admission, liveness, generation and observed-address state, returning only allowlisted context. Introduced in 0.1.0.".
-spec path_context(pid(), inet:ip_address()) ->
    {ok, map()} | {ignore, atom(), map()}.
path_context(Transport, Address) ->
    gen_server:call(?MODULE, {path_context, Transport, Address}).
-doc "Emit a routing observation with the actual ingress connection context and safe message fields. Introduced in 0.1.0. Unreleased F3 addition.".
-spec routing_event(diameter:peer_ref(), binary(), map()) -> ok.
routing_event(Owner, Event, Fields) ->
    gen_server:call(
        ?MODULE, {routing_event, Owner, Event, Fields, necto_trace:current_context()}
    ).

-doc """
Emit a DOIC routing observation with a bounded wait. An unavailable or
uncertain diagnostic delivery is returned explicitly and does not change the
application answer. Introduced in 0.1.0.
""".
-spec doic_routing_event(diameter:peer_ref(), binary(), map()) -> ok | {error, doic_error()}.
doic_routing_event(Owner, Event, Fields) ->
    Deadline = erlang:monotonic_time(millisecond) + ?DOIC_EVENT_TIMEOUT_MS,
    case whereis(?MODULE) of
        undefined ->
            {error, unavailable};
        Registry ->
            try
                gen_server:call(
                    Registry,
                    {doic_routing_event, Owner, Event, Fields, necto_trace:current_context(),
                        Deadline},
                    ?DOIC_EVENT_TIMEOUT_MS
                )
            of
                Result -> Result
            catch
                exit:{Reason, {gen_server, call, _}} -> {error, {uncertain, Reason}}
            end
    end.
-doc "Stage a configured peer definition and return synchronous transport-start metadata for its generation. Introduced in 0.1.0. Unreleased F10 addition.".
-spec stage_peer(reference(), opendsc_config:peer(), term()) -> {ok, map()} | {error, atom()}.
stage_peer(ChangeId, Peer, Revision) ->
    gen_server:call(?MODULE, {stage_peer, ChangeId, Peer, Revision}).
-doc "Discard all staged peer generations for a failed startup change after their owners have terminated. Returns ok or generation_in_use. Introduced in 0.1.0. Unreleased F10 addition.".
-spec abort_change(reference()) -> ok | {error, generation_in_use}.
abort_change(ChangeId) -> gen_server:call(?MODULE, {abort_change, ChangeId}).
-doc "Retire all owners associated with an exact transport Ref and fence new starts on it. Returns ok. Introduced in 0.1.0. Unreleased F10 addition.".
-spec retire_transport(term()) -> ok.
retire_transport(Ref) -> gen_server:call(?MODULE, {retire_transport, Ref}).
-doc "Retire an exact transport Ref with its staged generation, including when no owner has started yet. Reject inconsistent or retired bindings. Introduced in 0.1.0. Unreleased F10 addition.".
-spec retire_transport(term(), map()) -> ok | {error, atom()}.
retire_transport(Ref, Metadata) -> gen_server:call(?MODULE, {retire_transport, Ref, Metadata}).
-doc "Join all owners associated with an exact retired transport Ref until the monotonic deadline. Returns ok or a terminal-join timeout. Introduced in 0.1.0. Unreleased F10 addition.".
-spec await_transport(term(), integer()) -> ok | {error, terminal_join_timeout}.
await_transport(Ref, Deadline) ->
    gen_server:call(
        ?MODULE,
        {await_transport, Ref, Deadline},
        max(1, Deadline - erlang:monotonic_time(millisecond)) + 100
    ).
-doc "Record a socket startup failure and return ok. Introduced in 0.1.0.".
socket_failed(Tcp, Reason) -> gen_server:call(?MODULE, {socket_failed, Tcp, Reason}).
-doc "Return the observed local startup result for an exact outbound Ref: pending, ready, or a confirmed local-socket failure. Remote connection errors count as ready because peer availability is network-driven. Introduced in 0.1.0. Unreleased F10 addition.".
-spec connect_start_result(term()) -> pending | ready | {error, {local_start_failed, term()}}.
connect_start_result(Ref) -> gen_server:call(?MODULE, {connect_start_result, Ref}).
-doc "Record that the local socket for an exact registered transport owner started successfully. Returns ok or an explicit owner error. Introduced in 0.1.0. Unreleased F10 addition.".
-spec local_socket_started(pid()) -> ok | {error, missing_owner | wrong_transport}.
local_socket_started(Owner) -> gen_server:call(?MODULE, {local_socket_started, Owner}).
-doc "Close owned sockets and owner processes during bounded forced teardown. Returns ok. Introduced in 0.1.0.".
close_owned() -> gen_server:call(?MODULE, close_owned).
-doc "Wait for terminal connection observations until the monotonic deadline; returns ok or a terminal-join timeout. Introduced in 0.1.0.".
await_terminal(Deadline) ->
    gen_server:call(
        ?MODULE,
        {await_terminal, Deadline},
        max(1, Deadline - erlang:monotonic_time(millisecond)) + 100
    ).
-doc "Prepare the listener startup handshake and clear stopping state. Returns ok. Introduced in 0.1.0.".
prepare_listener() -> gen_server:call(?MODULE, prepare_listener).
-doc "Publish the listener startup result to any waiter and return ok. Introduced in 0.1.0.".
listener_result(Result) -> gen_server:call(?MODULE, {listener_result, Result}).
-doc "Wait up to six seconds for listener startup and return its result or timeout. Introduced in 0.1.0.".
await_listener() -> gen_server:call(?MODULE, await_listener, 6000).

-doc "Prove that no owned connection process remains before a global service change. Introduced in 0.1.0.".
-spec quiescent() -> ok | {error, not_quiescent}.
quiescent() -> gen_server:call(?MODULE, quiescent).

-doc "Update cached effective settings only for the quiescent service owner; published peer definitions remain snapshot-owned. Introduced in 0.1.0.".
-spec service_configuration(opendsc_config:config()) ->
    ok | {error, not_quiescent | authorization_denied}.
service_configuration(Config) -> gen_server:call(?MODULE, {service_configuration, Config}).

-doc "Initialize private registry state from decoded peers, or from validated configuration and peers. This is the gen_server callback. Introduced in 0.1.0.".
-spec init(
    [opendsc_config:peer()]
    | {opendsc_config:config(), [opendsc_config:peer()]}
) -> {ok, map()}.
init({C, Peers}) ->
    {ok, S} = init(Peers),
    T = maps:get(table, S),
    lists:foreach(
        fun({Realm, Route}) ->
            true = ets:insert(T, {{route, Realm}, Route})
        end,
        configured_realm_routes(maps:get(routes, C, []))
    ),
    {ok, condition_init(C, Peers, S#{config => C})};
init(Peers) ->
    proc_lib:set_label(peer_registry),
    {ok, #{
        state_version => 6,
        doic_publication => not_ready,
        doic_waiters => [],
        doic_alarm_peers => #{},
        doic_alarm_timer => undefined,
        local_alarm_observation => undefined,
        table => ets:new(?MODULE, [set, private, {read_concurrency, true}]),
        peers => Peers,
        config => #{},
        stopping => false,
        service_active => false,
        attempts => #{},
        recovery_refs => #{},
        reservations => #{},
        generations => #{},
        transport_generations => #{},
        retired_transports => #{},
        transport_waiters => #{},
        monitors => #{},
        conditions => undefined,
        condition_version => undefined,
        condition_revisions => #{},
        condition_store_monitor => undefined,
        condition_timer => undefined,
        condition_pending => #{}
    }}.

-doc "Handle registry requests, serialize connection/admission state, and return the corresponding reply or deferred waiter state. This is the gen_server callback. Introduced in 0.1.0.".
handle_call({adopt_doic_publication, _}, _, #{stopping := true} = S) ->
    {reply, {error, not_ready}, S};
handle_call({adopt_doic_publication, Version}, {Owner, _}, S) ->
    Result =
        case Owner =:= whereis(opendsc_config) of
            false -> {error, authorization_denied};
            true -> adopt_doic_publication_state(Version, Owner, S)
        end,
    case Result of
        {ok, Next} -> {reply, ok, Next};
        {error, Reason} -> {reply, {error, Reason}, S}
    end;
handle_call({begin_doic_publication, _, _}, _, #{stopping := true} = S) ->
    {reply, {error, not_ready}, S};
handle_call({begin_doic_publication, Token, Version}, {Owner, _}, S) ->
    Result =
        case Owner =:= whereis(opendsc_config) of
            false -> {error, authorization_denied};
            true -> begin_doic_publication_state(Token, Version, Owner, S)
        end,
    case Result of
        {ok, Next} -> {reply, ok, Next};
        {error, Reason} -> {reply, {error, Reason}, S}
    end;
handle_call({end_doic_publication, _, _}, _, #{stopping := true} = S) ->
    {reply, {error, not_ready}, S};
handle_call({end_doic_publication, Token, Version}, {Owner, _}, S) ->
    Result =
        case Owner =:= whereis(opendsc_config) of
            false -> {error, authorization_denied};
            true -> end_doic_publication_state(Token, Version, Owner, S)
        end,
    case Result of
        {ok, Next} -> {reply, ok, release_doic_waiters(Next)};
        {error, Reason} -> {reply, {error, Reason}, S}
    end;
handle_call(doic_publication_status, _, #{stopping := true} = S) ->
    {reply, {error, not_ready}, S};
handle_call(doic_publication_status, _, #{doic_publication := not_ready} = S) ->
    {reply, {error, not_ready}, S};
handle_call(doic_publication_status, _, #{doic_publication := {transition, _, _, _}} = S) ->
    {reply, {error, transitioning}, S};
handle_call(doic_publication_status, _, #{doic_publication := {ready, Owner, Version}} = S) ->
    Reply =
        case {whereis(opendsc_config), opendsc_config:published_snapshot()} of
            {Owner, {ok, #{version := Version}}} -> {ok, Version};
            _ -> {error, not_ready}
        end,
    {reply, Reply, S};
handle_call({doic_apply, _, _, _, _, _}, _, #{stopping := true} = S) ->
    {reply, {error, not_ready}, S};
handle_call({doic_apply, _, _, _, _, _}, _, #{doic_publication := {transition, _, _, _}} = S) ->
    {reply, {error, transitioning}, S};
handle_call({doic_apply, Owner, PeerId, Context, Report, Deadline}, {Caller, _}, S) when
    is_integer(Deadline)
->
    case live_doic_caller(Caller, Deadline) of
        true -> {reply, apply_doic_report(Owner, PeerId, Context, Report, Caller, Deadline, S), S};
        false -> {reply, {error, expired}, S}
    end;
handle_call({doic_apply, _, _, _, _}, _, S) ->
    {reply, {error, expired}, S};
handle_call({doic_lookup, _, _, _}, _, #{stopping := true} = S) ->
    {reply, {error, not_ready}, S};
handle_call(
    {doic_lookup, _, _, _} = Request, From, #{doic_publication := {transition, _, _, _}} = S
) ->
    {noreply, S#{doic_waiters => [{From, Request} | maps:get(doic_waiters, S)]}};
handle_call({doic_lookup, Application, Scope, Target}, _, S) ->
    {reply, lookup_doic(Application, Scope, Target, S), S};
handle_call({doic_route_conditions, _, _, _}, _, #{stopping := true} = S) ->
    {reply, {error, not_ready}, S};
handle_call(
    {doic_route_conditions, _, _, _} = Request,
    From,
    #{doic_publication := {transition, _, _, _}} = S
) ->
    {noreply, S#{doic_waiters => [{From, Request} | maps:get(doic_waiters, S)]}};
handle_call({doic_route_conditions, Owner, PeerId, Context}, _, S) ->
    {reply, route_doic_conditions(Owner, PeerId, Context, S), S};
handle_call({doic_candidate_conditions, _, _}, _, #{stopping := true} = S) ->
    {reply, {error, not_ready}, S};
handle_call(
    {doic_candidate_conditions, _, _} = Request,
    From,
    #{doic_publication := {transition, _, _, _}} = S
) ->
    {noreply, S#{doic_waiters => [{From, Request} | maps:get(doic_waiters, S)]}};
handle_call({doic_candidate_conditions, Candidates, Context}, _, S) ->
    {reply, candidate_doic_conditions(Candidates, Context, S), S};
handle_call({doic_select, _, _, _, _}, _, #{stopping := true} = S) ->
    {reply, {error, not_ready}, S};
handle_call(
    {doic_select, _, _, _, _} = Request,
    From,
    #{doic_publication := {transition, _, _, _}} = S
) ->
    {noreply, S#{doic_waiters => [{From, Request} | maps:get(doic_waiters, S)]}};
handle_call({doic_select, Candidates, Pool, Context, Draws}, _, S) ->
    {reply, select_doic_candidate(Candidates, Pool, Context, Draws, S), S};
handle_call(stopping, _, S) ->
    {reply, ok, release_doic_waiters(S#{stopping => true})};
handle_call(quiescent, _, #{monitors := Monitors, stopping := false} = S) when
    map_size(Monitors) =:= 0
->
    {reply, ok, S};
handle_call(quiescent, _, S) ->
    {reply, {error, not_quiescent}, S};
handle_call(
    {service_configuration, Config}, {Owner, _}, #{monitors := Monitors, stopping := false} = S
) when map_size(Monitors) =:= 0 ->
    case Owner =:= whereis(opendsc_service) of
        true -> {reply, ok, S#{config => Config}};
        false -> {reply, {error, authorization_denied}, S}
    end;
handle_call({service_configuration, _}, _, S) ->
    {reply, {error, not_quiescent}, S};
handle_call({peer_snapshot, _, _, _}, _, #{stopping := true} = S) ->
    {reply, {error, not_ready}, S};
handle_call({peer_snapshot, Peers, Revisions, Live}, _, S) ->
    ByPeer = lists:foldl(
        fun
            ({{owner, Owner}, #{peer_id := Id, peer_revision := Revision} = Connection}, Acc) ->
                case
                    is_process_alive(Owner) andalso maps:find(Id, Revisions) =:= {ok, Revision} andalso
                        maps:get(lifecycle, Connection, undefined) =/= terminal andalso
                        (maps:get(type, Connection) =:= connect orelse
                            maps:is_key(socket, Connection))
                of
                    true ->
                        maps:update_with(
                            Id,
                            fun(Owners) -> [{Owner, Connection} | Owners] end,
                            [{Owner, Connection}],
                            Acc
                        );
                    false ->
                        Acc
                end;
            (_, Acc) ->
                Acc
        end,
        #{},
        ets:tab2list(maps:get(table, S))
    ),
    Fields = [
        id,
        origin_host,
        origin_realm,
        direction,
        enabled,
        transport,
        address,
        addresses,
        local_address,
        local_addresses,
        local_port,
        port,
        listener_id,
        bind_device,
        sctp_parameters,
        local_identity,
        s6a_node_type,
        cx_transit,
        transit_agent,
        advertised_applications
    ],
    Views = [
        peer_view(Peer, maps:with(Fields, Peer), maps:get(maps:get(id, Peer), ByPeer, []), Live, S)
     || Peer <- Peers
    ],
    {reply, {ok, Views}, S};
handle_call({routing_peer, _, _}, _, #{stopping := true} = S) ->
    {reply, false, S};
handle_call({routing_peer, _, _, _}, _, #{stopping := true} = S) ->
    {reply, false, S};
handle_call({routing_authorized, _, _, _}, _, #{stopping := true} = S) ->
    {reply, false, S};
handle_call({routing_peer, _, _} = Request, From, #{doic_publication := {transition, _, _, _}} = S) ->
    {noreply, S#{doic_waiters => [{From, Request} | maps:get(doic_waiters, S)]}};
handle_call(
    {routing_peer, _, _, _} = Request, From, #{doic_publication := {transition, _, _, _}} = S
) ->
    {noreply, S#{doic_waiters => [{From, Request} | maps:get(doic_waiters, S)]}};
handle_call(
    {routing_authorized, _, _, _} = Request, From, #{doic_publication := {transition, _, _, _}} = S
) ->
    {noreply, S#{doic_waiters => [{From, Request} | maps:get(doic_waiters, S)]}};
handle_call({routing_peer, _, _} = Request, _, S) ->
    {reply, routing_peer_eligible(Request, S), S};
handle_call({routing_peer, _, _, _} = Request, _, S) ->
    {reply, routing_peer_eligible(Request, S), S};
handle_call({routing_authorized, _, _, _} = Request, _, S) ->
    {reply, routing_authorization(Request, S), S};
handle_call({stage_peer, ChangeId, Peer, Revision}, _, S) ->
    case stage_generation(ChangeId, Peer, Revision, S) of
        {ok, Metadata, Next} -> {reply, {ok, Metadata}, Next};
        {error, Reason} -> {reply, {error, Reason}, S}
    end;
handle_call({abort_change, ChangeId}, _, S) when is_reference(ChangeId) ->
    case change_has_live_owners(ChangeId, S) of
        true -> {reply, {error, generation_in_use}, S};
        false -> {reply, ok, discard_change(ChangeId, S)}
    end;
handle_call({retire_transport, Ref}, _, S) ->
    {reply, ok, retire_ref(Ref, S)};
handle_call({retire_transport, Ref, Metadata}, _, S) ->
    case retire_generation_ref(Ref, Metadata, S) of
        {ok, Next} -> {reply, ok, Next};
        {error, Reason} -> {reply, {error, Reason}, S}
    end;
handle_call({await_transport, Ref, Deadline}, From, S) ->
    case transport_quiescent(Ref, S) of
        true ->
            {reply, ok, terminalize_ref(Ref, S)};
        false ->
            case Deadline > erlang:monotonic_time(millisecond) of
                true ->
                    TimerTag = make_ref(),
                    Timer = erlang:send_after(
                        max(0, Deadline - erlang:monotonic_time(millisecond)),
                        self(),
                        {transport_join_timeout, Ref, TimerTag}
                    ),
                    Waiters = maps:get(transport_waiters, S),
                    Existing = maps:get(Ref, Waiters, []),
                    {noreply, S#{
                        transport_waiters =>
                            Waiters#{Ref => [{From, Timer, TimerTag} | Existing]}
                    }};
                false ->
                    {reply, {error, terminal_join_timeout}, S}
            end
    end;
handle_call({routing_owners, Id}, _, S) ->
    Owners = [
        Owner
     || {{owner, Owner}, C} <- ets:tab2list(maps:get(table, S)),
        maps:get(peer_id, C, undefined) =:= Id,
        maps:get(admission_accepted, C, false)
    ],
    {reply, Owners, S};
handle_call({routing_event, Owner, Event, Fields, TraceContext}, _, S) ->
    C = lookup(maps:get(table, S), {owner, Owner}),
    necto_trace:with_context(TraceContext, fun() ->
        necto_core_log:emit(Event, maps:merge(C, Fields))
    end),
    {reply, ok, S};
handle_call(
    {doic_routing_event, Owner, Event, Fields, TraceContext, Deadline}, {Caller, _}, S
) ->
    case live_doic_caller(Caller, Deadline) of
        true ->
            C = lookup(maps:get(table, S), {owner, Owner}),
            necto_trace:with_context(TraceContext, fun() ->
                necto_core_log:emit(Event, maps:merge(C, Fields))
            end),
            {reply, ok, S};
        false ->
            {reply, {error, expired}, S}
    end;
handle_call({routing_context, Owner}, _, S) ->
    C = lookup(maps:get(table, S), {owner, Owner}),
    {reply, diagnostic_context(C), S};
handle_call({routing_transport, Owner}, _, S) ->
    C = lookup(maps:get(table, S), {owner, Owner}),
    {reply, maps:get(transport_protocol, C, undefined), S};
handle_call(peer_process_context, {Owner, _}, S) ->
    C = lookup(maps:get(table, S), {owner, Owner}),
    {reply, diagnostic_context(C), S};
handle_call({transport_context, Transport}, _, S) ->
    C = lookup(maps:get(table, S), {tcp, Transport}),
    {reply, diagnostic_context(C), S};
handle_call({path_context, Transport, Address}, _, S) ->
    T = maps:get(table, S),
    C =
        case lookup(T, {tcp, Transport}) of
            Empty when map_size(Empty) =:= 0 -> lookup(T, {owner, Transport});
            Registered -> Registered
        end,
    Context = diagnostic_context(unadmitted_log_context(C)),
    Reply =
        case path_status(C, maps:get(tcp, C, Transport), Address, S) of
            live -> {ok, Context};
            Reason -> {ignore, Reason, Context}
        end,
    {reply, Reply, S};
handle_call({await_terminal, _}, _, #{monitors := Ms, service_active := false} = S) when
    map_size(Ms) =:= 0
->
    {reply, ok, S};
handle_call({await_terminal, Deadline}, From, S) ->
    Timer = erlang:send_after(
        max(0, Deadline - erlang:monotonic_time(millisecond)),
        self(),
        terminal_join_timeout
    ),
    {noreply, S#{terminal_waiter => {From, Timer}}};
handle_call(prepare_listener, _, S) ->
    {reply, ok, S#{listener => pending, stopping => false}};
handle_call({listener_result, Result}, _, S) ->
    case maps:get(listener, S, pending) of
        {waiting, From, Timer} ->
            _ = erlang:cancel_timer(Timer),
            gen_server:reply(From, Result);
        _ ->
            ok
    end,
    {reply, ok, S#{listener => Result}};
handle_call(await_listener, From, #{listener := pending} = S) ->
    Timer = erlang:send_after(5000, self(), listener_timeout),
    {noreply, S#{listener => {waiting, From, Timer}}};
handle_call(await_listener, _, #{listener := Result} = S) ->
    {reply, Result, S};
handle_call(close_owned, _, S) ->
    lists:foreach(
        fun
            ({{tcp, _}, #{socket := Socket}}) -> gen_tcp:close(Socket);
            ({{owner, Owner}, _}) -> exit(Owner, {shutdown, forced_close});
            (_) -> ok
        end,
        ets:tab2list(maps:get(table, S))
    ),
    {reply, ok, S};
handle_call({begin_owner, _, _, _, _}, _, #{stopping := true} = S) ->
    {reply, {error, stopping}, S};
handle_call({begin_owner, Owner, Ref, Type, StartMetadata}, _, S) ->
    case maps:is_key(Ref, maps:get(retired_transports, S)) of
        true ->
            {reply, {error, retired}, S};
        false ->
            case generation_metadata(StartMetadata, S) of
                {error, Reason} ->
                    {reply, {error, Reason}, S};
                {ok, Peer, Generation} ->
                    case bind_transport_generation(Ref, Generation, S) of
                        {error, Reason} ->
                            {reply, {error, Reason}, S};
                        {ok, TransportGenerations} ->
                            T = maps:get(table, S),
                            Role =
                                case Type of
                                    accept -> responder;
                                    connect -> initiator
                                end,
                            Direction =
                                case Type of
                                    accept -> inbound;
                                    connect -> outbound
                                end,
                            C = maps:with([origin_host, origin_realm], maps:get(config, S)),
                            Attempts = maps:get(attempts, S),
                            Attempt = maps:get(Ref, Attempts, 0) + 1,
                            Base = maps:merge(
                                maps:merge(C, Generation),
                                #{
                                    record_version => 2,
                                    ref => Ref,
                                    type => Type,
                                    owner => Owner,
                                    peer => Peer,
                                    attempt => Attempt,
                                    role => Role,
                                    direction => Direction,
                                    recovery =>
                                        maps:get(Ref, maps:get(recovery_refs, S), false),
                                    started => erlang:monotonic_time(millisecond)
                                }
                            ),
                            %% An accepted connection is only a candidate for its
                            %% endpoint's peer until admission: it carries no peer
                            %% identity before the CER is matched.
                            Record =
                                case Type of
                                    connect -> peer_context(Base, Peer);
                                    accept -> Base
                                end,
                            true = ets:insert(T, {{owner, Owner}, Record}),
                            case Type of
                                connect ->
                                    necto_core_log:emit(
                                        <<"diameter.peer.connecting">>,
                                        peer_context(Record, Peer)
                                    );
                                accept ->
                                    ok
                            end,
                            Next = S#{
                                attempts => Attempts#{Ref => Attempt},
                                transport_generations => TransportGenerations
                            },
                            {reply, ok, monitor_pid(Owner, Next)}
                    end
            end
    end;
handle_call({attach, Owner, Tcp}, _, S) ->
    T = maps:get(table, S),
    O = lookup(T, {owner, Owner}),
    P = lookup(T, {tcp, Tcp}),
    C = maps:merge(
        maps:merge(P, O#{tcp => Tcp}),
        maps:with([socket, local_address, local_port, remote_address, remote_port], P)
    ),
    true = ets:insert(T, [{{owner, Owner}, C}, {{tcp, Tcp}, C}]),
    log_connect_failure(C),
    {reply, ok, monitor_pid(Tcp, S)};
handle_call({sctp_accepted, Transport}, _, S) ->
    T = maps:get(table, S),
    case lookup(T, {tcp, Transport}) of
        #{type := accept} = C ->
            case maps:get(sctp_accept_established, C, false) of
                true ->
                    {reply, ok, S};
                false ->
                    save(T, C#{
                        transport => sctp,
                        transport_protocol => sctp,
                        sctp_accept_established => true,
                        sctp_up_reported => maps:get(sctp_up_reported, C, false)
                    }),
                    {reply, ok, S}
            end;
        #{type := connect} ->
            {reply, ok, S};
        _ ->
            necto_core_log:emit(<<"diameter.integration.error">>, #{
                reason => missing_sctp_accept_owner
            }),
            {reply, {error, missing_sctp_accept_owner}, S}
    end;
handle_call({socket_failed, Tcp, R}, _, S) ->
    T = maps:get(table, S),
    C = (lookup(T, {tcp, Tcp}))#{record_version => 2, connect_error => R},
    true = ets:insert(T, {{tcp, Tcp}, C}),
    case C of
        #{owner := _} ->
            save(T, C),
            log_connect_failure(C);
        _ ->
            ok
    end,
    {reply, ok, monitor_pid(Tcp, S)};
handle_call({local_socket_started, Owner}, _, S) ->
    T = maps:get(table, S),
    case lookup(T, {owner, Owner}) of
        C when map_size(C) =:= 0 ->
            {reply, {error, missing_owner}, S};
        #{type := connect, tcp := Tcp} = C ->
            save(T, C#{local_socket_started => true}),
            {reply, ok, monitor_pid(Tcp, S)};
        _ ->
            {reply, {error, wrong_transport}, S}
    end;
handle_call({connect_start_result, Ref}, _, S) ->
    Owners = [
        C
     || {{owner, _}, C} <- ets:tab2list(maps:get(table, S)),
        maps:get(ref, C, undefined) =:= Ref,
        maps:get(type, C, undefined) =:= connect
    ],
    Result = connect_start_result_for(Owners),
    {reply, Result, S};
handle_call({connect_start_failed, Owner, Reason}, _, S) ->
    T = maps:get(table, S),
    case lookup(T, {owner, Owner}) of
        #{type := connect} = C ->
            Failed = C#{connect_error => Reason},
            true = ets:insert(T, {{owner, Owner}, Failed}),
            log_connect_failure(Failed),
            {reply, ok, S};
        _ ->
            {reply, {error, unknown_connect_owner}, S}
    end;
handle_call({metadata, Owner, Fields}, _, S) ->
    T = maps:get(table, S),
    C = lookup(T, {owner, Owner}),
    case C of
        #{tcp := _} -> save(T, maps:merge(C, Fields));
        _ -> necto_core_log:emit(<<"diameter.integration.error">>, #{reason => missing_metadata_owner})
    end,
    {reply, ok, S};
handle_call({endpoints, Tcp, Socket, Local, LPort, Remote, RPort}, _, S) ->
    T = maps:get(table, S),
    Base = lookup(T, {tcp, Tcp}),
    Endpoint =
        case maps:get(listener_endpoint, Base, undefined) of
            Value when is_map(Value) -> Value;
            _ -> #{}
        end,
    C = Base#{
        record_version => 2,
        tcp => Tcp,
        socket => Socket,
        transport_protocol => tcp,
        local_address => Local,
        local_port => LPort,
        remote_address => Remote,
        remote_port => RPort,
        bound_device => maps:get(bound_device, Base, maps:get(device, Endpoint, undefined))
    },
    true = ets:insert(T, {{tcp, Tcp}, C}),
    case maps:find(owner, C) of
        {ok, Owner} -> true = ets:insert(T, {{owner, Owner}, C});
        error -> ok
    end,
    {reply, ok, monitor_pid(Tcp, S)};
handle_call({sctp_endpoints, Pid, Socket, Locals, LPort, Remotes, RPort, Device}, _, S) ->
    Existing = lookup(maps:get(table, S), {tcp, Pid}),
    case Existing of
        #{owner := Owner} when is_pid(Owner) ->
            case is_process_alive(Owner) andalso is_process_alive(Pid) of
                true ->
                    record_sctp_endpoints(
                        Pid, Socket, Locals, LPort, Remotes, RPort, Device, Existing, S
                    );
                false ->
                    {reply, {error, closed_owner}, S}
            end;
        _ ->
            {reply, {error, closed_owner}, S}
    end;
handle_call({admit, _, _, _}, _, #{stopping := true} = S) ->
    {reply, discard, S};
handle_call({admit, Owner, Host, Realm}, _, S) ->
    C = (lookup(maps:get(table, S), {owner, Owner}))#{
        peer_origin_host => Host,
        peer_origin_realm => Realm
    },
    CandidatePeers = admission_peers(C, S),
    case C of
        #{type := accept, remote_address := _, tcp := Tcp} ->
            Matches = [
                P
             || P <- CandidatePeers,
                matches(P, Host, Realm, C)
            ],
            case [P || #{direction := inbound} = P <- Matches] of
                [P] ->
                    reserve(P, Owner, Tcp, C, S);
                [] ->
                    %% Current outbound identities enrich rejection diagnostics only;
                    %% the endpoint generation still controls admission.
                    RejectionMatches =
                        case {Matches, generation_retiring(C, S)} of
                            {[], false} ->
                                [
                                    P
                                 || #{direction := outbound} = P <- maps:get(peers, S),
                                    matches(P, Host, Realm, C)
                                ];
                            _ ->
                                Matches
                        end,
                    AddressPeers = sctp_address_peers(CandidatePeers, C),
                    IdentityAddressPeers = [
                        P
                     || P <- AddressPeers,
                        identity_matches(P, Host, Realm)
                    ],
                    DiagnosticAddressPeers =
                        case IdentityAddressPeers of
                            [] -> AddressPeers;
                            _ -> IdentityAddressPeers
                        end,
                    OffendingRemoteAddresses =
                        sctp_offending_remote_addresses(DiagnosticAddressPeers, C),
                    AddressSetMismatch =
                        OffendingRemoteAddresses =/= [] andalso
                            IdentityAddressPeers =/= [],
                    Reason =
                        case {AddressSetMismatch, RejectionMatches} of
                            {true, _} ->
                                sctp_remote_address_mismatch;
                            {false, [_ | _]} when is_map_key(change_id, C) ->
                                identity_mismatch;
                            {false, [_ | _]} ->
                                wrong_direction;
                            {false, []} ->
                                case lists:any(fun(P) -> known_address(P, C) end, CandidatePeers) of
                                    true -> identity_mismatch;
                                    false -> unknown_address
                                end
                        end,
                    Known =
                        case RejectionMatches of
                            [Matched] ->
                                peer_context(C, Matched);
                            [] ->
                                case [P || P <- CandidatePeers, known_address(P, C)] of
                                    [Matched] -> peer_context(C, Matched);
                                    _ -> C
                                end;
                            _ ->
                                C
                        end,
                    RejectionContext =
                        case OffendingRemoteAddresses of
                            [] -> Known;
                            _ -> Known#{offending_remote_addresses => OffendingRemoteAddresses}
                        end,
                    reject(3010, Reason, Host, Realm, RejectionContext, S)
            end;
        #{type := connect, peer := P, remote_address := _} when is_map(P) ->
            case {generation_retiring(C, S), matches(P, Host, Realm, C)} of
                {false, true} ->
                    save(maps:get(table, S), (peer_context(C, P))#{
                        identity_source => cea,
                        admission_accepted => true,
                        peer_origin_host => Host,
                        peer_origin_realm => Realm
                    }),
                    {reply, ok, S};
                {true, _} ->
                    reject(3010, retired_generation, Host, Realm, C, S);
                {false, false} ->
                    reject(3010, identity_mismatch, Host, Realm, C, S)
            end;
        _ ->
            necto_core_log:emit(
                <<"diameter.integration.error">>,
                #{reason => missing_association}
            ),
            {reply, 3010, S}
    end;
handle_call({disconnect, Tcp, Direction, Request, Hop, End, Cause}, _, S) ->
    T = maps:get(table, S),
    C = lookup(T, {tcp, Tcp}),
    Updated =
        case {Direction, Request} of
            {ack, true} ->
                case maps:get(outgoing_dpr, C, undefined) of
                    {Hop, End, _} ->
                        C;
                    _ ->
                        necto_core_log:emit(
                            <<"diameter.peer.dpr_sent">>,
                            C#{disconnect_cause => Cause}
                        ),
                        case {Cause, necto_lifecycle:drain_status()} of
                            {2, #{phase := disconnecting}} ->
                                necto_core_log:emit(<<"node.peer_disconnect_sent">>, #{
                                    phase => disconnecting,
                                    outcome => sent,
                                    disconnect_cause => 2
                                });
                            _ ->
                                ok
                        end,
                        C#{
                            outgoing_dpr => {Hop, End, erlang:monotonic_time(millisecond)},
                            outgoing_disconnect_cause => Cause
                        }
                end;
            {recv, true} ->
                necto_core_log:emit(<<"diameter.peer.dpr_received">>, C#{disconnect_cause => Cause}),
                C#{incoming_dpr => true};
            {recv, false} ->
                case maps:get(outgoing_dpr, C, undefined) of
                    {Hop, End, _} -> C#{dpa_received => true};
                    _ -> C
                end;
            _ ->
                C
        end,
    Versioned = Updated#{record_version => 2},
    true = ets:insert(T, {{tcp, Tcp}, Versioned}),
    case maps:find(owner, Versioned) of
        {ok, Owner} -> true = ets:insert(T, {{owner, Owner}, Versioned});
        error -> ok
    end,
    {reply, ok, S};
handle_call({peer_up, Owner}, _, S) ->
    T = maps:get(table, S),
    C = lookup(T, {owner, Owner}),
    case generation_retiring(C, S) orelse map_size(C) =:= 0 of
        true ->
            {reply, ok, S};
        false ->
            UpAt = maps:get(up_at, C, erlang:monotonic_time(millisecond)),
            case maps:get(up_reported, C, false) of
                true ->
                    ok;
                false ->
                    necto_core_log:emit(
                        <<"diameter.peer.up">>,
                        C#{
                            previous_state => maps:get(watchdog_state, C, initial),
                            new_state => okay,
                            uptime_ms => max(0, UpAt - maps:get(started, C, UpAt))
                        }
                    )
            end,
            set_route_usability(T, maps:get(peer_id, C, undefined), true),
            Updated = C#{
                admitted => true,
                up_reported => true,
                condition_up => true,
                up_at => UpAt,
                lifecycle => eligible
            },
            save(T, complete_terminal(Updated, S)),
            Recovery = maps:get(recovery_refs, S),
            Next = condition_observe(
                C,
                capabilities_ok,
                condition_observe(
                    C,
                    up,
                    update_generation_lifecycle(
                        S#{recovery_refs => Recovery#{maps:get(ref, C) => true}},
                        maps:get(peer_id, C, undefined),
                        maps:get(peer_revision, C, undefined),
                        maps:get(change_id, C, undefined),
                        eligible
                    )
                )
            ),
            {reply, ok, Next}
    end;
handle_call({request_rejected, Owner, Command, App, Result}, _, S) ->
    C = lookup(maps:get(table, S), {owner, Owner}),
    {Event, Reason} =
        case Result of
            3002 -> {<<"diameter.request.rejected">>, forwarding_disabled};
            _ -> {<<"diameter.request.invalid">>, protocol_validation_failed}
        end,
    necto_core_log:emit(
        Event,
        C#{
            command_code => Command,
            application_id => App,
            result_code => Result,
            reason => Reason
        }
    ),
    {reply, ok, S};
handle_call({service_event, {watchdog, Ref, Owner, {From, To}, _}}, _, S) ->
    T = maps:get(table, S),
    C = lookup(T, {owner, Owner}),
    case generation_event_current(C, Ref, S) of
        false ->
            {reply, ok, S};
        true ->
            case C of
                #{tcp := _} ->
                    case To of
                        down -> ok = forget_doic_owner(Owner, S);
                        _ -> ok
                    end,
                    case maps:get(watchdog_state, C, undefined) of
                        To ->
                            ok;
                        _ ->
                            necto_core_log:emit(
                                <<"diameter.peer.watchdog">>,
                                C#{previous_state => From, new_state => To}
                            )
                    end,
                    Updated = C#{watchdog_state => To},
                    case To of
                        down ->
                            emit_unreachable_routes(
                                Updated,
                                S,
                                erlang:monotonic_time(millisecond)
                            );
                        _ ->
                            ok
                    end,
                    save(
                        T,
                        complete_terminal(
                            case To of
                                down ->
                                    terminal_observed(Updated#{
                                        terminal_previous_state => From,
                                        up_reported => false,
                                        condition_up => false
                                    });
                                suspect ->
                                    Updated#{up_reported => false};
                                _ ->
                                    Updated
                            end,
                            S
                        )
                    );
                _ ->
                    necto_core_log:emit(
                        <<"diameter.integration.error">>,
                        #{reason => missing_watchdog_owner}
                    )
            end,
            Next =
                case {C, To} of
                    {#{peer_id := _}, down} ->
                        condition_observe(C, down, S);
                    _ ->
                        S
                end,
            {reply, ok, Next}
    end;
handle_call({service_event, {closed, Ref, Reason, _}}, _, S) ->
    T = maps:get(table, S),
    Owners = [
        C
     || {{owner, _}, #{ref := R, tcp := _} = C} <- ets:tab2list(T),
        R =:= Ref,
        generation_event_current(C, Ref, S)
    ],
    lists:foreach(
        fun(C) ->
            case maps:get(admitted, C, false) of
                false ->
                    case is_process_alive(maps:get(owner, C)) of
                        false -> save(T, complete_terminal(terminal_observed(C), S));
                        true -> ok
                    end;
                true ->
                    ok
            end
        end,
        Owners
    ),
    %% A listen Ref can cover several owners, so closure alone cannot demote a live peer.
    Next = lists:foldl(
        fun(C, Acc) ->
            case capability_failure_kind(Reason) of
                rejected -> capability_failure(Reason, C, Acc);
                _ -> Acc
            end
        end,
        S,
        Owners
    ),
    {reply, ok, Next};
handle_call({service_event, start}, _, S) ->
    {reply, ok, S#{service_active => true}};
handle_call({service_event, stop}, _, S) ->
    T = maps:get(table, S),
    case validate_doic_records(T) of
        ok ->
            lists:foreach(
                fun({{doic, Key}, Record}) ->
                    maybe_end_doic_record(Key, Record, peer_removed, T)
                end,
                ets:match_object(T, {{doic, '_'}, '_'})
            ),
            true = ets:match_delete(T, {{doic, '_'}, '_'}),
            true = ets:match_delete(T, {{doic_recovery, '_'}, '_'});
        {error, _} ->
            doic_invalid_record_event()
    end,
    self() ! doic_conditions_changed,
    lists:foreach(
        fun
            ({{owner, _}, #{tcp := _} = C}) ->
                save(T, complete_terminal(terminal_observed(C#{condition_up => false}), S));
            (_) ->
                ok
        end,
        ets:tab2list(T)
    ),
    Down = lists:foldl(
        fun
            ({{owner, _}, #{tcp := _, admitted := true, peer_id := _} = C}, Acc) ->
                condition_observe(C, down, Acc);
            (_, Acc) ->
                Acc
        end,
        S,
        ets:tab2list(T)
    ),
    %% The service stops Diameter and removes every transport before this
    %% event, so no generation of that service lifetime can serve again. Ending
    %% them releases their endpoints for a restarted service while late events
    %% from old owners stay fenced.
    Ended = maps:map(
        fun(_, Generation) -> Generation#{lifecycle => terminal} end,
        maps:get(generations, Down)
    ),
    {reply, ok, finish_join(Down#{service_active => false, generations => Ended})};
handle_call({service_event, {peer_down, Owner}}, _, S) ->
    ok = forget_doic_owner(Owner, S),
    case lookup(maps:get(table, S), {owner, Owner}) of
        #{admitted := true, peer_id := _} = C ->
            case generation_retiring(C, S) of
                true ->
                    {reply, ok, S};
                false ->
                    save(maps:get(table, S), C#{up_reported => false, condition_up => false}),
                    {reply, ok, condition_observe(C, down, S)}
            end;
        _ ->
            {reply, ok, S}
    end;
handle_call({service_event, _}, _, S) ->
    {reply, ok, S};
handle_call(Request, _, S) ->
    necto_core_log:emit(<<"diameter.integration.error">>, #{reason => invalid_registry_call}),
    {reply, {error, {invalid_registry_call, Request}}, S}.

-doc "Handle local pressure observations and ignore unsupported casts. This is the gen_server callback. Introduced in 0.1.0.".
handle_cast({local_pressure_changed, Pid, Sequence, Active}, S) when
    is_pid(Pid), is_integer(Sequence), is_boolean(Active)
->
    {noreply, local_alarm_observe(Pid, Sequence, Active, S)};
handle_cast(_, S) ->
    {noreply, S}.
-doc "Handle process monitors, bounded listener/terminal timeouts, and deferred ETS eviction; return updated registry state. This is the gen_server callback. Introduced in 0.1.0.".
handle_info(configuration_published, S) ->
    {noreply, condition_schedule_if_enabled(condition_sync(S))};
handle_info(sync_local_pressure, S) ->
    {noreply, local_alarm_sync(S)};
handle_info(doic_conditions_changed, S) ->
    {noreply, doic_alarm_refresh(S)};
handle_info({timeout, Ref, doic_alarm_tick}, #{doic_alarm_timer := Ref} = S) ->
    {noreply, doic_alarm_refresh(S#{doic_alarm_timer => undefined})};
handle_info(
    {'DOWN', Monitor, process, _Pid, _Reason},
    #{condition_store_monitor := Monitor, conditions := Conditions} = S
) when is_reference(Monitor), is_map(Conditions) ->
    Synced = condition_sync(S#{condition_store_monitor => undefined}),
    Actions =
        necto_alarm_conditions:raised(maps:get(conditions, Synced)) ++
            doic_alarm_raised(Synced) ++ local_alarm_raised(Synced),
    {noreply, condition_schedule(condition_actions(Synced, Actions))};
handle_info({'DOWN', M, process, Pid, Reason}, S) ->
    case maps:find(Pid, maps:get(monitors, S)) of
        {ok, M} ->
            T = maps:get(table, S),
            C =
                case lookup(T, {owner, Pid}) of
                    #{} = O when map_size(O) > 0 -> O;
                    _ -> lookup(T, {tcp, Pid})
                end,
            ok = forget_doic_owner(maps:get(owner, C, Pid), S),
            ok = sctp_down(Pid, Reason, C),
            S1 =
                case {maps:get(owner, C, undefined), generation_retiring(C, S)} of
                    {Pid, true} ->
                        S;
                    {Pid, false} ->
                        Terminal = C#{
                            terminal_reason => Reason,
                            terminal_at => erlang:monotonic_time(millisecond)
                        },
                        TerminalRecord =
                            case Reason of
                                {shutdown, watchdog_timeout} ->
                                    Terminal#{
                                        subscription_terminal =>
                                            maps:get(watchdog_state, C, undefined) =:= down
                                    };
                                _ ->
                                    Terminal
                            end,
                        case C of
                            #{tcp := _} ->
                                save(
                                    T, complete_disconnect(complete_terminal(TerminalRecord, S), S)
                                );
                            _ ->
                                _ = complete_terminal(TerminalRecord, S),
                                ok
                        end,
                        capability_failure(Reason, C, S);
                    _ ->
                        S
                end,
            S2 =
                case C of
                    #{admitted := true, peer_id := _} ->
                        case generation_retiring(C, S) of
                            true -> S1;
                            false -> condition_observe(C, down, S1)
                        end;
                    _ ->
                        S1
                end,
            case C of
                #{tcp := Pid, owner := Owner} ->
                    Current = lookup(T, {owner, Owner}),
                    Updated =
                        case generation_retiring(Current, S) of
                            true -> Current#{tcp_terminated => true};
                            false -> complete_disconnect(Current#{tcp_terminated => true}, S)
                        end,
                    save(T, Updated);
                _ ->
                    ok
            end,
            _ =
                case C of
                    #{owner := _Owner, tcp := _Tcp} ->
                        _ = erlang:send_after(1000, self(), {evict, C});
                    #{connect_error := _} ->
                        _ = erlang:send_after(1000, self(), {evict_tcp, Pid});
                    _ ->
                        ets:delete(T, {owner, Pid}),
                        ets:delete(T, {tcp, Pid})
                end,
            Rs = maps:filter(
                fun(_, #{tcp := TcpPid}) ->
                    TcpPid =/= Pid andalso is_process_alive(TcpPid)
                end,
                maps:get(reservations, S2)
            ),
            Recovery =
                case maps:get(incoming_dpr, C, false) orelse maps:is_key(outgoing_dpr, C) of
                    true -> maps:remove(maps:get(ref, C), maps:get(recovery_refs, S2));
                    false -> maps:get(recovery_refs, S2)
                end,
            Joined = finish_join(S2#{
                reservations => Rs,
                recovery_refs => Recovery,
                monitors => maps:remove(Pid, maps:get(monitors, S2))
            }),
            {noreply, finish_transport_waiters(Joined)};
        _ ->
            {noreply, S}
    end;
handle_info(listener_timeout, #{listener := {waiting, From, _}} = S) ->
    gen_server:reply(From, {error, listener_timeout}),
    {noreply, S#{listener => {error, listener_timeout}}};
handle_info({transport_join_timeout, Ref, TimerTag}, S) ->
    Waiters = maps:get(transport_waiters, S),
    {TimedOut, Remaining} = lists:partition(
        fun({_, _, Tag}) -> Tag =:= TimerTag end,
        maps:get(Ref, Waiters, [])
    ),
    lists:foreach(
        fun({From, _, _}) ->
            gen_server:reply(From, {error, terminal_join_timeout})
        end,
        TimedOut
    ),
    NextWaiters =
        case Remaining of
            [] -> maps:remove(Ref, Waiters);
            _ -> Waiters#{Ref => Remaining}
        end,
    {noreply, S#{transport_waiters => NextWaiters}};
handle_info(terminal_join_timeout, #{terminal_waiter := {From, _}} = S) ->
    necto_core_log:emit(<<"diameter.integration.error">>, #{reason => terminal_join_timeout}),
    gen_server:reply(From, {error, terminal_join_timeout}),
    {noreply, maps:remove(terminal_waiter, S)};
handle_info({evict, C}, S) ->
    T = maps:get(table, S),
    Owner = maps:get(owner, C),
    Tcp = maps:get(tcp, C),
    Current = lookup(T, {owner, Owner}),
    NeedsJoin =
        maps:get(admission_accepted, Current, false) orelse
            maps:get(recovery, Current, false) orelse
            maps:get(admitted, Current, false),
    case
        not is_process_alive(Owner) andalso not is_process_alive(Tcp) andalso
            (not NeedsJoin orelse maps:get(subscription_terminal, Current, false))
    of
        false ->
            ok;
        true ->
            ets:delete(T, {owner, Owner}),
            ets:delete(T, {tcp, Tcp})
    end,
    {noreply, S};
handle_info({evict_tcp, Tcp}, S) ->
    T = maps:get(table, S),
    case lookup(T, {tcp, Tcp}) of
        #{owner := _} -> ok;
        _ -> ets:delete(T, {tcp, Tcp})
    end,
    {noreply, S};
handle_info(
    {timeout, Ref, alarm_condition_tick},
    #{conditions := Conditions, condition_timer := Ref} = S
) when is_map(Conditions) ->
    Synced = condition_sync(S),
    {NextConditions, Actions} = necto_alarm_conditions:advance(
        erlang:monotonic_time(millisecond), maps:get(conditions, Synced)
    ),
    {noreply,
        condition_schedule(condition_actions(Synced#{conditions => NextConditions}, Actions))};
handle_info(_, S) ->
    {noreply, S}.
-doc "Terminate without introducing a second cleanup path; the service coordinates socket teardown. Returns ok. This is the gen_server callback. Introduced in 0.1.0.".
terminate(_, _) -> ok.
-doc "Preserve registry state across a code change. This is the gen_server callback. Introduced in 0.1.0.".
code_change(_, #{state_version := 6, table := T} = S, _) ->
    case validate_doic_records(T) of
        ok -> {ok, S};
        {error, _} = Error -> Error
    end;
code_change(_, #{state_version := 5, table := T} = S, _) ->
    case validate_doic_records(T) of
        ok ->
            self() ! sync_local_pressure,
            {ok, S#{state_version => 6, local_alarm_observation => undefined}};
        {error, _} = Error ->
            Error
    end;
code_change(_, #{state_version := 4, table := T} = S, _) ->
    case validate_doic_records(T) of
        ok ->
            self() ! doic_conditions_changed,
            self() ! sync_local_pressure,
            {ok, S#{
                state_version => 6,
                doic_alarm_peers => #{},
                doic_alarm_timer => undefined,
                local_alarm_observation => undefined
            }};
        {error, _} = Error ->
            Error
    end;
code_change(_, #{state_version := 3, table := T} = S, _) ->
    case validate_doic_records(T) of
        ok ->
            self() ! doic_conditions_changed,
            self() ! sync_local_pressure,
            {ok, S#{
                state_version => 6,
                doic_publication => not_ready,
                doic_waiters => [],
                doic_alarm_peers => #{},
                doic_alarm_timer => undefined,
                local_alarm_observation => undefined
            }};
        {error, _} = Error ->
            Error
    end;
code_change(_, #{state_version := 2, table := T} = S, _) ->
    upgrade_registry_records(T, S);
code_change(_, #{state_version := Version}, _) ->
    {error, {unsupported_state_version, Version}};
code_change(_, #{table := T} = S, _) ->
    upgrade_registry_records(T, S).

upgrade_registry_records(T, S) ->
    case validate_doic_records(T) of
        ok -> upgrade_valid_registry_records(T, S);
        {error, _} = Error -> Error
    end.

upgrade_valid_registry_records(T, S) ->
    case upgrade_registry_entries(ets:tab2list(T), []) of
        {ok, Records} ->
            true = ets:insert(T, Records),
            self() ! doic_conditions_changed,
            self() ! sync_local_pressure,
            {ok, S#{
                state_version => 6,
                doic_publication => not_ready,
                doic_waiters => [],
                doic_alarm_peers => #{},
                doic_alarm_timer => undefined,
                local_alarm_observation => undefined
            }};
        Error ->
            Error
    end.

upgrade_registry_entries([], Acc) ->
    {ok, lists:reverse(Acc)};
upgrade_registry_entries([Record | Rest], Acc) ->
    case upgrade_registry_record(Record) of
        {ok, Upgraded} ->
            upgrade_registry_entries(Rest, [Upgraded | Acc]);
        Error ->
            Error
    end.

upgrade_registry_record({{Kind, _} = Key, Record}) when Kind =:= owner; Kind =:= tcp ->
    case is_map(Record) andalso maps:get(record_version, Record, 2) =:= 2 of
        true -> {ok, {Key, Record#{record_version => 2}}};
        false -> {error, unsupported_connection_record_version}
    end;
upgrade_registry_record({{route, _} = Key, Route}) when is_map(Route) ->
    case maps:get(record_version, Route, undefined) of
        undefined -> {ok, {Key, Route#{record_version => 1}}};
        1 -> {ok, {Key, Route}};
        _ -> {error, unsupported_route_record_version}
    end;
upgrade_registry_record({{Kind, _} = Key, #{record_version := 1} = Record}) when
    Kind =:= doic; Kind =:= doic_recovery
->
    {ok, {Key, Record}};
upgrade_registry_record({{Kind, _}, _}) when Kind =:= doic; Kind =:= doic_recovery ->
    {error, unsupported_doic_record_version};
upgrade_registry_record(_) ->
    {error, unsupported_registry_record}.

adopt_doic_publication_state(Version, Owner, S) when is_integer(Version), Version > 0 ->
    case {maps:get(doic_publication, S), opendsc_config:published_snapshot()} of
        {not_ready, {ok, #{version := Version}}} ->
            case doic_records_empty(S) of
                true -> {ok, S#{doic_publication => {ready, Owner, Version}}};
                false -> {error, doic_invalidation_unavailable}
            end;
        {{ready, Owner, Version}, {ok, #{version := Version}}} ->
            {ok, S};
        {{transition, _, _, _}, _} ->
            {error, transitioning};
        _ ->
            {error, invalid_publication}
    end;
adopt_doic_publication_state(_, _, _) ->
    {error, invalid_publication}.

begin_doic_publication_state(Token, Version, Owner, S) when
    is_reference(Token), is_integer(Version), Version > 0
->
    case maps:get(doic_publication, S) of
        {transition, _, _, _} ->
            {error, transitioning};
        {ready, PreviousOwner, _} when PreviousOwner =/= Owner ->
            {error, authority_changed};
        {ready, _, Current} when Version =< Current ->
            {error, stale_generation};
        not_ready ->
            begin_doic_new_transition(Token, Version, Owner, S);
        {ready, _, _} ->
            begin_doic_new_transition(Token, Version, Owner, S);
        _ ->
            {error, invalid_publication_state}
    end;
begin_doic_publication_state(_, _, _, _) ->
    {error, invalid_publication}.

begin_doic_new_transition(Token, Version, Owner, S) ->
    case opendsc_config:published_snapshot() of
        {error, not_ready} ->
            {ok, S#{doic_publication => {transition, Owner, Token, Version}}};
        {ok, #{version := Current}} when is_integer(Current), Current < Version ->
            {ok, S#{doic_publication => {transition, Owner, Token, Version}}};
        {ok, #{version := Current}} when is_integer(Current) ->
            {error, snapshot_already_published};
        _ ->
            {error, invalid_snapshot}
    end.

doic_records_empty(S) ->
    T = maps:get(table, S),
    ets:match_object(T, {{doic, '_'}, '_'}) =:= [] andalso
        ets:match_object(T, {{doic_recovery, '_'}, '_'}) =:= [].

validate_doic_records(T) ->
    Records =
        ets:match_object(T, {{doic, '_'}, '_'}) ++
            ets:match_object(T, {{doic_recovery, '_'}, '_'}),
    validate_doic_entries(Records).

validate_doic_key_records(Key, T) ->
    validate_doic_entries(
        ets:lookup(T, {doic, Key}) ++ ets:lookup(T, {doic_recovery, Key})
    ).

validate_doic_entries(Records) ->
    case
        lists:all(
            fun({_, Record}) ->
                is_map(Record) andalso maps:get(record_version, Record, undefined) =:= 1
            end,
            Records
        )
    of
        true ->
            case lists:all(fun valid_doic_record/1, Records) of
                true -> ok;
                false -> {error, invalid_doic_record}
            end;
        false ->
            {error, unsupported_doic_record_version}
    end.

valid_doic_record({{doic, _}, _} = Record) ->
    valid_doic_alarm_record(Record);
valid_doic_record(
    {{doic_recovery, Key}, #{
        record_version := 1,
        source_owner := Owner,
        expiry := Expiry,
        deadline := Deadline
    }}
) ->
    valid_doic_key(Key) andalso local_owner(Owner) andalso is_integer(Expiry) andalso
        is_integer(Deadline) andalso Deadline =:= Expiry + 30000;
valid_doic_record(_) ->
    false.

apply_doic_report(Owner, PeerId, Context, Report, Caller, Deadline, S) ->
    case doic_ready(S) of
        false ->
            {error, not_ready};
        true ->
            case doic_source_authorized(Owner, PeerId, Context, S) of
                false ->
                    {error, unauthorized};
                true ->
                    case doic_report_key(Owner, Context, Report, S) of
                        {ok, Key, Sequence, Reduction, Validity} ->
                            store_doic_report(
                                Key,
                                Sequence,
                                Reduction,
                                Validity,
                                Owner,
                                PeerId,
                                Context,
                                Caller,
                                Deadline,
                                S
                            );
                        error ->
                            {error, invalid_report}
                    end
            end
    end.

doic_ready(#{stopping := false, doic_publication := {ready, Authority, Version}}) ->
    case {whereis(opendsc_config), opendsc_config:published_snapshot()} of
        {Authority, {ok, #{version := Version}}} -> true;
        _ -> false
    end;
doic_ready(_) ->
    false.

doic_source_authorized(Owner, PeerId, Context, S) ->
    Connection = lookup(maps:get(table, S), {owner, Owner}),
    maps:get(up_reported, Connection, false) andalso
        doic_record_authorized(Owner, PeerId, Context, S) andalso
        routing_authorization({routing_authorized, Owner, PeerId, Context}, S) andalso
        doic_revisions_safe(PeerId, Context).

doic_revisions_safe(PeerId, #{ingress := Ingress, revisions := Revisions, fields := Fields}) ->
    IngressIds =
        case Ingress of
            undefined -> [];
            _ -> [maps:get(peer_id, Fields)]
        end,
    lists:all(
        fun(Id) ->
            is_binary(Id) andalso
                case maps:find(Id, Revisions) of
                    {ok, Revision} -> is_reference(Revision) orelse is_integer(Revision);
                    error -> false
                end
        end,
        [PeerId | IngressIds]
    ).

doic_record_authorized(Owner, PeerId, #{selected := {Owner, PeerId}} = Context, S) when
    is_binary(PeerId)
->
    Connection = lookup(maps:get(table, S), {owner, Owner}),
    maps:get(admitted, Connection, false) andalso
        routing_authorization(
            {routing_authorized, Owner, PeerId, Context#{ingress => undefined}}, S
        ) andalso retained_ingress_authorized(Context);
doic_record_authorized(_, _, _, _) ->
    false.

retained_ingress_authorized(#{ingress := undefined}) ->
    true;
retained_ingress_authorized(#{
    ingress := Ingress,
    ingress_origin_realm := Realm,
    revisions := Captured,
    fields := #{peer_id := PeerId, application_id := Application, command_code := Command}
}) when is_pid(Ingress), is_binary(Realm), byte_size(Realm) > 0, is_map(Captured) ->
    case opendsc_config:published_snapshot() of
        {ok, #{peer_revisions := Current, partner_policies := Policies}} when
            is_map(Current), is_map(Policies)
        ->
            case {maps:find(PeerId, Captured), maps:find(PeerId, Current)} of
                {{ok, Revision}, {ok, Revision}} ->
                    opendsc_screening:check(
                        inbound, Realm, Application, Command, maps:get(PeerId, Policies, undefined)
                    ) =:= allow;
                _ ->
                    false
            end;
        _ ->
            false
    end;
retained_ingress_authorized(_) ->
    false.

doic_report_key(
    Owner,
    #{
        fields := #{application_id := Application} = Fields,
        doic_capabilities := Capabilities
    } = Context,
    #{
        application_id := Application,
        scope := Scope,
        target := Target,
        sequence := Sequence,
        reduction := Reduction,
        algorithm := loss
    } = Report,
    S
) when
    is_integer(Application, 0, 16#FFFFFFFF),
    is_map(Capabilities),
    (Scope =:= host orelse Scope =:= realm orelse Scope =:= peer),
    is_binary(Target),
    is_integer(Sequence, 0, 16#FFFFFFFFFFFFFFFF),
    is_integer(Reduction, 0, 100)
->
    Validity = maps:get(validity, Report, undefined),
    Expected =
        case Scope of
            host ->
                route_target_host(Owner, Context, S);
            realm ->
                maps:get(destination_realm, Fields, undefined);
            peer ->
                maps:get(peer_origin_host, lookup(maps:get(table, S), {owner, Owner}), undefined)
        end,
    case
        doic_supported_scope(Scope, Capabilities) andalso
            valid_doic_validity(Validity) andalso opendsc_config_schema:valid_identity(Target) andalso
            is_binary(Expected) andalso
            opendsc_routing:identity_key(Target) =:= opendsc_routing:identity_key(Expected)
    of
        true ->
            {ok, {Application, Scope, opendsc_routing:identity_key(Target)}, Sequence, Reduction,
                necto_diameter_doic:received_validity(Validity)};
        false ->
            error
    end;
doic_report_key(_, _, _, _) ->
    error.

doic_supported_scope(peer, Capabilities) ->
    maps:get(peer_report, Capabilities, false) =:= true;
doic_supported_scope(_, Capabilities) ->
    maps:get(loss, Capabilities, false) =:= true.

valid_doic_validity(undefined) -> true;
valid_doic_validity(Value) -> is_integer(Value, 0, 16#FFFFFFFF).

store_doic_report(Key, Sequence, Reduction, Validity, Owner, PeerId, Context, Caller, Deadline, S) ->
    T = maps:get(table, S),
    case validate_doic_key_records(Key, T) of
        ok ->
            store_valid_doic_report(
                Key, Sequence, Reduction, Validity, Owner, PeerId, Context, Caller, Deadline, T
            );
        {error, _} = Error ->
            Error
    end.

store_valid_doic_report(
    Key, Sequence, Reduction, Validity, Owner, PeerId, Context, Caller, Deadline, T
) ->
    Existing = ets:lookup(T, {doic, Key}),
    case Existing of
        [{{doic, Key}, #{record_version := 1, sequence := Previous}} = Entry] ->
            case valid_doic_record(Entry) of
                false ->
                    {error, invalid_doic_record};
                true ->
                    case necto_diameter_doic:sequence_newer(Sequence, Previous) of
                        true ->
                            put_doic_report(
                                Key,
                                Sequence,
                                Reduction,
                                Validity,
                                Owner,
                                PeerId,
                                Context,
                                Caller,
                                Deadline,
                                T
                            );
                        false ->
                            {ok, ignored}
                    end
            end;
        [{{doic, Key}, #{record_version := 1}}] ->
            {error, invalid_doic_record};
        [] ->
            put_doic_report(
                Key, Sequence, Reduction, Validity, Owner, PeerId, Context, Caller, Deadline, T
            );
        _ ->
            {error, unsupported_doic_record_version}
    end.

put_doic_report(Key, Sequence, Reduction, Validity, Owner, PeerId, Context, Caller, Deadline, T) ->
    Now = doic_now(),
    Expiry = Now + Validity * 1000,
    Record = #{
        record_version => 1,
        source_owner => Owner,
        source_peer => PeerId,
        authorization => doic_authorization_context(PeerId, Context),
        sequence => Sequence,
        reduction => Reduction,
        algorithm => loss,
        expiry => Expiry,
        active => Validity > 0
    },
    case live_doic_caller(Caller, Deadline) of
        true ->
            case ets:lookup(T, {doic, Key}) of
                [{{doic, Key}, Previous}] ->
                    case
                        {maps:get(active, Previous, false), maps:get(expiry, Previous, 0), Validity}
                    of
                        {true, PreviousExpiry, _} when PreviousExpiry =< Now ->
                            emit_doic_ended(Key, Previous, expired, T);
                        {true, _, 0} ->
                            emit_doic_ended(Key, Previous, withdrawn, T);
                        _ ->
                            ok
                    end;
                [] ->
                    ok
            end,
            true = ets:insert(T, {{doic, Key}, Record}),
            ets:delete(T, {doic_recovery, Key}),
            self() ! doic_conditions_changed,
            {ok, applied};
        false ->
            {error, expired}
    end.

live_doic_caller(Caller, Deadline) ->
    is_pid(Caller) andalso node(Caller) =:= node() andalso
        is_process_alive(Caller) andalso erlang:monotonic_time(millisecond) < Deadline.

doic_authorization_context(
    PeerId, #{ingress := Ingress, revisions := Revisions, fields := Fields} = Context
) ->
    IngressIds =
        case Ingress of
            undefined -> [];
            _ -> [maps:get(peer_id, Fields)]
        end,
    MinimalFields = maps:with(
        [destination_realm, application_id, command_code] ++
            case Ingress of
                undefined -> [];
                _ -> [peer_id]
            end,
        Fields
    ),
    Keys =
        case Ingress of
            undefined -> [selected, ingress];
            _ -> [selected, ingress, ingress_origin_realm]
        end,
    (maps:with(Keys, Context))#{
        revisions => maps:with([PeerId | IngressIds], Revisions),
        fields => MinimalFields
    }.

lookup_doic(Application, Scope, Target, S) ->
    lookup_doic(Application, Scope, Target, doic_now(), S).

lookup_doic(Application, Scope, Target, Now, S) when
    is_integer(Application, 0, 16#FFFFFFFF),
    (Scope =:= host orelse Scope =:= realm orelse Scope =:= peer),
    is_binary(Target)
->
    case {doic_ready(S), opendsc_config_schema:valid_identity(Target)} of
        {false, _} ->
            {error, not_ready};
        {true, false} ->
            {error, invalid_target};
        {true, true} ->
            Key = {Application, Scope, opendsc_routing:identity_key(Target)},
            lookup_doic_record(Key, Now, S)
    end;
lookup_doic(_, _, _, _, _) ->
    {error, invalid_target}.

route_doic_conditions(Owner, PeerId, Context, S) ->
    route_doic_conditions(Owner, PeerId, Context, doic_now(), S).

route_doic_conditions(
    Owner,
    PeerId,
    #{fields := #{application_id := Application, destination_realm := Realm}} = Context,
    Now,
    S
) ->
    case {doic_ready(S), routing_authorization({routing_authorized, Owner, PeerId, Context}, S)} of
        {false, _} ->
            {error, not_ready};
        {true, false} ->
            {error, unauthorized};
        {true, true} ->
            Connection = lookup(maps:get(table, S), {owner, Owner}),
            Host = route_target_host(Owner, Context, S),
            Peer = maps:get(peer_origin_host, Connection, undefined),
            route_condition_results(
                [
                    {host, lookup_doic(Application, host, Host, Now, S)},
                    {realm, lookup_doic(Application, realm, Realm, Now, S)},
                    {peer, lookup_doic(Application, peer, Peer, Now, S)}
                ],
                #{}
            )
    end;
route_doic_conditions(_, _, _, _, S) ->
    case doic_ready(S) of
        true -> {error, unauthorized};
        false -> {error, not_ready}
    end.

candidate_doic_conditions(Candidates, Context, S) when is_list(Candidates), is_map(Context) ->
    case doic_ready(S) of
        true ->
            Now = doic_now(),
            case candidate_doic_conditions(Candidates, Context, Now, S, []) of
                {ok, Result} -> {ok, #{sampled_at => Now, candidates => Result}};
                {error, _} = Error -> Error
            end;
        false ->
            {error, not_ready}
    end;
candidate_doic_conditions(_, _, _) ->
    {error, invalid_target}.

candidate_doic_conditions([], _, _, _, Acc) ->
    {ok, lists:reverse(Acc)};
candidate_doic_conditions([{Owner, PeerId} | Rest], Context, Now, S, Acc) when
    is_pid(Owner), is_binary(PeerId)
->
    case route_doic_conditions(Owner, PeerId, Context, Now, S) of
        {ok, _} = Conditions ->
            candidate_doic_conditions(Rest, Context, Now, S, [{Owner, PeerId, Conditions} | Acc]);
        {error, unauthorized} = Denied ->
            candidate_doic_conditions(Rest, Context, Now, S, [{Owner, PeerId, Denied} | Acc]);
        {error, _} = Error ->
            Error
    end;
candidate_doic_conditions(_, _, _, _, _) ->
    {error, invalid_target}.

select_doic_candidate(Candidates, Pool, Context, Draws, S) when is_list(Pool) ->
    case lists:all(fun valid_doic_pool_entry/1, Pool) of
        false ->
            {error, invalid_target};
        true ->
            case candidate_doic_conditions(Candidates, Context, S) of
                {ok, Snapshot} -> select_doic_filtered(Pool, Snapshot, Draws, S);
                {error, _} = Error -> Error
            end
    end;
select_doic_candidate(_, _, _, _, _) ->
    {error, invalid_target}.

valid_doic_pool_entry(#{peer_id := Id, priority := Priority, weight := Weight}) ->
    is_binary(Id) andalso is_integer(Priority) andalso is_integer(Weight) andalso Weight > 0;
valid_doic_pool_entry(_) ->
    false.

select_doic_filtered(Pool, Snapshot, Draws, S) ->
    case necto_diameter_doic:filter_candidates(Snapshot, Draws) of
        {ok, #{eligible := Eligible} = Filtered} ->
            Ids = lists:usort([Id || {_, Id} <- Eligible]),
            Total = opendsc_routing:weight_total(Pool, Ids),
            Selected =
                case Total of
                    0 ->
                        none;
                    _ ->
                        {ok, #{peer_id := Id} = Route} =
                            opendsc_routing:select([Pool], Ids, rand:uniform(Total)),
                        {Owner, Id} = lists:keyfind(Id, 2, Eligible),
                        {Owner, Route}
                end,
            SelectedContext =
                case Selected of
                    {SelectedOwner, _} ->
                        Connection = lookup(maps:get(table, S), {owner, SelectedOwner}),
                        maps:merge(
                            diagnostic_context(Connection),
                            maps:with([transport_protocol], Connection)
                        );
                    none ->
                        undefined
                end,
            {ok, (maps:without([eligible], Filtered))#{
                selected => Selected, selected_context => SelectedContext
            }};
        {error, _} = Error ->
            Error
    end.

route_target_host(Owner, Context, S) ->
    case maps:get(doic_target_host, Context, undefined) of
        undefined ->
            maps:get(peer_origin_host, lookup(maps:get(table, S), {owner, Owner}), undefined);
        Host ->
            Host
    end.

route_condition_results([], Conditions) ->
    {ok, Conditions};
route_condition_results([{Scope, {ok, Condition}} | Rest], Conditions) ->
    route_condition_results(Rest, Conditions#{Scope => Condition});
route_condition_results([{_, {error, _} = Error} | _], _) ->
    Error.

lookup_doic_record(Key, Now, S) ->
    T = maps:get(table, S),
    case validate_doic_key_records(Key, T) of
        ok -> lookup_checked_doic_record(Key, Now, S, T);
        {error, _} = Error -> Error
    end.

lookup_checked_doic_record(Key, Now, S, T) ->
    case ets:lookup(T, {doic, Key}) of
        [] ->
            {ok, not_found};
        [
            {
                {doic, Key},
                #{
                    record_version := 1,
                    source_owner := Owner,
                    source_peer := PeerId,
                    authorization := Context
                } = Record
            } =
                Entry
        ] ->
            case valid_doic_record(Entry) of
                true -> lookup_valid_doic_record(Key, Record, Owner, PeerId, Context, Now, S);
                false -> {error, invalid_doic_record}
            end;
        [{{doic, Key}, #{record_version := 1}}] ->
            {error, invalid_doic_record};
        _ ->
            {error, unsupported_doic_record_version}
    end.

lookup_valid_doic_record(Key, Record, Owner, PeerId, Context, Now, S) ->
    T = maps:get(table, S),
    case doic_record_authorized(Owner, PeerId, Context, S) of
        true ->
            Current = expire_doic_record(Key, Record, Now, T),
            lookup_doic_recovery(Key, Current, Now, T);
        false ->
            Connection = lookup(T, {owner, Owner}),
            case is_process_alive(Owner) andalso maps:get(admitted, Connection, false) of
                true ->
                    maybe_end_doic_record(Key, Record, unauthorized, T),
                    Inactive = Record#{active => false},
                    true = ets:insert(T, {{doic, Key}, Inactive}),
                    ets:delete(T, {doic_recovery, Key}),
                    self() ! doic_conditions_changed,
                    {ok, (maps:without([authorization], Inactive))#{recovery => undefined}};
                false ->
                    ok = forget_doic_owner(Owner, S),
                    {ok, not_found}
            end
    end.

lookup_doic_recovery(Key, Current, Now, T) ->
    case ets:lookup(T, {doic_recovery, Key}) of
        [{{doic_recovery, Key}, #{record_version := 1} = Recovery} = Entry] ->
            case valid_doic_record(Entry) of
                false ->
                    {error, invalid_doic_record};
                true ->
                    case Now < maps:get(deadline, Recovery) of
                        true ->
                            {ok, (maps:without([authorization], Current))#{
                                recovery => maps:without([source_owner], Recovery)
                            }};
                        false ->
                            ets:delete(T, {doic_recovery, Key}),
                            {ok, (maps:without([authorization], Current))#{recovery => undefined}}
                    end
            end;
        [] ->
            {ok, (maps:without([authorization], Current))#{recovery => undefined}};
        _ ->
            {error, unsupported_doic_record_version}
    end.

expire_doic_record(Key, #{active := true, expiry := Expiry} = Record, Now, T) when Now >= Expiry ->
    emit_doic_ended(Key, Record, expired, T),
    Inactive = Record#{active => false},
    true = ets:insert(T, {{doic, Key}, Inactive}),
    self() ! doic_conditions_changed,
    case maps:get(reduction, Record) of
        100 when Now < Expiry + 30000 ->
            true = ets:insert(
                T,
                {{doic_recovery, Key}, #{
                    record_version => 1,
                    source_owner => maps:get(source_owner, Record),
                    expiry => Expiry,
                    deadline => Expiry + 30000
                }}
            );
        _ ->
            ok
    end,
    Inactive;
expire_doic_record(_, Record, _, _) ->
    Record.

maybe_end_doic_record(Key, #{active := true, expiry := Expiry} = Record, Reason, T) ->
    EndReason =
        case doic_now() >= Expiry of
            true -> expired;
            false -> Reason
        end,
    emit_doic_ended(Key, Record, EndReason, T);
maybe_end_doic_record(_, _, _, _) ->
    ok.

emit_doic_ended({Application, _, _}, #{source_owner := Owner}, Reason, T) ->
    Connection = lookup(T, {owner, Owner}),
    necto_core_log:emit(
        <<"abatement_ended">>,
        maps:merge(Connection, #{
            application_id => Application, reason => Reason, outcome => ended
        })
    ).

doic_alarm_refresh(#{table := T} = State) ->
    case validate_doic_records(T) of
        ok ->
            Records = ets:match_object(T, {{doic, '_'}, '_'}),
            doic_alarm_refresh_valid(Records, State);
        {error, _} ->
            doic_invalid_record_event(),
            State
    end.

doic_invalid_record_event() ->
    necto_core_log:emit(<<"diameter.integration.error">>, #{
        reason => alarm_condition_invalid,
        reason_detail => invalid_doic_record
    }).

valid_doic_alarm_record(
    {{doic, Key}, #{
        record_version := 1,
        source_owner := Owner,
        active := Active,
        source_peer := Peer,
        authorization := Authorization,
        sequence := Sequence,
        algorithm := loss,
        expiry := Expiry,
        reduction := Reduction
    }}
) ->
    valid_doic_key(Key) andalso local_owner(Owner) andalso
        is_boolean(Active) andalso is_binary(Peer) andalso byte_size(Peer) > 0 andalso
        valid_doic_authorization(Key, Owner, Peer, Authorization) andalso
        is_integer(Sequence, 0, 16#FFFFFFFFFFFFFFFF) andalso
        is_integer(Expiry) andalso
        is_integer(Reduction, 0, 100);
valid_doic_alarm_record(_) ->
    false.

valid_doic_authorization(
    {Application, _, _},
    Owner,
    Peer,
    #{
        selected := {Owner, Peer},
        ingress := Ingress,
        revisions := Revisions,
        fields := #{
            destination_realm := Realm,
            application_id := Application,
            command_code := Command
        } = Fields
    } = Authorization
) when
    is_map(Revisions),
    is_binary(Realm),
    byte_size(Realm) > 0,
    is_integer(Command, 0, 16#FFFFFF)
->
    valid_doic_revision(Peer, Revisions) andalso
        valid_doic_ingress_authorization(Ingress, Authorization, Fields, Revisions);
valid_doic_authorization(_, _, _, _) ->
    false.

valid_doic_ingress_authorization(undefined, _, _, _) ->
    true;
valid_doic_ingress_authorization(
    Ingress, #{ingress_origin_realm := Realm}, #{peer_id := Peer}, Revisions
) when
    is_pid(Ingress),
    is_binary(Realm),
    byte_size(Realm) > 0,
    is_binary(Peer),
    byte_size(Peer) > 0
->
    node(Ingress) =:= node() andalso valid_doic_revision(Peer, Revisions);
valid_doic_ingress_authorization(_, _, _, _) ->
    false.

local_owner(Owner) ->
    is_pid(Owner) andalso node(Owner) =:= node().

valid_doic_revision(Peer, Revisions) ->
    case maps:find(Peer, Revisions) of
        {ok, Revision} -> is_reference(Revision) orelse is_integer(Revision);
        error -> false
    end.

valid_doic_key({Application, Scope, Target}) ->
    is_integer(Application, 0, 16#FFFFFFFF) andalso
        (Scope =:= host orelse Scope =:= realm orelse Scope =:= peer) andalso
        opendsc_config_schema:valid_identity(Target);
valid_doic_key(_) ->
    false.

doic_alarm_refresh_valid(Records, #{table := T, doic_alarm_peers := Previous} = State) ->
    Now = doic_now(),
    lists:foreach(
        fun({{doic, Key}, #{record_version := 1} = Record}) ->
            _ = expire_doic_record(Key, Record, Now, T)
        end,
        Records
    ),
    Active = [
        {Peer, Expiry}
     || {{doic, _}, #{
            record_version := 1,
            active := true,
            source_peer := Peer,
            expiry := Expiry
        }} <- ets:match_object(T, {{doic, '_'}, '_'})
    ],
    Current = maps:from_list([{Peer, true} || {Peer, _} <- Active]),
    Raises = [
        {raise, peer_overloaded, {peer, Peer}, major}
     || Peer <- maps:keys(Current), not maps:is_key(Peer, Previous)
    ],
    Clears = [
        {clear, peer_overloaded, {peer, Peer}}
     || Peer <- maps:keys(Previous), not maps:is_key(Peer, Current)
    ],
    Updated = condition_actions(State#{doic_alarm_peers => Current}, Raises ++ Clears),
    Scheduled = condition_schedule_if_enabled(Updated),
    doic_alarm_schedule(Scheduled, Active, Now).

doic_alarm_raised(#{doic_alarm_peers := Peers}) ->
    [{raise, peer_overloaded, {peer, Peer}, major} || Peer <- maps:keys(Peers)].

local_alarm_sync(State) ->
    case whereis(necto_lifecycle) of
        undefined ->
            State;
        Pid ->
            gen_server:cast(Pid, {request_local_alarm_observation, self()}),
            State
    end.

local_alarm_observe(Pid, Sequence, Active, #{local_alarm_observation := Previous} = State) ->
    Current =
        case Previous of
            {Pid, PreviousSequence, _} when PreviousSequence >= Sequence -> false;
            _ -> whereis(necto_lifecycle) =:= Pid
        end,
    case Current of
        false ->
            State;
        true ->
            Actions =
                case {Previous, Active} of
                    {{_, _, Active}, _} -> [];
                    {_, true} -> [{raise, local_overload, {node, node()}, major}];
                    {_, false} -> [{clear, local_overload, {node, node()}}]
                end,
            condition_schedule_if_enabled(
                condition_actions(
                    State#{local_alarm_observation => {Pid, Sequence, Active}}, Actions
                )
            )
    end.

local_alarm_raised(#{local_alarm_observation := {_, _, true}}) ->
    [{raise, local_overload, {node, node()}, major}];
local_alarm_raised(_) ->
    [].

doic_alarm_schedule(State, Active, Now) ->
    case maps:get(doic_alarm_timer, State) of
        undefined -> ok;
        Timer -> _ = erlang:cancel_timer(Timer)
    end,
    Next =
        case Active of
            [] ->
                undefined;
            _ ->
                Expiry = lists:min([Deadline || {_, Deadline} <- Active]),
                erlang:start_timer(max(0, Expiry - Now), self(), doic_alarm_tick)
        end,
    State#{doic_alarm_timer => Next}.

revalidate_doic_records(S) ->
    T = maps:get(table, S),
    Records = ets:match_object(T, {{doic, '_'}, '_'}),
    case {Records, opendsc_config:published_snapshot(), validate_doic_records(T)} of
        {_, _, {error, _} = Error} ->
            Error;
        {[], _, ok} ->
            ok;
        {_, {ok, #{peer_revisions := Revisions, partner_policies := Policies}}, ok} when
            is_map(Revisions), is_map(Policies)
        ->
            revalidate_doic_entries(Records, S);
        _ ->
            {error, invalid_snapshot}
    end.

revalidate_doic_entries(Records, S) ->
    T = maps:get(table, S),
    Valid = lists:all(
        fun
            (
                {{doic, _}, #{
                    record_version := 1,
                    source_owner := Owner,
                    source_peer := PeerId,
                    authorization := Context
                }}
            ) ->
                is_pid(Owner) andalso is_binary(PeerId) andalso is_map(Context);
            (_) ->
                false
        end,
        Records
    ),
    case Valid of
        false -> {error, invalid_doic_record};
        true -> revalidate_valid_doic_entries(Records, S, T)
    end.

revalidate_valid_doic_entries(Records, S, T) ->
    lists:foreach(
        fun(
            {
                {doic, Key},
                #{source_owner := Owner, source_peer := PeerId, authorization := Context} = R
            }
        ) ->
            case doic_record_authorized(Owner, PeerId, Context, S) of
                true ->
                    ok;
                false ->
                    maybe_end_doic_record(Key, R, unauthorized, T),
                    true = ets:insert(T, {{doic, Key}, R#{active => false}}),
                    ets:delete(T, {doic_recovery, Key})
            end
        end,
        Records
    ),
    self() ! doic_conditions_changed,
    ok.

forget_doic_owner(Owner, S) ->
    T = maps:get(table, S),
    case validate_doic_records(T) of
        ok ->
            forget_valid_doic_owner(Owner, T);
        {error, _} ->
            doic_invalid_record_event()
    end,
    self() ! doic_conditions_changed,
    ok.

forget_valid_doic_owner(Owner, T) ->
    lists:foreach(
        fun
            ({{Kind, Key}, #{source_owner := RecordOwner} = Record} = Entry) when
                (Kind =:= doic orelse Kind =:= doic_recovery), RecordOwner =:= Owner
            ->
                case valid_doic_record(Entry) of
                    true ->
                        case Kind of
                            doic ->
                                maybe_end_doic_record(Key, Record, peer_removed, T);
                            doic_recovery ->
                                ok
                        end,
                        ets:delete(T, {Kind, Key});
                    false ->
                        doic_invalid_record_event()
                end;
            (_) ->
                ok
        end,
        ets:tab2list(T)
    ).

end_doic_publication_state(Token, Version, Owner, S) ->
    case maps:get(doic_publication, S) of
        {transition, Owner, Token, Version} ->
            case opendsc_config:published_snapshot() of
                {ok, #{version := Version}} ->
                    Ready = S#{doic_publication => {ready, Owner, Version}},
                    case revalidate_doic_records(Ready) of
                        ok -> {ok, Ready};
                        {error, _} = Error -> Error
                    end;
                _ ->
                    {error, snapshot_not_published}
            end;
        _ ->
            {error, invalid_transition}
    end.

release_doic_waiters(S) ->
    lists:foreach(
        fun({From, Request}) ->
            Reply =
                case Request of
                    {routing_authorized, _, _, _} ->
                        routing_authorization(Request, S);
                    {doic_lookup, Application, Scope, Target} ->
                        lookup_doic(Application, Scope, Target, S);
                    {doic_route_conditions, Owner, PeerId, Context} ->
                        route_doic_conditions(Owner, PeerId, Context, S);
                    {doic_candidate_conditions, Candidates, Context} ->
                        candidate_doic_conditions(Candidates, Context, S);
                    {doic_select, Candidates, Pool, Context, Draws} ->
                        select_doic_candidate(Candidates, Pool, Context, Draws, S);
                    _ ->
                        routing_peer_eligible(Request, S)
                end,
            gen_server:reply(From, Reply)
        end,
        lists:reverse(maps:get(doic_waiters, S))
    ),
    S#{doic_waiters => []}.

routing_authorization(
    {routing_authorized, Owner, PeerId,
        #{
            revisions := Captured,
            fields := #{
                destination_realm := Realm,
                application_id := Application,
                command_code := Command
            }
        } = Context},
    #{stopping := false, doic_publication := {ready, Authority, Version}} = S
) when
    is_pid(Owner),
    is_map(Captured),
    is_binary(Realm),
    byte_size(Realm) > 0,
    is_integer(Application, 0, 16#FFFFFFFF),
    is_integer(Command, 0, 16#FFFFFF)
->
    case {whereis(opendsc_config), opendsc_config:published_snapshot()} of
        {Authority,
            {ok, #{
                version := Version, peer_revisions := Current, partner_policies := Policies
            }}} when is_map(Current), is_map(Policies) ->
            authorized_association(Owner, PeerId, Captured, Current, S) andalso
                opendsc_screening:check(
                    outbound, Realm, Application, Command, maps:get(PeerId, Policies, undefined)
                ) =:= allow andalso
                authorized_ingress(Context, Current, Policies, S);
        _ ->
            false
    end;
routing_authorization(_, _) ->
    false.

authorized_ingress(#{ingress := undefined}, _Current, _Policies, _S) ->
    true;
authorized_ingress(
    #{
        ingress := Owner,
        ingress_origin_realm := Realm,
        revisions := Captured,
        fields := #{peer_id := PeerId, application_id := Application, command_code := Command}
    },
    Current,
    Policies,
    S
) when is_pid(Owner), is_binary(Realm), byte_size(Realm) > 0 ->
    authorized_association(Owner, PeerId, Captured, Current, S) andalso
        opendsc_screening:check(
            inbound, Realm, Application, Command, maps:get(PeerId, Policies, undefined)
        ) =:= allow;
authorized_ingress(_, _, _, _) ->
    false.

authorized_association(Owner, PeerId, Captured, Current, S) ->
    case {maps:find(PeerId, Captured), maps:find(PeerId, Current)} of
        {{ok, Revision}, {ok, Revision}} ->
            local_owner(Owner) andalso is_process_alive(Owner) andalso
                association_transport_alive(Owner, S) andalso
                routing_peer_eligible({routing_peer, Owner, PeerId, Revision}, S);
        _ ->
            false
    end.

association_transport_alive(Owner, S) ->
    case lookup(maps:get(table, S), {owner, Owner}) of
        #{tcp := Transport} when is_pid(Transport) -> is_process_alive(Transport);
        _ -> false
    end.

routing_peer_eligible({routing_peer, Owner, PeerId}, S) ->
    C = lookup(maps:get(table, S), {owner, Owner}),
    not maps:get(stopping, S) andalso
        maps:get(admission_accepted, C, false) andalso
        maps:get(peer_id, C, undefined) =:= PeerId andalso
        not maps:is_key(change_id, C);
routing_peer_eligible({routing_peer, Owner, PeerId, Revision}, S) ->
    C = lookup(maps:get(table, S), {owner, Owner}),
    not maps:get(stopping, S) andalso generation_eligible(C, PeerId, Revision, S).

terminal_observed(#{owner := _, tcp := _} = C) ->
    _ = erlang:send_after(1000, self(), {evict, C}),
    C#{subscription_terminal => true};
terminal_observed(C) ->
    C.

complete_terminal(#{terminal_at := At} = C, S) ->
    NeedsJoin =
        maps:get(admission_accepted, C, false) orelse
            maps:get(recovery, C, false) orelse maps:get(admitted, C, false),
    case
        not maps:get(terminal_logged, C, false) andalso
            (not NeedsJoin orelse maps:get(subscription_terminal, C, false))
    of
        true ->
            schedule_retry(C, S),
            case maps:get(admitted, C, false) of
                true ->
                    necto_core_log:emit(
                        <<"diameter.peer.down">>,
                        C#{
                            reason => connection_closed,
                            previous_state => maps:get(
                                terminal_previous_state,
                                C,
                                maps:get(watchdog_state, C, okay)
                            ),
                            new_state => down,
                            uptime_ms => max(0, At - maps:get(up_at, C, maps:get(started, C)))
                        }
                    ),
                    emit_unreachable_routes(C, S, At);
                false ->
                    ok
            end,
            C#{terminal_logged => true};
        false ->
            C
    end;
complete_terminal(C, _) ->
    C.

complete_disconnect(
    #{
        terminal_reason := {shutdown, dpa_timeout},
        tcp_terminated := true,
        outgoing_dpr := {_, _, _}
    } = C,
    S
) ->
    Updated =
        case maps:get(dpa_received, C, false) orelse maps:get(dpa_timeout_logged, C, false) of
            true ->
                C;
            false ->
                necto_core_log:emit(
                    <<"diameter.peer.dpa_timeout">>,
                    C#{deadline_ms => connection_timer(C, dpa_timeout_ms, S, 2000)}
                ),
                C#{dpa_timeout_logged => true}
        end,
    record_shutdown_disconnect(Updated);
complete_disconnect(C, _) ->
    record_shutdown_disconnect(C).

record_shutdown_disconnect(
    #{
        outgoing_disconnect_cause := 2,
        outgoing_dpr := {_, _, _},
        tcp_terminated := true
    } = C
) ->
    case {maps:get(shutdown_disconnect_recorded, C, false), necto_lifecycle:drain_status()} of
        {true, _} ->
            C;
        {false, #{phase := disconnecting}} ->
            Dpa =
                case maps:get(dpa_received, C, false) of
                    true -> received;
                    false -> timeout
                end,
            case
                necto_lifecycle:record_peer_disconnect(#{
                    cause => 2,
                    dpr_sent => true,
                    dpa => Dpa,
                    terminal => joined
                })
            of
                ok ->
                    C#{shutdown_disconnect_recorded => true};
                {error, _Reason} ->
                    necto_core_log:emit(<<"diameter.integration.error">>, #{
                        reason => shutdown_failed
                    }),
                    C
            end;
        _ ->
            C
    end;
record_shutdown_disconnect(C) ->
    C.

finish_join(#{monitors := Ms, terminal_waiter := {From, Timer}} = S) when
    map_size(Ms) =:= 0
->
    case maps:get(service_active, S, false) of
        false ->
            _ = erlang:cancel_timer(Timer),
            gen_server:reply(From, ok),
            maps:remove(terminal_waiter, S);
        true ->
            S
    end;
finish_join(S) ->
    S.

change_has_live_owners(ChangeId, S) ->
    lists:any(
        fun
            ({{owner, Owner}, #{change_id := OwnerChange} = C}) when OwnerChange =:= ChangeId ->
                is_process_alive(Owner) orelse
                    case maps:find(tcp, C) of
                        {ok, Tcp} -> is_process_alive(Tcp);
                        error -> false
                    end;
            (_) ->
                false
        end,
        ets:tab2list(maps:get(table, S))
    ).

discard_change(ChangeId, S) ->
    Generations = maps:filter(
        fun(_, Generation) -> maps:get(change_id, Generation, undefined) =/= ChangeId end,
        maps:get(generations, S)
    ),
    RemainingBindings = maps:filter(
        fun(_, Binding) ->
            not is_map(Binding) orelse maps:get(change_id, Binding, undefined) =/= ChangeId
        end,
        maps:get(transport_generations, S)
    ),
    S#{
        generations => Generations,
        transport_generations => RemainingBindings
    }.

stage_generation(ChangeId, Peer, Revision, S) when
    is_reference(ChangeId), is_map(Peer), Revision =/= undefined
->
    PeerId = maps:get(id, Peer, undefined),
    case {is_binary(PeerId), generation_listener(Peer, maps:get(config, S))} of
        {false, _} ->
            {error, invalid_peer};
        {true, {error, Reason}} ->
            {error, Reason};
        {true, {ok, ListenerId, Endpoint}} ->
            Key = {PeerId, Revision, ChangeId},
            Generations = maps:get(generations, S),
            case maps:find(Key, Generations) of
                {ok, #{change_id := ChangeId, peer := Peer} = Existing} ->
                    {ok, Existing, S};
                {ok, _} ->
                    {error, generation_conflict};
                error ->
                    case listener_claimed(ListenerId, Endpoint, Key, Generations) of
                        true ->
                            {error, listener_in_use};
                        false ->
                            Metadata = #{
                                peer => Peer,
                                peer_id => PeerId,
                                peer_revision => Revision,
                                listener_id => ListenerId,
                                listener_endpoint => Endpoint,
                                change_id => ChangeId,
                                lifecycle => staged
                            },
                            {ok, Metadata, S#{generations => Generations#{Key => Metadata}}}
                    end
            end
    end;
stage_generation(_, _, _, _) ->
    {error, invalid_generation}.

generation_listener(
    #{
        direction := inbound,
        id := PeerId,
        transport := Transport,
        local_addresses := Addresses,
        local_port := Port
    } = Peer,
    _Config
) when
    is_binary(PeerId),
    (Transport =:= tcp orelse Transport =:= sctp),
    is_list(Addresses),
    Addresses =/= [],
    is_integer(Port),
    Port >= 1,
    Port =< 65535
->
    Device = maps:get(bind_device, Peer, undefined),
    Endpoint = #{transport => Transport, addresses => Addresses, port => Port, device => Device},
    {ok, {peer_endpoint, PeerId, Transport, Addresses, Port, Device}, Endpoint};
generation_listener(Peer, Config) ->
    case {maps:get(direction, Peer, undefined), maps:find(listener_id, Peer)} of
        {outbound, error} ->
            {ok, undefined, undefined};
        {inbound, {ok, ListenerId}} ->
            Catalogue = maps:get(listener_catalogue, Config, #{}),
            case maps:find(ListenerId, Catalogue) of
                error ->
                    {error, unknown_listener};
                {ok, Endpoint} ->
                    PeerLocalAddresses =
                        case maps:get(transport, Peer, tcp) of
                            sctp ->
                                maps:get(
                                    local_addresses,
                                    Peer,
                                    [maps:get(local_address, Peer, undefined)]
                                );
                            _ ->
                                [maps:get(local_address, Peer, undefined)]
                        end,
                    Compatible =
                        maps:get(transport, Peer, tcp) =:= maps:get(transport, Endpoint) andalso
                            PeerLocalAddresses =/= [] andalso
                            maps:get(bind_device, Peer, undefined) =:=
                                maps:get(device, Endpoint, undefined) andalso
                            lists:all(
                                fun(Address) ->
                                    Address =/= undefined andalso
                                        (lists:member(
                                            Address, maps:get(addresses, Endpoint, [])
                                        ) orelse wildcard(Address))
                                end,
                                PeerLocalAddresses
                            ),
                    case Compatible of
                        true -> {ok, ListenerId, Endpoint};
                        false -> {error, listener_mismatch}
                    end
            end;
        _ ->
            {error, invalid_peer}
    end.

listener_claimed(undefined, _, _, _) ->
    false;
listener_claimed(ListenerId, Endpoint, CandidateKey, Generations) ->
    lists:any(
        fun({Key, Generation}) ->
            Key =/= CandidateKey andalso
                maps:get(lifecycle, Generation, terminal) =/= terminal andalso
                (maps:get(listener_id, Generation, undefined) =:= ListenerId orelse
                    endpoints_overlap(Endpoint, maps:get(listener_endpoint, Generation, undefined)))
        end,
        maps:to_list(Generations)
    ).

endpoints_overlap(
    #{transport := Transport, port := Port, addresses := A} = First,
    #{transport := Transport, port := Port, addresses := B} = Second
) ->
    DeviceA = maps:get(device, First, undefined),
    DeviceB = maps:get(device, Second, undefined),
    (DeviceA =:= undefined orelse DeviceB =:= undefined orelse DeviceA =:= DeviceB) andalso
        lists:any(
            fun(Address) ->
                lists:any(
                    fun(Other) ->
                        local_address_match(Address, Other) orelse
                            local_address_match(Other, Address)
                    end,
                    B
                )
            end,
            A
        );
endpoints_overlap(_, _) ->
    false.

generation_metadata(#{change_id := ChangeId} = Metadata, S) ->
    PeerId = maps:get(peer_id, Metadata, undefined),
    Revision = maps:get(peer_revision, Metadata, undefined),
    case maps:find({PeerId, Revision, ChangeId}, maps:get(generations, S)) of
        {ok, #{change_id := ChangeId, peer := Peer} = Generation} ->
            case maps:get(peer, Metadata, undefined) =:= Peer of
                true ->
                    case lists:member(maps:get(lifecycle, Generation), [retiring, terminal]) of
                        true ->
                            {error, retired};
                        false ->
                            {ok, Peer,
                                maps:with(
                                    [
                                        peer_id,
                                        peer_revision,
                                        listener_id,
                                        listener_endpoint,
                                        change_id,
                                        lifecycle
                                    ],
                                    Generation
                                )}
                    end;
                false ->
                    {error, invalid_generation}
            end;
        _ ->
            {error, invalid_generation}
    end;
generation_metadata(Peer, _) ->
    {ok, Peer, #{}}.

bind_transport_generation(Ref, Generation, S) ->
    Binding =
        case maps:is_key(change_id, Generation) of
            true ->
                maps:with([peer_id, peer_revision, change_id, listener_id], Generation);
            false ->
                legacy
        end,
    Bindings = maps:get(transport_generations, S),
    case maps:find(Ref, Bindings) of
        {ok, Binding} ->
            {ok, Bindings};
        {ok, _} ->
            {error, generation_conflict};
        error ->
            case is_map(Binding) andalso lists:member(Binding, maps:values(Bindings)) of
                true -> {error, generation_conflict};
                false -> {ok, Bindings#{Ref => Binding}}
            end
    end.

admission_peers(#{change_id := _} = C, S) ->
    case generation_retiring(C, S) of
        true ->
            [];
        false ->
            case maps:get(enabled, maps:get(peer, C), true) of
                true -> [maps:get(peer, C)];
                false -> []
            end
    end;
admission_peers(_, S) ->
    [Peer || Peer <- maps:get(peers, S), maps:get(enabled, Peer, true)].

peer_administrative_state(#{enabled := false}) ->
    disabled;
peer_administrative_state(_) ->
    enabled.

peer_view(Peer, Configured, Owners, Live, S) ->
    View = #{
        configured => Configured,
        administrative_state => peer_administrative_state(Peer),
        state => peer_observed_state(Peer, Owners, Live, S)
    },
    case {maps:get(state, View), connected_owners(Owners, Live, S)} of
        {connected, [#{local_applications := _} = Connection | _]} ->
            View#{negotiated_applications => negotiated_applications(Connection)};
        _ ->
            View
    end.

%% Application-Ids from the CER/CEA exchange (RFC 6733 section 5.3); Relay
%% (0xFFFFFFFF) on either side supports every application of the other side.
negotiated_applications(Connection) ->
    Local = lists:usort(maps:get(local_applications, Connection, [])),
    Remote = lists:usort(maps:get(applications, Connection, [])),
    Relay = 16#FFFFFFFF,
    Common =
        case {lists:member(Relay, Local), lists:member(Relay, Remote)} of
            {true, _} -> Remote;
            {false, true} -> Local;
            {false, false} -> [Id || Id <- Local, lists:member(Id, Remote)]
        end,
    #{local => Local, remote => Remote, common => Common}.

connected_owners(Owners, Live, S) ->
    [C || {Owner, C} <- Owners, owner_connected(Owner, C, Live, S)].

owner_connected(Owner, C, Live, S) ->
    maps:get(Owner, Live, false) =:= true andalso maps:get(condition_up, C, false) =:= true andalso
        generation_eligible(C, maps:get(peer_id, C), maps:get(peer_revision, C), S).

peer_observed_state(#{enabled := false}, _, _, _) ->
    disconnected;
peer_observed_state(_, Owners, Live, S) ->
    peer_view_state(Owners, Live, S).

peer_view_state([], _, _) ->
    disconnected;
peer_view_state(Owners, Live, S) ->
    Connected = lists:any(fun({Owner, C}) -> owner_connected(Owner, C, Live, S) end, Owners),
    case Connected of
        true ->
            connected;
        false ->
            case lists:any(fun({_, C}) -> generation_retiring(C, S) end, Owners) of
                true -> closing;
                false -> connecting
            end
    end.

generation_eligible(C, PeerId, Revision, S) ->
    ChangeId = maps:get(change_id, C, undefined),
    case maps:find({PeerId, Revision, ChangeId}, maps:get(generations, S)) of
        {ok, Generation} ->
            not maps:get(stopping, S) andalso
                maps:get(admission_accepted, C, false) andalso
                maps:get(peer_id, C, undefined) =:= PeerId andalso
                maps:get(peer_revision, C, undefined) =:= Revision andalso
                not generation_retiring(C, S) andalso
                not lists:member(maps:get(lifecycle, Generation), [retiring, terminal]);
        error ->
            false
    end.

generation_retiring(C, S) ->
    case maps:is_key(change_id, C) of
        false ->
            false;
        true ->
            lists:member(maps:get(lifecycle, C, staged), [retiring, terminal]) orelse
                maps:is_key(maps:get(ref, C, undefined), maps:get(retired_transports, S))
    end.

generation_event_current(C, Ref, S) ->
    case maps:is_key(change_id, C) of
        false ->
            true;
        true ->
            maps:get(ref, C, undefined) =:= Ref andalso not generation_retiring(C, S)
    end.

retire_generation_ref(Ref, #{change_id := ChangeId} = Metadata, S) when
    is_reference(ChangeId)
->
    case maps:is_key(Ref, maps:get(retired_transports, S)) of
        true ->
            {error, retired};
        false ->
            case generation_metadata(Metadata, S) of
                {ok, _, Generation} ->
                    case bind_transport_generation(Ref, Generation, S) of
                        {ok, Bindings} ->
                            {ok, retire_ref(Ref, S#{transport_generations => Bindings})};
                        {error, _} = Error ->
                            Error
                    end;
                {error, _} = Error ->
                    Error
            end
    end;
retire_generation_ref(_, _, _) ->
    {error, invalid_generation}.

retire_ref(Ref, S) ->
    T = maps:get(table, S),
    Owners = [
        {Owner, C}
     || {{owner, Owner}, #{ref := OwnerRef} = C} <- ets:tab2list(T),
        OwnerRef =:= Ref
    ],
    BoundGeneration =
        case maps:get(Ref, maps:get(transport_generations, S), undefined) of
            #{
                peer_id := BoundPeer,
                peer_revision := BoundRevision,
                change_id := BoundChange
            } ->
                [{BoundPeer, BoundRevision, BoundChange}];
            _ ->
                []
        end,
    GenerationKeys = lists:usort(
        BoundGeneration ++
            [
                {maps:get(peer_id, C), maps:get(peer_revision, C), maps:get(change_id, C)}
             || {_, C} <- Owners,
                maps:is_key(change_id, C)
            ]
    ),
    lists:foreach(
        fun({Owner, C}) ->
            ok = forget_doic_owner(Owner, S),
            Retiring = C#{lifecycle => retiring},
            true = ets:insert(T, {{owner, Owner}, Retiring}),
            case Retiring of
                #{tcp := Tcp} -> true = ets:insert(T, {{tcp, Tcp}, Retiring});
                _ -> ok
            end
        end,
        Owners
    ),
    Reservations = lists:foldl(
        fun({Owner, C}, Acc) ->
            case maps:find(maps:get(peer_id, C, undefined), Acc) of
                {ok, #{owner := Owner}} -> maps:remove(maps:get(peer_id, C), Acc);
                _ -> Acc
            end
        end,
        maps:get(reservations, S),
        Owners
    ),
    Retired = maps:get(retired_transports, S),
    Next = S#{
        reservations => Reservations,
        retired_transports => Retired#{Ref => GenerationKeys}
    },
    lists:foldl(
        fun({PeerId, Revision, ChangeId}, Acc) ->
            update_generation_lifecycle(Acc, PeerId, Revision, ChangeId, retiring)
        end,
        Next,
        GenerationKeys
    ).

transport_quiescent(Ref, S) ->
    T = maps:get(table, S),
    not lists:any(
        fun
            ({{owner, _}, #{ref := OwnerRef, owner := Owner} = C}) when OwnerRef =:= Ref ->
                is_process_alive(Owner) orelse
                    case maps:find(tcp, C) of
                        {ok, Tcp} -> is_process_alive(Tcp);
                        error -> false
                    end;
            (_) ->
                false
        end,
        ets:tab2list(T)
    ).

terminalize_ref(Ref, S) ->
    GenerationKeys = maps:get(Ref, maps:get(retired_transports, S), []),
    lists:foldl(
        fun({PeerId, Revision, ChangeId}, Acc) ->
            update_generation_lifecycle(Acc, PeerId, Revision, ChangeId, terminal)
        end,
        S,
        GenerationKeys
    ).

update_generation_lifecycle(S, undefined, _, _, _) ->
    S;
update_generation_lifecycle(S, _, undefined, _, _) ->
    S;
update_generation_lifecycle(S, PeerId, Revision, ChangeId, Lifecycle) ->
    Generations = maps:get(generations, S),
    Key = {PeerId, Revision, ChangeId},
    case maps:find(Key, Generations) of
        {ok, Generation} ->
            S#{generations => Generations#{Key => Generation#{lifecycle => Lifecycle}}};
        error ->
            S
    end.

finish_transport_waiters(S) ->
    lists:foldl(
        fun({Ref, Waiters}, Acc) ->
            case transport_quiescent(Ref, Acc) of
                false ->
                    Acc;
                true ->
                    lists:foreach(
                        fun({From, Timer, _}) ->
                            _ = erlang:cancel_timer(Timer),
                            gen_server:reply(From, ok)
                        end,
                        Waiters
                    ),
                    WaiterMap = maps:remove(Ref, maps:get(transport_waiters, Acc)),
                    terminalize_ref(Ref, Acc#{transport_waiters => WaiterMap})
            end
        end,
        S,
        maps:to_list(maps:get(transport_waiters, S))
    ).

monitor_pid(Pid, #{monitors := Ms} = S) ->
    case maps:is_key(Pid, Ms) of
        true -> S;
        false -> S#{monitors => Ms#{Pid => erlang:monitor(process, Pid)}}
    end.
lookup(T, K) ->
    case ets:lookup(T, K) of
        [{_, C}] -> C;
        [] -> #{}
    end.
connect_start_result_for(Owners) ->
    case
        [
            Reason
         || #{connect_error := Reason} <- Owners,
            local_socket_start_error(Reason)
        ]
    of
        [Reason | _] ->
            {error, {local_start_failed, Reason}};
        [] ->
            case
                lists:any(
                    fun(C) ->
                        maps:is_key(socket, C) orelse maps:get(local_socket_started, C, false)
                    end,
                    Owners
                ) orelse
                    lists:any(fun(C) -> maps:is_key(connect_error, C) end, Owners)
            of
                true -> ready;
                false -> pending
            end
    end.
local_socket_start_error(eaddrnotavail) -> true;
local_socket_start_error(eaddrinuse) -> true;
local_socket_start_error(eafnosupport) -> true;
local_socket_start_error(eacces) -> true;
local_socket_start_error(eperm) -> true;
local_socket_start_error(enodev) -> true;
local_socket_start_error(einval) -> true;
local_socket_start_error(_) -> false.
-spec matches(
    opendsc_config:peer(),
    opendsc_config:host(),
    opendsc_config:realm(),
    map()
) -> boolean().
matches(P, H, R, C) ->
    path_match(P, C) andalso identity_matches(P, H, R).
identity_matches(P, H, R) ->
    opendsc_config:identity_host(maps:get(origin_host, P)) =:=
        opendsc_config:identity_host(H) andalso
        opendsc_config:identity_realm(maps:get(origin_realm, P)) =:=
            opendsc_config:identity_realm(R).
record_sctp_endpoints(Pid, Socket, Locals, LPort, Remotes, RPort, Device, Existing, S) ->
    T = maps:get(table, S),
    C0 = Existing#{
        record_version => 2,
        tcp => Pid,
        socket => Socket,
        transport => sctp,
        transport_protocol => sctp,
        local_address => hd(Locals),
        local_addresses => Locals,
        local_port => LPort,
        remote_address => hd(Remotes),
        remote_addresses => Remotes,
        remote_port => RPort,
        bound_device => Device
    },
    C =
        case
            maps:get(socket, Existing, undefined) =:= Socket andalso
                maps:get(transport, Existing, undefined) =:= sctp
        of
            true -> C0;
            false -> maybe_report_sctp_up(C0#{sctp_up_reported => false})
        end,
    true = ets:insert(T, {{tcp, Pid}, C}),
    case maps:find(owner, C) of
        {ok, Owner} -> true = ets:insert(T, {{owner, Owner}, C});
        error -> ok
    end,
    {reply, ok, monitor_pid(Pid, S)}.

sctp_down(Pid, Reason, #{transport := sctp, tcp := Pid} = C) ->
    Context =
        case maps:get(admission_accepted, C, false) orelse maps:get(type, C) =:= connect of
            true -> C;
            false -> unadmitted_association_context(C)
        end,
    case maps:get(sctp_up_reported, C, false) of
        true -> ok;
        false -> necto_core_log:emit(<<"diameter.sctp.association_up">>, sctp_log_fields(Context))
    end,
    necto_core_log:emit(
        <<"diameter.sctp.association_down">>,
        (sctp_log_fields(Context))#{reason => down_reason(Reason)}
    );
sctp_down(_, _, _) ->
    ok.

maybe_report_sctp_up(#{transport := sctp, sctp_up_reported := false} = C) ->
    case maps:get(type, C) =:= connect orelse maps:get(admission_accepted, C, false) of
        true ->
            necto_core_log:emit(<<"diameter.sctp.association_up">>, sctp_log_fields(C)),
            C#{sctp_up_reported => true};
        false ->
            C
    end;
maybe_report_sctp_up(C) ->
    C.

unadmitted_association_context(C) ->
    maps:without(
        [
            peer_id,
            peer_origin_host,
            peer_origin_realm,
            configured_origin_host,
            configured_origin_realm,
            identity_source
        ],
        C
    ).

path_status(#{transport := sctp, owner := Owner, tcp := Transport} = C, Transport, Address, S) when
    is_pid(Owner)
->
    Closed =
        not is_process_alive(Owner) orelse not is_process_alive(Transport) orelse
            maps:get(tcp_terminated, C, false) orelse maps:is_key(terminal_at, C),
    case {Closed, generation_retiring(C, S)} of
        {true, _} ->
            path_owner_closed;
        {_, true} ->
            path_owner_retired;
        {false, false} ->
            Up =
                not maps:get(stopping, S) andalso maps:get(admission_accepted, C, false) andalso
                    maps:get(admitted, C, false) andalso maps:get(up_reported, C, false),
            case {Up, lists:member(Address, maps:get(remote_addresses, C, []))} of
                {false, _} -> path_peer_not_up;
                {true, false} -> path_address_unknown;
                {true, true} -> live
            end
    end;
path_status(_, _, _, _) ->
    path_owner_unknown.
sctp_log_fields(C) ->
    Parameters =
        case C of
            #{peer := #{sctp_params := Params} = Peer} ->
                necto_diameter_sctp_params:event_fields(
                    Params,
                    maps:get(sctp_parameters, Peer, <<"default">>),
                    length(maps:get(addresses, Peer))
                );
            _ ->
                #{}
        end,
    (maps:merge(C, Parameters))#{
        sctp_local_addresses => maps:get(local_addresses, C, null),
        sctp_remote_addresses => maps:get(remote_addresses, C, null),
        bound_device => maps:get(bound_device, C, null)
    }.
diagnostic_context(C) ->
    Context =
        case C of
            #{transport := sctp} -> sctp_log_fields(C);
            _ -> C
        end,
    maps:with(necto_core_log:common_fields(), Context).
down_reason({shutdown, R}) when is_atom(R) -> R;
down_reason(R) when is_atom(R) -> R;
down_reason(_) -> transport_down.
path_match(P, #{transport := sctp, remote_addresses := Rs, local_addresses := Ls} = C) ->
    maps:get(transport, P, tcp) =:= sctp andalso
        lists:all(fun(A) -> lists:member(A, maps:get(addresses, P)) end, Rs) andalso
        local_addresses_match(maps:get(local_addresses, P), Ls) andalso
        listener_binding_valid(P, C);
path_match(P, #{remote_address := Remote} = C) ->
    maps:get(transport, P, tcp) =:= tcp andalso maps:get(address, P) =:= Remote andalso
        case maps:find(local_address, P) of
            error -> true;
            {ok, Local} -> local_address_match(Local, maps:get(local_address, C, Local))
        end andalso listener_binding_valid(P, C).
listener_binding_valid(P, C) ->
    case {maps:get(direction, P, undefined), maps:find(listener_id, P), maps:find(local_port, P)} of
        {inbound, error, {ok, _}} ->
            case generation_listener(P, #{}) of
                {ok, ListenerId, Expected} ->
                    listener_endpoint_valid(P, C, ListenerId, Expected);
                {error, _} ->
                    false
            end;
        {_, error, _} ->
            true;
        {_, {ok, ListenerId}, _} ->
            Endpoint = maps:get(listener_endpoint, C, #{}),
            listener_endpoint_valid(P, C, ListenerId, Endpoint)
    end.

listener_endpoint_valid(P, C, ListenerId, Endpoint) ->
    Addresses = maps:get(addresses, Endpoint, []),
    maps:get(listener_id, C, undefined) =:= ListenerId andalso
        maps:get(listener_endpoint, C, undefined) =:= Endpoint andalso
        maps:get(transport, Endpoint, undefined) =:= maps:get(transport, P, tcp) andalso
        maps:get(bind_device, P, undefined) =:= maps:get(device, Endpoint, undefined) andalso
        maps:get(local_port, C, undefined) =:= maps:get(port, Endpoint, undefined) andalso
        maps:get(bound_device, C, undefined) =:= maps:get(device, Endpoint, undefined) andalso
        case maps:get(transport, P, tcp) of
            sctp ->
                case maps:get(local_addresses, C, []) of
                    [_ | _] = Observed -> local_addresses_match(Addresses, Observed);
                    _ -> false
                end;
            tcp ->
                local_addresses_match(Addresses, [maps:get(local_address, C, undefined)])
        end.
local_addresses_match(Configured, Observed) ->
    lists:all(
        fun(Address) ->
            lists:any(fun(Expected) -> local_address_match(Expected, Address) end, Configured)
        end,
        Observed
    ).
local_address_match({0, 0, 0, 0}, Address) when is_tuple(Address), tuple_size(Address) =:= 4 ->
    true;
local_address_match({0, 0, 0, 0, 0, 0, 0, 0}, Address) when
    is_tuple(Address), tuple_size(Address) =:= 8
->
    true;
local_address_match(Address, Address) ->
    true;
local_address_match(_, _) ->
    false.
wildcard({0, 0, 0, 0}) -> true;
wildcard({0, 0, 0, 0, 0, 0, 0, 0}) -> true;
wildcard(_) -> false.
known_address(P, #{transport := sctp, remote_addresses := Rs}) ->
    lists:any(fun(A) -> lists:member(A, maps:get(addresses, P, [])) end, Rs);
known_address(P, #{remote_address := Remote}) ->
    maps:get(address, P) =:= Remote.
sctp_address_peers(Peers, #{transport := sctp} = C) ->
    [
        P
     || #{direction := inbound} = P <- Peers,
        maps:get(transport, P, tcp) =:= sctp,
        local_addresses_match(maps:get(local_addresses, P), maps:get(local_addresses, C)),
        listener_binding_valid(P, C)
    ];
sctp_address_peers(_, _) ->
    [].
sctp_offending_remote_addresses(Peers, #{transport := sctp, remote_addresses := Remotes}) ->
    Configured = lists:usort(lists:append([maps:get(addresses, P) || P <- Peers])),
    [Address || Address <- Remotes, not lists:member(Address, Configured)];
sctp_offending_remote_addresses(_, _) ->
    [].
reserve(P, Owner, Tcp, C, #{reservations := Rs} = S) ->
    Id = maps:get(id, P),
    case maps:find(Id, Rs) of
        {ok, #{owner := Owner}} ->
            {reply, ok, S};
        {ok, #{owner := Other, tcp := OtherTcp}} ->
            case is_process_alive(Other) orelse is_process_alive(OtherTcp) of
                true ->
                    {reply, Result, Rejected} = reject(
                        discard,
                        duplicate_connection,
                        maps:get(peer_origin_host, C),
                        maps:get(peer_origin_realm, C),
                        peer_context(C, P),
                        S
                    ),
                    {reply, Result, condition_observe(peer_context(C, P), duplicate, Rejected)};
                false ->
                    reserve(P, Owner, Tcp, C, S#{reservations => maps:remove(Id, Rs)})
            end;
        error ->
            Accepted = (peer_context(C, P))#{
                identity_source => cer,
                admission_accepted => true,
                peer_origin_host => maps:get(peer_origin_host, C),
                peer_origin_realm => maps:get(peer_origin_realm, C)
            },
            save(maps:get(table, S), maybe_report_sctp_up(Accepted)),
            {reply, ok, S#{reservations => Rs#{Id => #{owner => Owner, tcp => Tcp}}}}
    end.

set_route_usability(T, PeerId, Usable) ->
    lists:foreach(
        fun
            ({{route, Realm}, #{peer_ids := PeerIds, peer_states := States} = Route}) ->
                case lists:member(PeerId, PeerIds) of
                    true ->
                        UpdatedStates = States#{PeerId => Usable},
                        IsUsable = lists:any(
                            fun({_Id, State}) -> State end,
                            maps:to_list(UpdatedStates)
                        ),
                        true = ets:insert(
                            T,
                            {{route, Realm}, Route#{
                                peer_states => UpdatedStates, usable => IsUsable
                            }}
                        );
                    false ->
                        ok
                end;
            (_) ->
                ok
        end,
        ets:tab2list(T)
    ).

emit_unreachable_routes(C, S, At) ->
    T = maps:get(table, S),
    PeerId = maps:get(peer_id, C, undefined),
    lists:foreach(
        fun
            (
                {
                    {route, Realm},
                    #{peer_ids := PeerIds, peer_states := States, usable := true} = Route
                }
            ) ->
                case lists:member(PeerId, PeerIds) of
                    true ->
                        UpdatedStates = States#{PeerId => false},
                        IsUsable = lists:any(
                            fun({_Id, State}) -> State end,
                            maps:to_list(UpdatedStates)
                        ),
                        true = ets:insert(
                            T,
                            {{route, Realm}, Route#{
                                peer_states => UpdatedStates, usable => IsUsable
                            }}
                        ),
                        case IsUsable of
                            true ->
                                ok;
                            false ->
                                DisplayRealm = maps:get(realm, Route, Realm),
                                necto_core_log:emit(
                                    <<"diameter.realm.unreachable">>,
                                    C#{
                                        destination_realm => DisplayRealm,
                                        realms_without_route => [DisplayRealm],
                                        uptime_ms => max(
                                            0, At - maps:get(up_at, C, maps:get(started, C, At))
                                        )
                                    }
                                )
                        end;
                    false ->
                        ok
                end;
            (_) ->
                ok
        end,
        ets:tab2list(T)
    ).

configured_realm_routes(Routes) ->
    Grouped = lists:foldl(
        fun(#{realm := Realm} = Route, Acc) ->
            Key = opendsc_config:identity_realm(Realm),
            PeerIds = lists:usort(route_peer_ids(Route)),
            Existing = maps:get(Key, Acc, #{
                record_version => 1,
                realm => Realm,
                peer_ids => [],
                peer_states => #{},
                usable => false
            }),
            AllIds = lists:usort(maps:get(peer_ids, Existing) ++ PeerIds),
            States = maps:merge(
                maps:from_list([{Id, false} || Id <- AllIds]),
                maps:get(peer_states, Existing)
            ),
            Acc#{Key => Existing#{peer_ids => AllIds, peer_states => States}}
        end,
        #{},
        Routes
    ),
    maps:to_list(Grouped).

route_peer_ids(#{peers := Peers}) ->
    [maps:get(peer_id, Peer) || Peer <- Peers];
route_peer_ids(#{peer_id := PeerId}) ->
    [PeerId].

reject(Result, Reason, H, R, C, S) ->
    {Role, Source} =
        case maps:get(type, C, accept) of
            connect -> {initiator, cea};
            accept -> {responder, cer}
        end,
    Context =
        case maps:get(transport, C, undefined) of
            sctp -> sctp_log_fields(C);
            _ -> C
        end,
    necto_core_log:emit(
        <<"diameter.peer.admission_rejected">>,
        (unadmitted_log_context(Context))#{
            reason => Reason,
            peer_origin_host => H,
            peer_origin_realm => R,
            identity_source => Source,
            role => Role
        }
    ),
    report_rejected_sctp(C, S),
    {reply, Result, S}.

report_rejected_sctp(#{type := accept, owner := Owner}, S) ->
    T = maps:get(table, S),
    case lookup(T, {owner, Owner}) of
        #{transport := sctp, sctp_up_reported := false} = Existing ->
            necto_core_log:emit(
                <<"diameter.sctp.association_up">>,
                sctp_log_fields(unadmitted_association_context(Existing))
            ),
            save(T, Existing#{sctp_up_reported => true});
        _ ->
            ok
    end;
report_rejected_sctp(_, _) ->
    ok.

%% An accepted connection inherits its endpoint generation's peer_id for
%% revision gating. Until a configured peer is matched, that is an endpoint
%% assignment, not an observed identity, so diagnostics must not report it.
unadmitted_log_context(#{type := accept} = C) when not is_map_key(configured_origin_host, C) ->
    maps:without([peer_id], C);
unadmitted_log_context(C) ->
    C.

save(T, #{owner := Owner, tcp := Tcp} = C) ->
    true = ets:insert(T, [{{owner, Owner}, C}, {{tcp, Tcp}, C}]),
    ok.
-spec peer_identity_context(opendsc_config:peer()) -> identifier_context().
peer_identity_context(P) ->
    #{
        peer_id => maps:get(id, P),
        peer_origin_host => maps:get(origin_host, P),
        peer_origin_realm => maps:get(origin_realm, P),
        configured_origin_host => maps:get(origin_host, P),
        configured_origin_realm => maps:get(origin_realm, P)
    }.

-spec peer_context
    (map(), opendsc_config:peer()) -> map();
    (map(), term()) -> map().
peer_context(C, P) when is_map(P) ->
    Known = maps:merge(
        #{
            remote_address => maps:get(address, P),
            remote_port => maps:get(port, P, null),
            local_address => maps:get(local_address, P, null),
            bound_device => maps:get(bind_device, P, null)
        },
        C
    ),
    maps:merge(
        Known,
        (peer_identity_context(P))#{identity_source => configuration}
    );
peer_context(C, _) ->
    C.

log_connect_failure(#{type := connect, connect_error := R, peer := P} = C) ->
    necto_core_log:emit(<<"diameter.peer.connect_failed">>, (peer_context(C, P))#{reason => R});
log_connect_failure(_) ->
    ok.
capability_failure(Reason, C, S) ->
    case capability_failure_kind(Reason) of
        {timeout, Direction} ->
            capability_timeout(Direction, C, S);
        rejected ->
            case maps:get(peer_id, C, undefined) of
                undefined ->
                    necto_core_log:emit(<<"diameter.integration.error">>, #{
                        reason => unattributed_capabilities_failure
                    }),
                    S;
                _PeerId ->
                    condition_observe(C, capabilities_failed, S)
            end;
        none ->
            S
    end.

capability_failure_kind({shutdown, Reason}) ->
    capability_failure_kind(Reason);
capability_failure_kind({Direction, timeout}) when
    Direction =:= 'CER'; Direction =:= 'CEA'
->
    {timeout, Direction};
capability_failure_kind({'CER', timeout}) ->
    {timeout, 'CER'};
capability_failure_kind({'CEA', timeout}) ->
    {timeout, 'CEA'};
capability_failure_kind({'CER', _, _, _}) ->
    rejected;
capability_failure_kind({'CER', _, {_, _}}) ->
    rejected;
capability_failure_kind({'CEA', _, _, _}) ->
    rejected;
capability_failure_kind({'CEA', _, _}) ->
    rejected;
capability_failure_kind(_) ->
    none.

capability_timeout(Direction, C, S) ->
    ConnectionDirection =
        case Direction of
            'CER' -> inbound;
            'CEA' -> outbound
        end,
    necto_core_log:emit(
        <<"diameter.peer.capx_timeout">>,
        (unadmitted_log_context(C))#{
            reason => capabilities_timeout,
            direction => ConnectionDirection,
            deadline_ms => connection_timer(C, capx_timeout_ms, S, 5000)
        }
    ),
    case maps:get(peer_id, C, undefined) of
        undefined -> S;
        _PeerId -> condition_observe(C, capabilities_failed, S)
    end.

connection_timer(C, Name, S, Default) ->
    Values =
        case maps:get(peer, C, undefined) of
            #{diameter_timer_values := TimerValues} when is_map(TimerValues) -> TimerValues;
            _ -> #{}
        end,
    maps:get(Name, Values, maps:get(Name, maps:get(config, S), Default)).

condition_init(Config, Peers, State) ->
    case os:type() of
        {unix, linux} ->
            Defaults = #{
                alarm_startup_grace_ms => 60000,
                alarm_raise_debounce_ms => 30000,
                alarm_clear_debounce_ms => 30000,
                alarm_duplicate_quiet_ms => 300000
            },
            ConditionConfig = maps:merge(Defaults, maps:with(maps:keys(Defaults), Config)),
            Conditions = necto_alarm_conditions:new(
                ConditionConfig,
                [maps:get(id, Peer) || Peer <- Peers],
                maps:get(routes, Config, []),
                erlang:monotonic_time(millisecond)
            ),
            self() ! configuration_published,
            self() ! sync_local_pressure,
            condition_schedule(State#{conditions => Conditions});
        _ ->
            State
    end.

condition_sync(#{conditions := undefined} = State) ->
    State;
condition_sync(#{condition_version := Current} = State) ->
    case opendsc_config:published_snapshot() of
        {ok, #{version := Current}} ->
            State;
        {ok, #{
            version := Version,
            peer_revisions := Revisions,
            operational := #{routes := Routes}
        }} ->
            Owners = [
                C
             || {{owner, _}, C} <- ets:tab2list(maps:get(table, State))
            ],
            PeerStates = maps:map(
                fun(Id, Revision) ->
                    {Revision,
                        lists:any(
                            fun(C) -> condition_owner_up(C, Id, Revision, State) end,
                            Owners
                        )}
                end,
                Revisions
            ),
            {Conditions, Actions} = necto_alarm_conditions:reconfigure(
                PeerStates, Routes, erlang:monotonic_time(millisecond), maps:get(conditions, State)
            ),
            condition_actions(
                State#{
                    conditions => Conditions,
                    condition_version => Version,
                    condition_revisions => Revisions
                },
                Actions
            );
        {error, not_ready} ->
            State
    end.

condition_owner_up(
    #{
        peer_id := Id,
        admission_accepted := true,
        admitted := true,
        condition_up := true,
        owner := Owner,
        tcp := Tcp
    } = C,
    Id,
    Revision,
    State
) ->
    maps:get(peer_revision, C, undefined) =:= Revision andalso
        is_process_alive(Owner) andalso is_process_alive(Tcp) andalso
        not maps:get(tcp_terminated, C, false) andalso
        not generation_retiring(C, State);
condition_owner_up(_, _, _, _) ->
    false.

condition_observe(_, _, #{conditions := undefined} = State) ->
    State;
condition_observe(#{peer_id := Id} = C, Observation, State) when is_binary(Id) ->
    Synced = condition_sync(State),
    Eligible =
        condition_owner_current(C, Synced) andalso
            condition_observation_eligible(C, Observation, Synced),
    case Eligible of
        false ->
            condition_schedule(Synced);
        true ->
            case
                necto_alarm_conditions:observe(
                    {peer, Id},
                    Observation,
                    erlang:monotonic_time(millisecond),
                    maps:get(conditions, Synced)
                )
            of
                {error, Reason} ->
                    necto_core_log:emit(<<"diameter.integration.error">>, #{
                        reason => alarm_condition_invalid,
                        reason_detail => Reason
                    }),
                    condition_schedule(Synced);
                {NextConditions, Actions} ->
                    condition_schedule(
                        condition_actions(Synced#{conditions => NextConditions}, Actions)
                    )
            end
    end;
condition_observe(_, _, State) ->
    State.

condition_owner_current(_, #{condition_version := undefined}) ->
    true;
condition_owner_current(#{peer_id := Id, peer_revision := Revision} = C, State) ->
    case maps:find(Id, maps:get(condition_revisions, State)) of
        {ok, Revision} -> not generation_retiring(C, State);
        _ -> false
    end;
condition_owner_current(_, _) ->
    false.

condition_observation_eligible(C, Observation, _) when
    Observation =:= up; Observation =:= capabilities_ok
->
    maps:get(admission_accepted, C, false);
condition_observation_eligible(#{peer_id := Id, owner := Owner} = C, down, State) ->
    Revision = maps:get(peer_revision, C, undefined),
    not lists:any(
        fun
            ({{owner, Other}, Candidate}) when Other =/= Owner ->
                condition_owner_up(Candidate, Id, Revision, State);
            (_) ->
                false
        end,
        ets:tab2list(maps:get(table, State))
    );
condition_observation_eligible(_, _, _) ->
    true.

condition_actions(State, []) ->
    condition_flush(State);
condition_actions(#{condition_pending := Pending} = State, Actions) ->
    Next = lists:foldl(
        fun
            ({raise, Type, Object, _} = Action, Acc) ->
                Acc#{{Type, Object} => #{action => Action, reported => false}};
            ({clear, Type, Object} = Action, Acc) ->
                Acc#{{Type, Object} => #{action => Action, reported => false}}
        end,
        Pending,
        Actions
    ),
    condition_flush(State#{condition_pending => Next}).

condition_flush(#{condition_pending := Pending, condition_version := Version} = State) ->
    Remaining = maps:fold(
        fun(Key, #{action := Action, reported := Reported} = Entry, Acc) ->
            case condition_submit(Version, Action) of
                ok ->
                    Acc;
                {error, stale_configuration} ->
                    Acc#{Key => Entry};
                {error, _} = Error ->
                    case Reported of
                        true ->
                            ok;
                        false ->
                            necto_core_log:emit(<<"diameter.integration.error">>, #{
                                reason => alarm_condition_delivery_failed,
                                reason_detail => Error
                            })
                    end,
                    Acc#{Key => Entry#{reported => true}}
            end
        end,
        #{},
        Pending
    ),
    State#{condition_pending => Remaining}.

condition_submit(undefined, {raise, Type, Object, Severity}) ->
    necto_alarm:raise(Type, Object, Severity, #{});
condition_submit(undefined, {clear, Type, Object}) ->
    necto_alarm:clear(Type, Object);
condition_submit(Version, Action) ->
    case necto_alarm:condition(Version, Action) of
        {error, not_found} when element(1, Action) =:= clear -> ok;
        Result -> Result
    end.

condition_schedule_if_enabled(#{conditions := undefined} = State) ->
    State;
condition_schedule_if_enabled(State) ->
    condition_schedule(State).

condition_schedule(#{conditions := Conditions, condition_pending := Pending} = State0) ->
    State = condition_track_store(State0),
    cancel_condition_timer(maps:get(condition_timer, State, undefined)),
    Now = erlang:monotonic_time(millisecond),
    Retry =
        case map_size(Pending) > 0 orelse maps:get(condition_store_monitor, State) =:= undefined of
            true -> Now + 1000;
            false -> infinity
        end,
    Deadline = min(necto_alarm_conditions:next_deadline(Conditions), Retry),
    Timer =
        case Deadline of
            infinity -> undefined;
            _ -> erlang:start_timer(max(0, Deadline - Now), self(), alarm_condition_tick)
        end,
    State#{condition_timer => Timer}.

condition_track_store(#{condition_store_monitor := undefined} = State) ->
    case whereis(necto_alarm_store) of
        undefined -> State;
        Pid -> State#{condition_store_monitor => erlang:monitor(process, Pid)}
    end;
condition_track_store(State) ->
    State.

cancel_condition_timer(Ref) when is_reference(Ref) ->
    _ = erlang:cancel_timer(Ref),
    ok;
cancel_condition_timer(_) ->
    ok.

schedule_retry(#{type := connect} = C, #{stopping := false, config := Config}) ->
    TwRecovery =
        (maps:get(admitted, C, false) orelse maps:get(recovery, C, false)) andalso
            not maps:get(incoming_dpr, C, false) andalso
            not maps:is_key(outgoing_dpr, C),
    {Kind, Timing, Min, Max} =
        case TwRecovery of
            true ->
                Tw = maps:get(tw_ms, Config, 30000),
                {tw, bounded, Tw - 2000, Tw + 2000};
            false ->
                Tc = maps:get(tc_ms, Config, 30000),
                case Tc >= 1000 of
                    true -> {tc, exact, Tc, Tc};
                    false -> {tc, bounded, Tc, 1000}
                end
        end,
    necto_core_log:emit(
        <<"diameter.peer.reconnect_scheduled">>,
        C#{
            timer_kind => Kind,
            timing_kind => Timing,
            delay_min_ms => Min,
            delay_max_ms => Max,
            scheduling_anchor => null,
            observed_at_ms => erlang:monotonic_time(millisecond)
        }
    );
schedule_retry(_, _) ->
    ok.
