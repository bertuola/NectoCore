-module(opendsc_runtime_sup).
-moduledoc """
Coordinate the audit and Diameter supervision boundary. An unexpected child
exit terminates this supervisor so its parent restarts the entire subtree and
dependent capture service. Children shut down in reverse order, keeping audit
available while Diameter stops.

## Configuration

This module reads no configuration.
""".
-behaviour(supervisor).
-export([start_link/0, init/1]).

-doc "Start the coordinated runtime supervisor. Introduced in 0.1.0.".
-spec start_link() -> supervisor:startlink_ret().
start_link() ->
    supervisor:start_link(?MODULE, []).

-doc "Start audit before Diameter and restart the subtree on child failure. Introduced in 0.1.0.".
-spec init([]) -> {ok, {supervisor:sup_flags(), [supervisor:child_spec()]}}.
init([]) ->
    Children = [
        #{id => audit, start => {opendsc_audit_sup, start_link, []}, type => supervisor},
        #{id => service, start => {opendsc_service, start_link, []}, shutdown => infinity}
    ],
    {ok, {#{strategy => rest_for_one, intensity => 0, period => 10}, Children}}.
