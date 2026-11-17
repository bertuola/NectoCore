#!/usr/bin/env escript
%%! +S 2:2 -noshell
-mode(compile).

main([Path, ProbeId]) ->
    true = length(ProbeId) =:= 32,
    true = lists:all(fun hex/1, ProbeId),
    Message = json:encode(#{
        event => <<"audit.transport.probe">>,
        probe_id => list_to_binary(ProbeId)
    }),
    Packet = iolist_to_binary([
        "PRIORITY=5\nSYSLOG_IDENTIFIER=opendsc-audit-proof\n",
        "OPENDSC_AUDIT_PROBE_ID=",
        ProbeId,
        "\nMESSAGE=",
        Message,
        "\n"
    ]),
    {ok, Socket} = socket:open(local, dgram, default),
    try
        ok = socket:sendto(Socket, Packet, #{family => local, path => Path}, [], 1000)
    after
        ok = socket:close(Socket)
    end;
main(_) ->
    io:format(standard_error, "usage: send_probe.escript SOCKET PROBE_ID~n", []),
    halt(2).

hex(Char) ->
    (Char >= $0 andalso Char =< $9) orelse (Char >= $a andalso Char =< $f).
