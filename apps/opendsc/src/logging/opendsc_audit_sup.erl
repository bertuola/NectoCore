-module(opendsc_audit_sup).
-moduledoc """
Dormant supervision boundary for the core-owned management audit service.

Starting this supervisor performs no journal I/O and enables no listener.
Trusted management startup explicitly activates the fixed native owner only
after its other prerequisites are validated. Owner failure disables admission
until synchronized recovery succeeds; the supervisor never substitutes a
writer or replays effects. On Linux, loss of this supervisor restarts the
coordinated audit and Diameter runtime without restarting the configuration
authority.

## Configuration

This module reads no configuration. Production activation uses only the native
handler's fixed writer and recovery adapter. Test-only constructors use isolated
unregistered owners and are absent from production exports.
Introduced in 0.1.0. F15 addition.
""".
-behaviour(supervisor).
-export([start_link/0, init/1, activate/0, activate_maintenance/1]).
-ifdef(TEST).
-export([start_link_test/0, activate_test/3]).
-endif.

-doc "Start the registered dormant audit supervisor without accessing journal services. Introduced in 0.1.0.".
-spec start_link() -> supervisor:startlink_ret().
start_link() ->
    supervisor:start_link({local, ?MODULE}, ?MODULE, production).

-doc "Create the initially empty native audit supervision boundary. Introduced in 0.1.0.".
-spec init(production | test) -> {ok, {supervisor:sup_flags(), []}}.
init(production) ->
    {ok, {#{strategy => one_for_one, intensity => 0, period => 10}, []}};
init(test) ->
    {ok, {#{strategy => one_for_one, intensity => 3, period => 10}, []}}.

-doc "Activate the fixed synchronized native owner during trusted startup; unavailable transport/recovery fails explicitly and never enables a listener. Introduced in 0.1.0.".
-spec activate() -> {ok, pid()} | {error, audit_failure}.
activate() ->
    activate_owner({opendsc_audit, start_link, []}).

-doc "Activate the fixed native owner using the verified offline maintenance release root. Introduced in 0.1.0.".
-spec activate_maintenance(file:filename_all()) -> {ok, pid()} | {error, audit_failure}.
activate_maintenance(Release) ->
    activate_owner({opendsc_audit, start_link_maintenance, [Release]}).

activate_owner(Start) ->
    case whereis(?MODULE) of
        undefined ->
            {error, audit_failure};
        Sup ->
            try
                case start_owner(Sup, Start) of
                    {ok, Pid} ->
                        case opendsc_audit_handler:install() of
                            ok -> {ok, Pid};
                            {error, _} -> {error, audit_failure}
                        end;
                    {error, _} = Error ->
                        Error
                end
            catch
                exit:{_, {gen_server, call, _}} -> {error, audit_failure}
            end
    end.

-ifdef(TEST).
-doc "Start an isolated dormant supervisor without production registration. Introduced in 0.1.0.".
start_link_test() ->
    supervisor:start_link(?MODULE, test).

-doc "Activate an isolated unregistered owner with a test journal adapter. Introduced in 0.1.0.".
activate_test(Sup, Write, Recover) ->
    start_owner(Sup, {opendsc_audit, start_link_test, [Write, Recover]}).
-endif.

start_owner(Sup, Start) ->
    Child = #{
        id => audit,
        start => Start,
        shutdown => 5000,
        restart => permanent,
        type => worker,
        modules => [opendsc_audit]
    },
    case supervisor:start_child(Sup, Child) of
        {ok, Pid} ->
            {ok, Pid};
        {error, {already_started, Pid}} ->
            case lists:keyfind(audit, 1, supervisor:which_children(Sup)) of
                {audit, Pid, worker, [opendsc_audit]} -> {ok, Pid};
                _ -> {error, audit_failure}
            end;
        {error, _} ->
            {error, audit_failure}
    end.
