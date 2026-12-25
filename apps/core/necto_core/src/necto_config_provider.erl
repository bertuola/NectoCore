-module(necto_config_provider).
-moduledoc """
Configuration-provider behavior used by platform applications.

The configured provider is selected through the `necto_core` application
environment and defaults to `opendsc_config`.

## Configuration

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
| --- | --- | --- | --- | --- | --- | --- |
| config_provider | application environment | Module | opendsc_config | Module implementing this behavior | cold | provider calls use the selected module |
""".

-export([configured_provider/0]).

-doc "Normalize a validated realm to its canonical provider representation.".
-callback identity_realm(binary()) -> binary().
-doc "Return the active runtime configuration snapshot.".
-callback runtime_config() -> {ok, map(), map(), map()} | {error, term()}.
-doc "Validate alarm-history settings against a protected release root.".
-callback alarm_history(map(), file:filename_all() | undefined) ->
    {ok, map()} | {error, map()}.
-doc "Return the active configuration snapshot.".
-callback snapshot() -> {ok, map()} | {error, term()}.
-doc "Execute a previously admitted audited configuration effect.".
-callback audit_effect(binary(), term(), map(), binary()) -> tuple().
-doc "Authenticate a management token within the supplied timeout.".
-callback authenticate(term(), pos_integer()) -> {ok, map()} | {error, term()}.
-doc "Build an audit context for a typed management command.".
-callback command_context(term(), map()) -> {ok, map(), binary(), tuple()} | {error, term()}.
-doc "Register a short-lived permit for an admitted audit operation.".
-callback register_audit_permit(map(), pos_integer()) -> term().
-doc "Open and recover the durable audit sequence.".
-callback open_audit_sequence(file:filename_all(), file:filename_all(), non_neg_integer()) ->
    {ok, non_neg_integer(), map()} | {error, map()}.
-doc "Durably reserve the next audit sequence.".
-callback reserve_audit_sequence(map(), pos_integer()) -> {ok, map()} | {error, map()}.
-doc "Return validated observability settings.".
-callback observability_settings() -> {ok, map()} | {error, term()}.
-doc "Check whether a value has valid Diameter identity syntax.".
-callback valid_identity(term()) -> boolean().
-doc "Validate local DOIC bootstrap settings through the configuration provider.".
-callback local_doic_bootstrap(map()) -> {ok, map()} | {error, map()}.

-doc "Return the configured provider module, defaulting to opendsc_config.".
-spec configured_provider() -> module().
configured_provider() ->
    necto_manifest_provider:provider(
        necto_core,
        <<"config_provider">>,
        config_provider,
        opendsc_config
    ).
