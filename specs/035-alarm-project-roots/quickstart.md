# Validation: Alarm Project Roots

Use the pinned OTP and rebar3 versions from `.tool-versions`.

Run the focused root tests:

<!-- example: shell -->
```sh
rebar3 eunit --module=opendsc_alarm_roots_tests
```

The tests cover required markers, rejected paths and supervisor validation.
After committing, run `scripts/check.sh full`.
