-module(opendsc_doic).
-moduledoc """
Pure helpers for Diameter overload control.

## Configuration

This module reads no configuration.
""".

-include_lib("diameter/include/diameter.hrl").

-export([
    sequence_newer/2,
    received_validity/1,
    loss_selected/2,
    peer_loss_selected/3,
    recovery_selected/2,
    route_treatment/4,
    route_treatments/3,
    filter_candidates/2,
    decode_reports/1,
    decode_capabilities/2,
    request_capabilities/2,
    advertise_request/2,
    encode_local_peer_report/4,
    relay_answer/3,
    strip_answer_message/1
]).

-define(MAX_SEQUENCE, 16#FFFFFFFFFFFFFFFF).
-define(ROLLOVER_WINDOW, (?MAX_SEQUENCE div 100)).

-doc """
Compare received and retained Unsigned64 sequence numbers. RFC 7683
section 5.2.1.3 accepts an increase or rollover from the upper one percent
to the lower one percent. Introduced in 0.1.0.
""".
-spec sequence_newer(0..?MAX_SEQUENCE, 0..?MAX_SEQUENCE) -> boolean().
sequence_newer(Received, Retained) when
    is_integer(Received, 0, ?MAX_SEQUENCE), is_integer(Retained, 0, ?MAX_SEQUENCE)
->
    Received > Retained orelse
        (Retained >= ?MAX_SEQUENCE - ?ROLLOVER_WINDOW andalso
            Received =< ?ROLLOVER_WINDOW).

-doc """
Resolve the received OC-Validity-Duration in seconds, including the default
specified by RFC 7683 section 7.5. Zero remains an explicit withdrawal.
Introduced in 0.1.0.
""".
-spec received_validity(undefined | 0..16#FFFFFFFF) -> 0..86400.
received_validity(undefined) ->
    30;
received_validity(Value) when is_integer(Value, 0, 86400) ->
    Value;
received_validity(Value) when is_integer(Value, 86401, 16#FFFFFFFF) ->
    30.

-doc """
Select loss abatement using a uniform draw in basis points, as specified by
RFC 7683 section 6.1. Introduced in 0.1.0.
""".
-spec loss_selected(0..100, 0..9999) -> boolean().
loss_selected(Percent, Draw) when is_integer(Percent, 0, 100), is_integer(Draw, 0, 9999) ->
    Draw < Percent * 100.

-doc """
Select Peer-Report abatement among requests surviving Host/Realm treatment.
The prior reduction is in basis points. This preserves the larger requested
reduction rather than adding the two percentages (RFC 8581 section 5).
Introduced in 0.1.0.
""".
-spec peer_loss_selected(0..10000, 0..100, 0..9999) -> boolean().
peer_loss_selected(Prior, Percent, Draw) when
    is_integer(Prior, 0, 10000), is_integer(Percent, 0, 100), is_integer(Draw, 0, 9999)
->
    Target = Percent * 100,
    additional_loss_selected(Prior, Target, Draw).

additional_loss_selected(Prior, Target, Draw) ->
    Target > Prior andalso Draw * (10000 - Prior) < (Target - Prior) * 10000.

-doc """
Select recovery abatement using a uniform basis-point draw and milliseconds
since expiry (RFC 7683 section 5.2.2). The allowed share rises linearly from
1% to 100% in 30 seconds.
Introduced in 0.1.0.
""".
-spec recovery_selected(non_neg_integer(), 0..9999) -> boolean().
recovery_selected(Elapsed, Draw) when
    is_integer(Elapsed), Elapsed >= 0, is_integer(Draw, 0, 9999)
->
    Allowed = 100 + (9900 * min(Elapsed, 30000)) div 30000,
    Draw >= Allowed.

-doc """
Choose Host/Realm treatment before Peer treatment, accounting for the prior
share and for an expired 100-percent report's recovery ramp. Conditions are
the registry's transient lookup results or `not_found`; the caller supplies
monotonic milliseconds and independent uniform basis-point draws. See RFC 7683
section 5.2.1.2 and RFC 8581 section 5.
Introduced in 0.1.0.
""".
-spec route_treatment(map() | not_found, map() | not_found, integer(), {0..9999, 0..9999}) ->
    {ok, none | host | peer} | {error, invalid_condition | invalid_draw}.
route_treatment(Host, Peer, Now, {HostDraw, PeerDraw}) when
    is_integer(Now), is_integer(HostDraw, 0, 9999), is_integer(PeerDraw, 0, 9999)
->
    case
        route_treatments(
            #{host => Host, realm => not_found, peer => Peer}, Now, {HostDraw, 0, PeerDraw}
        )
    of
        {ok, []} -> {ok, none};
        {ok, [Scope]} -> {ok, Scope};
        {error, _} = Error -> Error
    end;
route_treatment(_, _, _, _) ->
    {error, invalid_draw}.

condition_reduction(not_found, _) ->
    {ok, 0, lower};
condition_reduction(#{active := true, reduction := Percent, recovery := undefined}, _) when
    is_integer(Percent, 0, 100)
->
    {ok, Percent * 100, lower};
condition_reduction(#{active := false, recovery := undefined}, _) ->
    {ok, 0, lower};
condition_reduction(
    #{active := false, recovery := #{expiry := Expiry, deadline := Deadline}}, Now
) when
    is_integer(Expiry), is_integer(Deadline), Deadline =:= Expiry + 30000, Now >= Expiry
->
    Allowed = 100 + (9900 * min(Now - Expiry, 30000)) div 30000,
    {ok, 10000 - Allowed, upper};
condition_reduction(_, _) ->
    {error, invalid_condition}.

condition_selected(Rate, lower, Draw) -> Draw < Rate;
condition_selected(Rate, upper, Draw) -> Draw >= 10000 - Rate.

-doc """
Evaluate matching Host and Realm conditions before Peer treatment, returning
every selected base scope. Draws are independent uniform basis-point samples.
The Peer treatment accounts for the combined Host/Realm selection probability
without rounding it to a whole basis point (RFC 8581 section 5).
Introduced in 0.1.0.
""".
-spec route_treatments(map(), integer(), {0..9999, 0..9999, 0..9999}) ->
    {ok, [host | realm | peer]} | {error, invalid_condition | invalid_draw}.
route_treatments(
    #{host := Host, realm := Realm, peer := Peer}, Now, {HostDraw, RealmDraw, PeerDraw}
) when
    is_integer(Now),
    is_integer(HostDraw, 0, 9999),
    is_integer(RealmDraw, 0, 9999),
    is_integer(PeerDraw, 0, 9999)
->
    case
        {
            condition_reduction(Host, Now),
            condition_reduction(Realm, Now),
            condition_reduction(Peer, Now)
        }
    of
        {{ok, HostRate, HostDirection}, {ok, RealmRate, RealmDirection}, {ok, PeerRate, _}} ->
            Selected =
                case condition_selected(HostRate, HostDirection, HostDraw) of
                    true -> [host];
                    false -> []
                end ++
                    case condition_selected(RealmRate, RealmDirection, RealmDraw) of
                        true -> [realm];
                        false -> []
                    end,
            case Selected of
                [] ->
                    Prior = (HostRate + RealmRate) * 10000 - HostRate * RealmRate,
                    Target = PeerRate * 10000,
                    Remaining = (10000 - HostRate) * (10000 - RealmRate),
                    case Target > Prior andalso PeerDraw * Remaining < (Target - Prior) * 10000 of
                        true -> {ok, [peer]};
                        false -> {ok, []}
                    end;
                _ ->
                    {ok, Selected}
            end;
        _ ->
            {error, invalid_condition}
    end;
route_treatments(#{host := _, realm := _, peer := _}, _, _) ->
    {error, invalid_draw};
route_treatments(_, _, _) ->
    {error, invalid_condition}.

-doc """
Partition a registry candidate snapshot into eligible, abated and denied
candidates. Each candidate uses the same independent scope draws, so a
second connection to the same overloaded target cannot bypass treatment.
The caller still performs weighted selection and honors the publication
boundary. Introduced in 0.1.0.
""".
-spec filter_candidates(map(), {0..9999, 0..9999, 0..9999}) ->
    {ok, #{eligible := list(), abated := list(), denied := list()}}
    | {error, invalid_candidate | invalid_condition | invalid_draw}.
filter_candidates(
    #{sampled_at := Now, candidates := Candidates}, {HostDraw, RealmDraw, PeerDraw} = Draws
) when
    is_integer(Now),
    is_list(Candidates),
    is_integer(HostDraw, 0, 9999),
    is_integer(RealmDraw, 0, 9999),
    is_integer(PeerDraw, 0, 9999)
->
    filter_candidates(Candidates, Now, Draws, [], [], []);
filter_candidates(#{sampled_at := _, candidates := _}, _) ->
    {error, invalid_draw};
filter_candidates(_, _) ->
    {error, invalid_candidate}.

filter_candidates([], _, _, Eligible, Abated, Denied) ->
    {ok, #{
        eligible => lists:reverse(Eligible),
        abated => lists:reverse(Abated),
        denied => lists:reverse(Denied)
    }};
filter_candidates(
    [{Owner, PeerId, {error, unauthorized}} | Rest], Now, Draws, Eligible, Abated, Denied
) when
    is_pid(Owner), is_binary(PeerId)
->
    filter_candidates(Rest, Now, Draws, Eligible, Abated, [{Owner, PeerId} | Denied]);
filter_candidates(
    [{Owner, PeerId, {ok, Conditions}} | Rest], Now, Draws, Eligible, Abated, Denied
) when
    is_pid(Owner), is_binary(PeerId)
->
    case route_treatments(Conditions, Now, Draws) of
        {ok, []} ->
            filter_candidates(Rest, Now, Draws, [{Owner, PeerId} | Eligible], Abated, Denied);
        {ok, Scopes} ->
            filter_candidates(
                Rest, Now, Draws, Eligible, [{Owner, PeerId, Scopes} | Abated], Denied
            );
        {error, _} = Error ->
            Error
    end;
filter_candidates(_, _, _, _, _, _) ->
    {error, invalid_candidate}.

-doc """
Decode each RFC 7683 or RFC 8581 overload report in an answer independently.
The result contains wire values only: capability negotiation, matching the
transaction and source, and authorization must be checked before applying
any report. Introduced in 0.1.0.
""".
-spec decode_reports(#diameter_packet{}) ->
    {ok, [{ok, map()} | {error, invalid_report}]} | {error, invalid_packet}.
decode_reports(#diameter_packet{
    header = #diameter_header{application_id = Application, is_request = false},
    avps = Avps
}) when is_integer(Application, 0, 16#FFFFFFFF), is_list(Avps) ->
    Reports = [
        decode_report(Entry, Application, Avps)
     || Entry <- Avps, is_report(Entry)
    ],
    {ok, Reports};
decode_reports(_) ->
    {error, invalid_packet}.

is_report([#diameter_avp{code = 623, vendor_id = undefined} | _]) -> true;
is_report(#diameter_avp{code = 623, vendor_id = undefined}) -> true;
is_report(_) -> false.

decode_report([#diameter_avp{} | Children], Application, Avps) ->
    decode_report_children(Children, Application, Avps);
decode_report(#diameter_avp{data = Data}, Application, Avps) when is_binary(Data) ->
    case raw_children(Data, [624, 625, 626, 627, 649]) of
        {ok, Children} -> decode_report_children(Children, Application, Avps);
        error -> {error, invalid_report}
    end;
decode_report(_, _, _) ->
    {error, invalid_report}.

raw_children(Data, KnownCodes) ->
    Children = diameter_codec:collect_avps(<<0:160, Data/binary>>),
    case lists:all(fun(Child) -> valid_raw_child(Child, KnownCodes) end, Children) of
        true -> {ok, Children};
        false -> error
    end.

valid_raw_child(#diameter_avp{data = Data, is_mandatory = false}, _) when is_binary(Data) -> true;
valid_raw_child(#diameter_avp{data = Data, vendor_id = undefined, code = Code}, KnownCodes) when
    is_binary(Data)
->
    lists:member(Code, KnownCodes);
valid_raw_child(_, _) ->
    false.

decode_report_children(Children, Application, Avps) ->
    case
        {
            unsigned(626, 32, Children, required),
            unsigned(624, 64, Children, required),
            unsigned(627, 32, Children, required),
            unsigned(625, 32, Children, optional)
        }
    of
        {{ok, Type}, {ok, Sequence}, {ok, Reduction}, {ok, Validity}} when Reduction =< 100 ->
            case report_target(Type, Children, Avps) of
                {ok, Scope, Target} ->
                    {ok, #{
                        application_id => Application,
                        scope => Scope,
                        target => Target,
                        sequence => Sequence,
                        reduction => Reduction,
                        validity => Validity
                    }};
                error ->
                    {error, invalid_report}
            end;
        _ ->
            {error, invalid_report}
    end.

report_target(0, _, Avps) -> report_identity(host, 264, Avps);
report_target(1, _, Avps) -> report_identity(realm, 296, Avps);
report_target(2, Children, _) -> report_identity(peer, 649, Children);
report_target(_, _, _) -> error.

report_identity(Scope, Code, Avps) ->
    case values(Code, Avps) of
        [Identity] when is_binary(Identity) ->
            case opendsc_config_schema:valid_identity(Identity) of
                true -> {ok, Scope, Identity};
                false -> error
            end;
        _ ->
            error
    end.

unsigned(Code, Bits, Avps, Presence) ->
    case values(Code, Avps) of
        [<<Value:Bits>>] -> {ok, Value};
        [] when Presence =:= optional -> {ok, undefined};
        _ -> error
    end.

values(Code, Avps) ->
    [Data || #diameter_avp{code = C, vendor_id = undefined, data = Data} <- Avps, C =:= Code].

-doc """
Decode an answer's transaction-local capabilities and match Peer-Report
support against the connected peer identity (RFC 7683 section 7.2 and
RFC 8581 section 6.1). This does not authorize or apply reports.
Introduced in 0.1.0.
""".
-spec decode_capabilities(#diameter_packet{}, binary()) ->
    {ok, #{loss := boolean(), peer_report := boolean()}}
    | {error, invalid_packet | invalid_capabilities | missing_capabilities}.
decode_capabilities(
    #diameter_packet{
        header = #diameter_header{is_request = false}, avps = Avps
    },
    Peer
) when is_list(Avps), is_binary(Peer) ->
    case [Entry || Entry <- Avps, is_features(Entry)] of
        [] ->
            {error, missing_capabilities};
        [Entry] ->
            case feature_children(Entry) of
                {ok, _, Children} -> capabilities(Children, Peer);
                error -> {error, invalid_capabilities}
            end;
        _ ->
            {error, invalid_capabilities}
    end;
decode_capabilities(_, _) ->
    {error, invalid_packet}.

is_features([#diameter_avp{code = 621, vendor_id = undefined} | _]) -> true;
is_features(#diameter_avp{code = 621, vendor_id = undefined}) -> true;
is_features(_) -> false.

feature_children([#diameter_avp{} = Head | Children]) ->
    {ok, Head, Children};
feature_children(#diameter_avp{data = Data} = Head) when is_binary(Data) ->
    case raw_children(Data, [622, 648, 649]) of
        {ok, Children} -> {ok, Head, Children};
        error -> error
    end;
feature_children(_) ->
    error.

capabilities(Children, Peer) ->
    case unsigned(622, 64, Children, optional) of
        {ok, undefined} -> capability_vector(1, Children, Peer);
        {ok, 0} -> {error, invalid_capabilities};
        {ok, Vector} -> capability_vector(Vector, Children, Peer);
        error -> {error, invalid_capabilities}
    end.

capability_vector(Vector, Children, Peer) ->
    PeerReport =
        (Vector band 16#10) =/= 0 andalso
            unsigned(648, 64, Children, required) =:= {ok, 1} andalso
            peer_identity_matches(Children, Peer),
    {ok, #{loss => (Vector band 1) =/= 0, peer_report => PeerReport}}.

peer_identity_matches(Children, Peer) ->
    case report_identity(peer, 649, Children) of
        {ok, peer, Source} ->
            opendsc_config_schema:valid_identity(Peer) andalso
                opendsc_routing:identity_key(Source) =:= opendsc_routing:identity_key(Peer);
        error ->
            false
    end.

-doc """
Capture upstream request capabilities before agent rewriting. Peer-Report
support requires the advertised SourceID to match the actual ingress peer
(RFC 8581 section 6.1.2). Introduced in 0.1.0.
""".
-spec request_capabilities(#diameter_packet{}, binary()) ->
    {ok, #{doic := boolean(), loss := boolean(), peer_report := boolean()}}
    | {error, invalid_packet | invalid_capabilities}.
request_capabilities(
    #diameter_packet{
        header = #diameter_header{is_request = true}, avps = Avps
    },
    Peer
) when is_list(Avps), is_binary(Peer) ->
    case [Entry || Entry <- Avps, is_features(Entry)] of
        [] ->
            {ok, #{doic => false, loss => false, peer_report => false}};
        [Entry] ->
            case feature_children(Entry) of
                {ok, _, Children} -> request_feature_children(Children, Peer);
                error -> {error, invalid_capabilities}
            end;
        _ ->
            {error, invalid_capabilities}
    end;
request_capabilities(_, _) ->
    {error, invalid_packet}.

request_feature_children(Children, Peer) ->
    case unsigned(622, 64, Children, optional) of
        {ok, undefined} ->
            request_capability_vector(1, Children, Peer);
        {ok, Vector} when is_integer(Vector), Vector > 0 ->
            request_capability_vector(Vector, Children, Peer);
        _ ->
            {error, invalid_capabilities}
    end.

request_capability_vector(Vector, Children, Peer) ->
    {ok, #{
        doic => true,
        loss => (Vector band 1) =/= 0,
        peer_report => (Vector band 16#10) =/= 0 andalso peer_identity_matches(Children, Peer)
    }}.

-doc """
Advertise loss and Peer-Report support in a raw outbound request, replacing
the upstream SourceID with the local Diameter identity as required by
RFC 8581 section 6.1.1. Preserve unrelated AVPs and feature bits.
Introduced in 0.1.0.
""".
-spec advertise_request([term()], binary()) ->
    {ok, [term()]} | {error, invalid_packet | invalid_identity | invalid_capabilities}.
advertise_request([#diameter_header{is_request = true} | Avps] = Request, Identity) when
    is_binary(Identity)
->
    case opendsc_config_schema:valid_identity(Identity) of
        false -> {error, invalid_identity};
        true -> advertise_features(Request, Avps, Identity)
    end;
advertise_request(_, _) ->
    {error, invalid_packet}.

advertise_features(Request, Avps, Identity) ->
    case [Entry || Entry <- Avps, is_features(Entry)] of
        [] ->
            Group = feature_group(#diameter_avp{code = 621}, [], 1, Identity),
            {ok, Request ++ [Group]};
        [[#diameter_avp{} = Head | Children] = Original] ->
            advertise_feature_children(Request, Original, Head, Children, Identity);
        [#diameter_avp{data = Data} = Head] when is_binary(Data) ->
            case raw_children(Data, [622, 648, 649]) of
                {ok, Children} ->
                    advertise_feature_children(Request, Head, Head, Children, Identity);
                error ->
                    {error, invalid_capabilities}
            end;
        _ ->
            {error, invalid_capabilities}
    end.

advertise_feature_children(Request, Original, Head, Children, Identity) ->
    case {unsigned(622, 64, Children, optional), optional_feature_children(Children)} of
        {{ok, undefined}, true} ->
            replace_features(Request, Original, feature_group(Head, Children, 1, Identity));
        {{ok, Vector}, true} when is_integer(Vector), Vector > 0 ->
            replace_features(Request, Original, feature_group(Head, Children, Vector, Identity));
        _ ->
            {error, invalid_capabilities}
    end.

optional_feature_children(Children) ->
    case {unsigned(648, 64, Children, optional), values(649, Children)} of
        {{ok, Algorithm}, []} when Algorithm =/= 0 -> true;
        {{ok, Algorithm}, [Source]} when Algorithm =/= 0, is_binary(Source) ->
            opendsc_config_schema:valid_identity(Source);
        _ ->
            false
    end.

feature_group(Head, Children, Vector, Identity) ->
    feature_group(Head, Children, Vector, Identity, 16#11).

feature_group(Head, Children, Vector, Identity, Bits) ->
    Other = [
        Entry
     || Entry <- Children,
        not is_local_feature(Entry)
    ],
    Head#diameter_avp{
        type = 'Grouped',
        value = undefined,
        data =
            Other ++
                [
                    #diameter_avp{code = 622, data = <<(Vector bor Bits):64>>},
                    #diameter_avp{code = 648, data = <<1:64>>},
                    #diameter_avp{code = 649, data = Identity}
                ]
    }.

is_local_feature(#diameter_avp{code = Code, vendor_id = undefined}) ->
    Code =:= 622 orelse Code =:= 648 orelse Code =:= 649;
is_local_feature(_) ->
    false.

replace_features(Request, Original, New) ->
    {ok, [
        case Entry of
            Original -> New;
            _ -> Entry
        end
     || Entry <- Request
    ]}.

-doc """
Encode a local Peer overload report or zero-validity withdrawal (RFC 7683
sections 5.2.1 and 7.5; RFC 8581 section 6). The caller must first durably
reserve the supplied sequence and verify the transaction's Peer-Report
capability; this function does not authorize or send the report.
Introduced in 0.1.0.
""".
-spec encode_local_peer_report(term(), term(), term(), term()) ->
    {ok, #diameter_avp{}} | {error, invalid_report}.
encode_local_peer_report(Sequence, Reduction, Validity, Identity) when
    is_integer(Sequence, 0, ?MAX_SEQUENCE),
    is_integer(Reduction, 1, 100),
    is_integer(Validity, 0, 86400),
    is_binary(Identity)
->
    case opendsc_config_schema:valid_identity(Identity) of
        true ->
            {ok, #diameter_avp{
                code = 623,
                type = 'Grouped',
                data = [
                    #diameter_avp{code = 624, data = <<Sequence:64>>},
                    #diameter_avp{code = 625, data = <<Validity:32>>},
                    #diameter_avp{code = 626, data = <<2:32>>},
                    #diameter_avp{code = 627, data = <<Reduction:32>>},
                    #diameter_avp{code = 649, data = Identity}
                ]
            }};
        false ->
            {error, invalid_report}
    end;
encode_local_peer_report(_, _, _, _) ->
    {error, invalid_report}.

-doc """
Remove downstream Peer-Report information from a relayed answer and shape
capabilities for the original upstream transaction. An upstream without DOIC
receives no recognized DOIC AVPs. Reports must be processed before calling
this function (RFC 7683 section 5.1.2 and RFC 8581 section 6.1.2).
Introduced in 0.1.0.
""".
-spec relay_answer(#diameter_packet{}, map(), binary()) ->
    {ok, #diameter_packet{}}
    | {error, invalid_packet | invalid_identity | invalid_capabilities}.
relay_answer(
    #diameter_packet{
        header = #diameter_header{is_request = false} = Header, avps = Avps, errors = Errors
    } = Packet,
    #{doic := false},
    _
) when is_list(Avps), is_list(Errors) ->
    relay_result(Packet, Header, [A || A <- Avps, not recognized_doic(A)], Errors);
relay_answer(
    #diameter_packet{
        header = #diameter_header{is_request = false, application_id = Application} = Header,
        avps = Avps,
        errors = Errors
    } = Packet,
    #{doic := true, peer_report := Peer},
    Identity
) when
    is_list(Avps),
    is_list(Errors),
    is_boolean(Peer),
    is_binary(Identity),
    is_integer(Application, 0, 16#FFFFFFFF)
->
    Kept = [
        A
     || A <- Avps,
        not remove_downstream_report(A, Application, Avps),
        not is_extension_avp(A)
    ],
    case upstream_features(Header, Kept, Peer, Identity) of
        {ok, [_ | Rewritten]} -> relay_result(Packet, Header, Rewritten, Errors);
        {error, _} = Error -> Error
    end;
relay_answer(_, _, _) ->
    {error, invalid_packet}.

relay_result(Packet, Header, Avps, Errors) ->
    CleanErrors = [E || E <- Errors, not doic_error(E)],
    {ok, Packet#diameter_packet{
        header = Header,
        avps = Avps,
        msg = undefined,
        bin = undefined,
        errors = CleanErrors
    }}.

doic_error({_, Avp}) -> recognized_doic(Avp);
doic_error(_) -> false.

-doc """
Remove recognized DOIC fields from a locally generated map-format answer
for an upstream that did not advertise support (RFC 7683 section 5.1.2).
Vendor-specific and unrelated AVPs are preserved. Introduced in 0.1.0.
""".
-spec strip_answer_message(opendsc_backend:message()) -> opendsc_backend:message().
strip_answer_message([Name | Fields]) when is_atom(Name), is_map(Fields) ->
    Clean = maps:without(
        [
            'OC-Supported-Features',
            'OC-Feature-Vector',
            'OC-OLR',
            'OC-Sequence-Number',
            'OC-Validity-Duration',
            'OC-Report-Type',
            'OC-Reduction-Percentage',
            'OC-Peer-Algo',
            'SourceID'
        ],
        Fields
    ),
    case maps:find('AVP', Clean) of
        {ok, Avps} when is_list(Avps) ->
            [Name | Clean#{'AVP' => [Avp || Avp <- Avps, not recognized_doic(Avp)]}];
        error ->
            [Name | Clean]
    end.

recognized_doic([#diameter_avp{} = Head | _]) ->
    recognized_doic(Head);
recognized_doic(#diameter_avp{code = Code, vendor_id = undefined}) ->
    (Code >= 621 andalso Code =< 627) orelse Code =:= 648 orelse Code =:= 649;
recognized_doic(_) ->
    false.

is_extension_avp(#diameter_avp{code = Code, vendor_id = undefined}) ->
    Code =:= 648 orelse Code =:= 649;
is_extension_avp(_) ->
    false.

remove_downstream_report(
    [#diameter_avp{code = 623, vendor_id = undefined} | _] = Report,
    Application,
    Avps
) ->
    remove_decoded_report(Report, Application, Avps);
remove_downstream_report(
    #diameter_avp{code = 623, vendor_id = undefined} = Report, Application, Avps
) ->
    remove_decoded_report(Report, Application, Avps);
remove_downstream_report(_, _, _) ->
    false.

remove_decoded_report(Report, Application, Avps) ->
    case decode_report(Report, Application, Avps) of
        {ok, #{scope := Scope}} when Scope =:= host; Scope =:= realm -> false;
        _ -> true
    end.

upstream_features(Header, Avps, true, Identity) ->
    case opendsc_config_schema:valid_identity(Identity) of
        true -> peer_answer_features(Header, Avps, Identity);
        false -> {error, invalid_identity}
    end;
upstream_features(Header, Avps, false, _) ->
    case [Entry || Entry <- Avps, is_features(Entry)] of
        [] ->
            {ok, [Header | Avps]};
        [Original] ->
            case feature_children(Original) of
                {ok, Head, Children} ->
                    base_answer_features([Header | Avps], Original, Head, Children);
                error ->
                    {error, invalid_capabilities}
            end;
        _ ->
            {error, invalid_capabilities}
    end.

base_answer_features(Request, Original, Head, Children) ->
    case unsigned(622, 64, Children, optional) of
        {ok, undefined} ->
            base_features(Request, Original, Head, Children, 1);
        {ok, Vector} when is_integer(Vector), (Vector band 16#FFFFFFFFFFFFFFEF) > 0 ->
            base_features(Request, Original, Head, Children, Vector band 16#FFFFFFFFFFFFFFEF);
        _ ->
            {error, invalid_capabilities}
    end.

peer_answer_features(Header, Avps, Identity) ->
    Request = [Header | Avps],
    case [Entry || Entry <- Avps, is_features(Entry)] of
        [] ->
            {ok, Request ++ [feature_group(#diameter_avp{code = 621}, [], 1, Identity, 16#10)]};
        [Original] ->
            case feature_children(Original) of
                {ok, Head, Children} ->
                    peer_answer_feature_children(Request, Original, Head, Children, Identity);
                error ->
                    {error, invalid_capabilities}
            end;
        _ ->
            {error, invalid_capabilities}
    end.

peer_answer_feature_children(Request, Original, Head, Children, Identity) ->
    case {unsigned(622, 64, Children, optional), optional_feature_children(Children)} of
        {{ok, undefined}, true} ->
            replace_features(Request, Original, feature_group(Head, Children, 1, Identity, 16#10));
        {{ok, Vector}, true} when is_integer(Vector), Vector > 0 ->
            replace_features(
                Request, Original, feature_group(Head, Children, Vector, Identity, 16#10)
            );
        _ ->
            {error, invalid_capabilities}
    end.

base_features(Request, Original, Head, Children, Vector) ->
    Other = [Entry || Entry <- Children, not is_local_feature(Entry)],
    Group = Head#diameter_avp{
        type = 'Grouped',
        value = undefined,
        data = Other ++ [#diameter_avp{code = 622, data = <<Vector:64>>}]
    },
    replace_features(Request, Original, Group).
