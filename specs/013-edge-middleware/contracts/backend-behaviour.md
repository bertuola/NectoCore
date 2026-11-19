# F13 Backend Behavior Contract

F19 plans a Cx-only exception to the 3004 deadline and full-store results
below for realm-only requests; see
[F19 FR-008](../../019-cx-ims-interface/spec.md). This is not yet a claim
of implemented behavior.

## In-node callback

The public behavior is `opendsc_backend`. Backend implementations are separate
OTP applications included in the release; they are not compile-time
dependencies of the core. At startup, the core resolves configured module
names only to existing atoms, loads each module, verifies the behavior
callback, and refuses to start the associated hosted service if validation
fails.

```erlang
-type message() :: nonempty_improper_list(atom(), map()).

-callback handle_request(Command :: atom(),
                         Message :: message(),
                         Context :: map()) ->
    {answer, AnswerMessage :: message()}
  | {result, ResultCode :: pos_integer()}
  | {experimental_result,
     VendorId :: non_neg_integer(),
     ExperimentalResultCode :: non_neg_integer()}.
```

`Command` is the dictionary's message-name atom. Services configure
`decode_format = map` and strict arity checking. In OTP's map format,
`Message` is
`[MessageName | AvpMap]`, not a bare map; AVP keys are dictionary-name atoms.
Grouped AVP values are maps.
Repeated AVPs are represented as lists, while AVPs with exactly one
occurrence are bare values when strict arity checking is enabled. For example:

```erlang
['ULR' | #{
    'Session-Id' => <<"synthetic-session">>,
    'Vendor-Specific-Application-Id' =>
        ['Vendor-Specific-Application-Id' | #{
            'Vendor-Id' => 10415,
            'Auth-Application-Id' => 16777251
        }]
}]
```

`AnswerMessage` uses the corresponding answer-name-plus-AVP-map format.
`Context` contains the selected local identity, configured application alias
and identifier, bounded backend identifier, request deadline and safe request
metadata; it never includes peer-private state or a second answer timer.

The implementation validates answer shape and command/application
correlation. A 3GPP error 5001 is `{experimental_result, 10415, 5001}` and is
encoded into the dictionary's Experimental-Result grouped AVP. Backend
exceptions and invalid return values are failures, not successful fallback
answers.

## Outgoing request API

```erlang
opendsc:request(LocalIdentity, Application, Command, Message, Opts)
    -> {ok, AnswerMessage} | {error, Reason}.
```

`LocalIdentity` selects a hosted identity, `Application` is its configured
OTP application alias from the bootstrap `application_modules` map, and
`Command` is a dictionary message-name atom. S6a uses the default alias
`s6a`; other aliases map to an already loaded dictionary module.
`Message` uses the same OTP map format described above. `Opts` is a validated
set of supported request options and cannot request detached completion. The
core applies existing route precedence, screening, peer eligibility and retry
rules, then uses public `diameter:call/4`; OTP owns transaction correlation
and per-attempt timers. The API is synchronous and returns an explicit error
when validation, routing, timeout or peer selection fails.

## Failure semantics

| Condition | Inbound request answer | Observable result |
|---|---|---|
| Backend callback crashes or returns an invalid outcome | DIAMETER_UNABLE_TO_COMPLY (5012), when a valid answer can be formed | Backend-failed event; failure contributes to backend alarm rate |
| Callback exceeds its deadline | DIAMETER_TOO_BUSY (3004), when a valid answer can be formed | Deadline event; timeout contributes to backend alarm rate |
| Duplicate store full and no completed entry can be evicted | DIAMETER_TOO_BUSY (3004) before backend invocation | Duplicate-store-full event |
| Backend-originated call has no eligible route or fails | No synthetic success; return `{error, Reason}` to backend caller | Backend-originated-request event carries bounded outcome |
