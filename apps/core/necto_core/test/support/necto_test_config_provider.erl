-module(necto_test_config_provider).
-moduledoc "Minimal test configuration provider for core tests.".
-export([runtime_config/0, snapshot/0]).

runtime_config() -> {ok, #{}, #{}, #{}}.
snapshot() -> {ok, #{}}.
