-module(necto_diameter_capture_sh).
-moduledoc """
Classify Sh capture AVPs using their wire identity and enclosing grammar.

Unknown and unclassified AVPs fail closed.

## Configuration

This module reads no configuration.
""".

-export([classify/6]).

-doc "Classify a Sh AVP only when its enclosing dictionary grammar permits it. Introduced in 0.1.0.".
-spec classify(module(), atom(), non_neg_integer(), non_neg_integer() | undefined, atom(), atom()) ->
    public | subscriber_id | profile | authentication | unclassified.
classify(Dictionary, Parent, Code, Vendor, Name, Type) ->
    case allowed(Dictionary, Parent, Name) of
        true -> sensitivity(Dictionary, Parent, Code, Vendor, Name, Type);
        false -> unclassified
    end.

allowed(_Dictionary, 'Failed-AVP', _Name) ->
    true;
allowed(_Dictionary, 'answer-message', Name) ->
    diameter_gen_base_rfc6733:avp_arity('answer-message', Name) =/= 0;
allowed(Dictionary, Parent, Name) ->
    Dictionary:avp_arity(Parent, Name) =/= 0.

sensitivity(_, _, 700, 10415, 'User-Identity', 'Grouped') ->
    public;
sensitivity(_, _, 701, 10415, 'MSISDN', 'OctetString') ->
    subscriber_id;
sensitivity(_, _, 702, 10415, 'User-Data', 'OctetString') ->
    profile;
sensitivity(_, _, 3111, 10415, 'External-Identifier', 'UTF8String') ->
    subscriber_id;
sensitivity(_, _, 703, 10415, 'Data-Reference', 'Enumerated') ->
    public;
sensitivity(_, _, 704, 10415, 'Service-Indication', 'OctetString') ->
    profile;
sensitivity(_, _, 705, 10415, 'Subs-Req-Type', 'Enumerated') ->
    public;
sensitivity(_, _, 706, 10415, 'Requested-Domain', 'Enumerated') ->
    public;
sensitivity(_, _, 707, 10415, 'Current-Location', 'Enumerated') ->
    public;
sensitivity(_, _, 708, 10415, 'Identity-Set', 'Enumerated') ->
    public;
sensitivity(_, _, 709, 10415, 'Expiry-Time', 'Time') ->
    public;
sensitivity(_, _, 710, 10415, 'Send-Data-Indication', 'Enumerated') ->
    public;
sensitivity(_, _, 711, 10415, 'DSAI-Tag', 'OctetString') ->
    profile;
sensitivity(_, _, 712, 10415, 'One-Time-Notification', 'Enumerated') ->
    public;
sensitivity(_, _, 713, 10415, 'Requested-Nodes', 'Unsigned32') ->
    public;
sensitivity(_, _, 714, 10415, 'Serving-Node-Indication', 'Enumerated') ->
    public;
sensitivity(_, _, 715, 10415, 'Repository-Data-ID', 'Grouped') ->
    public;
sensitivity(_, _, 716, 10415, 'Sequence-Number', 'Unsigned32') ->
    public;
sensitivity(_, _, 717, 10415, 'Pre-paging-Supported', 'Enumerated') ->
    public;
sensitivity(_, _, 718, 10415, 'Local-Time-Zone-Indication', 'Enumerated') ->
    public;
sensitivity(_, _, 719, 10415, 'UDR-Flags', 'Unsigned32') ->
    public;
sensitivity(_, _, 720, 10415, 'Call-Reference-Info', 'Grouped') ->
    public;
sensitivity(_, _, 721, 10415, 'Call-Reference-Number', 'OctetString') ->
    profile;
sensitivity(_, _, 722, 10415, 'AS-Number', 'OctetString') ->
    profile;
sensitivity(_, _, 301, undefined, 'DRMP', 'Enumerated') ->
    public;
sensitivity(_, _, 650, undefined, 'Load', 'Grouped') ->
    public;
sensitivity(_, _, 651, undefined, 'Load-Type', 'Enumerated') ->
    public;
sensitivity(_, _, 652, undefined, 'Load-Value', 'Unsigned64') ->
    public;
sensitivity(_, _, 649, undefined, 'SourceID', 'DiameterIdentity') ->
    profile;
sensitivity(_, _, 636, 10415, 'Wildcarded-IMPU', 'UTF8String') ->
    subscriber_id;
sensitivity(Dictionary, Parent, Code, Vendor, Name, Type) ->
    necto_diameter_capture_cx:classify(Dictionary, Parent, Code, Vendor, Name, Type).
