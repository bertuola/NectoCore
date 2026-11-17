-module(opendsc_state_store).
-moduledoc """
Synchronous storage behavior and the selected ETS-backed implementation API.
Callers use these operations instead of accessing an implementation's table.
The ETS owner serializes mutations and clears all values when it terminates.

## Configuration

This module reads no configuration.
""".

-export([start_link/0, get/1, put/2, insert_new/2, delete/1, all/0]).

-type key() :: term().
-type value() :: term().

-doc "Start the owner for a storage implementation.".
-callback start_link() -> {ok, pid()} | {error, term()}.
-doc "Read a value through the shared storage API.".
-callback get(key()) -> {ok, value()} | not_found.
-doc "Insert or replace a value through the shared storage API.".
-callback put(key(), value()) -> ok.
-doc "Atomically insert a value only when a key is absent.".
-callback insert_new(key(), value()) -> boolean().
-doc "Delete a value through the shared storage API.".
-callback delete(key()) -> ok.
-doc "Return all stored pairs without exposing implementation state.".
-callback all() -> [{key(), value()}].

-doc "Start the configured storage implementation. Introduced in 0.1.0.".
-spec start_link() -> {ok, pid()} | {error, term()}.
start_link() ->
    opendsc_state_store_ets:start_link().

-doc "Read a value without exposing the implementation's storage table. Introduced in 0.1.0.".
-spec get(key()) -> {ok, value()} | not_found.
get(Key) ->
    opendsc_state_store_ets:get(Key).

-doc "Insert or replace a value synchronously. Introduced in 0.1.0.".
-spec put(key(), value()) -> ok.
put(Key, Value) ->
    opendsc_state_store_ets:put(Key, Value).

-doc "Atomically insert a value only when the key is absent. Introduced in 0.1.0.".
-spec insert_new(key(), value()) -> boolean().
insert_new(Key, Value) ->
    opendsc_state_store_ets:insert_new(Key, Value).

-doc "Delete a value synchronously; deleting a missing key succeeds. Introduced in 0.1.0.".
-spec delete(key()) -> ok.
delete(Key) ->
    opendsc_state_store_ets:delete(Key).

-doc "Return a snapshot of stored key/value pairs without exposing the table identifier. Introduced in 0.1.0.".
-spec all() -> [{key(), value()}].
all() ->
    opendsc_state_store_ets:all().
