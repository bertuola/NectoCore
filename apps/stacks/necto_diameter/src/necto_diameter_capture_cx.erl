-module(necto_diameter_capture_cx).
-moduledoc """
Cx capture classification by wire identity and enclosing dictionary grammar.

Unknown and deferred AVPs are not capture allowlist entries. Classification
does not authorize an AVP for protocol forwarding or endpoint processing.

## Configuration

This module reads no configuration.
Introduced in 0.1.0.
""".

-export([classify/6]).

-doc """
Classify a Cx AVP only when its wire identity and enclosing grammar are known.
Introduced in 0.1.0.
""".
-spec classify(module(), atom(), non_neg_integer(), non_neg_integer() | undefined, atom(), atom()) ->
    public | subscriber_id | profile | authentication | unclassified.
classify(Dictionary, Parent, Code, Vendor, Name, Type) ->
    case allowed(Dictionary, Parent, Name) of
        true -> sensitivity(Code, Vendor, Name, Type);
        false -> unclassified
    end.

allowed(_Dictionary, 'Failed-AVP', _Name) ->
    true;
allowed(_Dictionary, 'answer-message', Name) ->
    diameter_gen_base_rfc6733:avp_arity('answer-message', Name) =/= 0;
allowed(Dictionary, Parent, Name) ->
    Dictionary:avp_arity(Parent, Name) =/= 0.

sensitivity(1, undefined, 'User-Name', 'UTF8String') -> subscriber_id;
sensitivity(601, 10415, 'Public-Identity', 'UTF8String') -> subscriber_id;
sensitivity(634, 10415, 'Wildcarded-Public-Identity', 'UTF8String') -> subscriber_id;
sensitivity(612, 10415, 'SIP-Auth-Data-Item', 'Grouped') -> authentication;
sensitivity(635, 10415, 'SIP-Digest-Authenticate', 'Grouped') -> authentication;
sensitivity(279, undefined, 'Failed-AVP', 'Grouped') -> profile;
sensitivity(639, 10415, 'SCSCF-Restoration-Info', 'Grouped') -> profile;
sensitivity(649, 10415, 'Restoration-Info', 'Grouped') -> profile;
sensitivity(642, 10415, 'Subscription-Info', 'Grouped') -> profile;
sensitivity(613, 10415, 'SIP-Item-Number', 'Unsigned32') -> authentication;
sensitivity(608, 10415, 'SIP-Authentication-Scheme', 'UTF8String') -> authentication;
sensitivity(609, 10415, 'SIP-Authenticate', 'OctetString') -> authentication;
sensitivity(610, 10415, 'SIP-Authorization', 'OctetString') -> authentication;
sensitivity(611, 10415, 'SIP-Authentication-Context', 'OctetString') -> authentication;
sensitivity(625, 10415, 'Confidentiality-Key', 'OctetString') -> authentication;
sensitivity(626, 10415, 'Integrity-Key', 'OctetString') -> authentication;
sensitivity(104, undefined, 'Digest-Realm', 'UTF8String') -> authentication;
sensitivity(110, undefined, 'Digest-QoP', 'UTF8String') -> authentication;
sensitivity(111, undefined, 'Digest-Algorithm', 'UTF8String') -> authentication;
sensitivity(121, undefined, 'Digest-HA1', 'UTF8String') -> authentication;
sensitivity(263, undefined, 'Session-Id', 'UTF8String') -> profile;
sensitivity(264, undefined, 'Origin-Host', 'DiameterIdentity') -> profile;
sensitivity(296, undefined, 'Origin-Realm', 'DiameterIdentity') -> profile;
sensitivity(293, undefined, 'Destination-Host', 'DiameterIdentity') -> profile;
sensitivity(283, undefined, 'Destination-Realm', 'DiameterIdentity') -> profile;
sensitivity(282, undefined, 'Route-Record', 'DiameterIdentity') -> profile;
sensitivity(280, undefined, 'Proxy-Host', 'DiameterIdentity') -> profile;
sensitivity(33, undefined, 'Proxy-State', 'OctetString') -> profile;
sensitivity(281, undefined, 'Error-Message', 'UTF8String') -> profile;
sensitivity(294, undefined, 'Error-Reporting-Host', 'DiameterIdentity') -> profile;
sensitivity(8, undefined, 'Framed-IP-Address', 'OctetString') -> profile;
sensitivity(97, undefined, 'Framed-IPv6-Prefix', 'OctetString') -> profile;
sensitivity(96, undefined, 'Framed-Interface-Id', 'Unsigned64') -> profile;
sensitivity(600, 10415, 'Visited-Network-Identifier', 'OctetString') -> profile;
sensitivity(602, 10415, 'Server-Name', 'UTF8String') -> profile;
sensitivity(606, 10415, 'User-Data', 'OctetString') -> profile;
sensitivity(617, 10415, 'Reason-Info', 'UTF8String') -> profile;
sensitivity(619, 10415, 'Primary-Event-Charging-Function-Name', 'DiameterURI') -> profile;
sensitivity(620, 10415, 'Secondary-Event-Charging-Function-Name', 'DiameterURI') -> profile;
sensitivity(621, 10415, 'Primary-Charging-Collection-Function-Name', 'DiameterURI') -> profile;
sensitivity(622, 10415, 'Secondary-Charging-Collection-Function-Name', 'DiameterURI') -> profile;
sensitivity(640, 10415, 'Path', 'OctetString') -> profile;
sensitivity(641, 10415, 'Contact', 'OctetString') -> profile;
sensitivity(643, 10415, 'Call-ID-SIP-Header', 'OctetString') -> profile;
sensitivity(644, 10415, 'From-SIP-Header', 'OctetString') -> profile;
sensitivity(645, 10415, 'To-SIP-Header', 'OctetString') -> profile;
sensitivity(646, 10415, 'Record-Route', 'OctetString') -> profile;
sensitivity(654, 10415, 'Initial-CSeq-Sequence-Number', 'Unsigned32') -> profile;
sensitivity(657, 10415, 'WebRTC-Authentication-Function-Name', 'UTF8String') -> profile;
sensitivity(658, 10415, 'WebRTC-Web-Server-Function-Name', 'UTF8String') -> profile;
sensitivity(260, undefined, 'Vendor-Specific-Application-Id', 'Grouped') -> public;
sensitivity(297, undefined, 'Experimental-Result', 'Grouped') -> public;
sensitivity(284, undefined, 'Proxy-Info', 'Grouped') -> public;
sensitivity(621, undefined, 'OC-Supported-Features', 'Grouped') -> public;
sensitivity(623, undefined, 'OC-OLR', 'Grouped') -> public;
sensitivity(603, 10415, 'Server-Capabilities', 'Grouped') -> public;
sensitivity(615, 10415, 'Deregistration-Reason', 'Grouped') -> public;
sensitivity(618, 10415, 'Charging-Information', 'Grouped') -> public;
sensitivity(628, 10415, 'Supported-Features', 'Grouped') -> public;
sensitivity(631, 10415, 'Supported-Applications', 'Grouped') -> public;
sensitivity(632, 10415, 'Associated-Identities', 'Grouped') -> public;
sensitivity(647, 10415, 'Associated-Registered-Identities', 'Grouped') -> public;
sensitivity(651, 10415, 'Identity-with-Emergency-Registration', 'Grouped') -> public;
sensitivity(656, 10415, 'Allowed-WAF-WWSF-Identities', 'Grouped') -> public;
sensitivity(258, undefined, 'Auth-Application-Id', 'Unsigned32') -> public;
sensitivity(259, undefined, 'Acct-Application-Id', 'Unsigned32') -> public;
sensitivity(266, undefined, 'Vendor-Id', 'Unsigned32') -> public;
sensitivity(268, undefined, 'Result-Code', 'Unsigned32') -> public;
sensitivity(277, undefined, 'Auth-Session-State', 'Enumerated') -> public;
sensitivity(278, undefined, 'Origin-State-Id', 'Unsigned32') -> public;
sensitivity(298, undefined, 'Experimental-Result-Code', 'Unsigned32') -> public;
sensitivity(622, undefined, 'OC-Feature-Vector', 'Unsigned64') -> public;
sensitivity(624, undefined, 'OC-Sequence-Number', 'Unsigned64') -> public;
sensitivity(625, undefined, 'OC-Validity-Duration', 'Unsigned32') -> public;
sensitivity(626, undefined, 'OC-Report-Type', 'Enumerated') -> public;
sensitivity(627, undefined, 'OC-Reduction-Percentage', 'Unsigned32') -> public;
sensitivity(604, 10415, 'Mandatory-Capability', 'Unsigned32') -> public;
sensitivity(605, 10415, 'Optional-Capability', 'Unsigned32') -> public;
sensitivity(607, 10415, 'SIP-Number-Auth-Items', 'Unsigned32') -> public;
sensitivity(614, 10415, 'Server-Assignment-Type', 'Enumerated') -> public;
sensitivity(616, 10415, 'Reason-Code', 'Enumerated') -> public;
sensitivity(623, 10415, 'User-Authorization-Type', 'Enumerated') -> public;
sensitivity(624, 10415, 'User-Data-Already-Available', 'Enumerated') -> public;
sensitivity(629, 10415, 'Feature-List-ID', 'Unsigned32') -> public;
sensitivity(630, 10415, 'Feature-List', 'Unsigned32') -> public;
sensitivity(633, 10415, 'Originating-Request', 'Enumerated') -> public;
sensitivity(637, 10415, 'UAR-Flags', 'Unsigned32') -> public;
sensitivity(638, 10415, 'Loose-Route-Indication', 'Enumerated') -> public;
sensitivity(648, 10415, 'Multiple-Registration-Indication', 'Enumerated') -> public;
sensitivity(650, 10415, 'Session-Priority', 'Enumerated') -> public;
sensitivity(652, 10415, 'Priviledged-Sender-Indication', 'Enumerated') -> public;
sensitivity(653, 10415, 'LIA-Flags', 'Unsigned32') -> public;
sensitivity(655, 10415, 'SAR-Flags', 'Unsigned32') -> public;
sensitivity(659, 10415, 'RTR-Flags', 'Unsigned32') -> public;
sensitivity(_, _, _, _) -> unclassified.
