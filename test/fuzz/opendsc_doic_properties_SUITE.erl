-module(opendsc_doic_properties_SUITE).

-include_lib("stdlib/include/assert.hrl").

-export([all/0, suite/0, loss_and_overlap/1, recovery/1, candidate_exclusion/1]).

suite() -> [{timetrap, {seconds, 120}}].
all() -> [loss_and_overlap, recovery, candidate_exclusion].

loss_and_overlap(_) ->
    Generator = proper_types:tuple([
        proper_types:integer(0, 100),
        proper_types:integer(0, 100),
        proper_types:integer(0, 9999),
        proper_types:integer(0, 9999)
    ]),
    Property = proper:forall(Generator, fun({HostPercent, PeerPercent, HostDraw, PeerDraw}) ->
        Host = #{active => true, reduction => HostPercent, recovery => undefined},
        Peer = #{active => true, reduction => PeerPercent, recovery => undefined},
        Prior = HostPercent * 100,
        Target = PeerPercent * 100,
        PeerCount =
            case Target > Prior of
                true ->
                    Numerator = (Target - Prior) * 10000,
                    Denominator = 10000 - Prior,
                    (Numerator + Denominator - 1) div Denominator;
                false ->
                    0
            end,
        Expected =
            if
                HostDraw < Prior -> host;
                PeerDraw < PeerCount -> peer;
                true -> none
            end,
        necto_diameter_doic:route_treatment(Host, Peer, 0, {HostDraw, PeerDraw}) =:= {ok, Expected}
    end),
    ?assertEqual(true, proper:quickcheck(Property, [{numtests, 5000}])).

recovery(_) ->
    Generator = proper_types:tuple([
        proper_types:integer(0, 60000),
        proper_types:integer(0, 9999)
    ]),
    Property = proper:forall(Generator, fun({Elapsed, Draw}) ->
        Recovery = #{active => false, recovery => #{expiry => -1000, deadline => 29000}},
        Expected =
            case necto_diameter_doic:recovery_selected(Elapsed, Draw) of
                true -> host;
                false -> none
            end,
        necto_diameter_doic:route_treatment(Recovery, not_found, Elapsed - 1000, {Draw, 0}) =:=
            {ok, Expected}
    end),
    ?assertEqual(true, proper:quickcheck(Property, [{numtests, 5000}])).

candidate_exclusion(_) ->
    Candidate = proper_types:tuple([
        proper_types:boolean(),
        proper_types:integer(0, 100)
    ]),
    Generator = proper_types:tuple([
        proper_types:list(Candidate),
        proper_types:integer(0, 9999)
    ]),
    Property = proper:forall(Generator, fun({Cases, Draw}) ->
        Indexed = lists:zip(lists:seq(1, length(Cases)), Cases),
        Candidates = [
            begin
                Id = integer_to_binary(Index),
                Condition = #{
                    host => #{active => true, reduction => Percent, recovery => undefined},
                    realm => not_found,
                    peer => not_found
                },
                Result =
                    case Authorized of
                        true -> {ok, Condition};
                        false -> {error, unauthorized}
                    end,
                {self(), Id, Result}
            end
         || {Index, {Authorized, Percent}} <- Indexed
        ],
        {ok, Partition} = necto_diameter_doic:filter_candidates(
            #{sampled_at => 0, candidates => Candidates}, {Draw, 0, 0}
        ),
        ExpectedEligible = [
            {self(), integer_to_binary(Index)}
         || {Index, {true, Percent}} <- Indexed, Draw >= Percent * 100
        ],
        ExpectedDenied = [
            {self(), integer_to_binary(Index)}
         || {Index, {false, _}} <- Indexed
        ],
        ExpectedAbated = [
            {self(), integer_to_binary(Index), [host]}
         || {Index, {true, Percent}} <- Indexed, Draw < Percent * 100
        ],
        maps:get(eligible, Partition) =:= ExpectedEligible andalso
            maps:get(denied, Partition) =:= ExpectedDenied andalso
            maps:get(abated, Partition) =:= ExpectedAbated
    end),
    ?assertEqual(true, proper:quickcheck(Property, [{numtests, 2000}])).
