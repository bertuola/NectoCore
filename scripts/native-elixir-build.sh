#!/bin/sh
set -eu
export LC_ALL=C.UTF-8 TZ=UTC SOURCE_DATE_EPOCH=1791936000 ERL_FLAGS='+S 1:1 +A 0'
export ERL_COMPILER_OPTIONS=deterministic
export PATH=/opt/otp/bin:/usr/sbin:/usr/bin:/sbin:/bin
umask 022

printf '%s  /input/elixir.tar\n' "$ELIXIR_SOURCE_SHA256" | sha256sum -c -
mkdir /work
tar -xf /input/elixir.tar -C /work
cd /work
test "$(cat VERSION)" = "$ELIXIR_VERSION"
make
make install PREFIX=/opt/elixir
cp -a /opt/elixir /output/elixir
