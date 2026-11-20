#!/bin/sh
set -eu
export LC_ALL=C.UTF-8 TZ=UTC SOURCE_DATE_EPOCH=1791936000 ERL_FLAGS='+S 1:1 +A 0'
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 022

printf '%s  /input/otp.tar.gz\n' "$OTP_SOURCE_SHA256" | sha256sum -c -
mkdir /work
tar -xzf /input/otp.tar.gz -C /work
cd "/work/$OTP_SOURCE_ROOT"
test "$(cat OTP_VERSION)" = "$OTP_VERSION"
./configure --prefix=/opt/otp --without-javac --without-wx
make -j2
make install
find . -name config.log -type f -print > /output/config-log-paths.txt
test -s /output/config-log-paths.txt
tar -cf /output/config-logs.tar -T /output/config-log-paths.txt
cp -a /opt/otp /output/otp
