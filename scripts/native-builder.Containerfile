ARG BASE_IMAGE
FROM ${BASE_IMAGE}

ARG SNAPSHOT

COPY native-package-archives.sh /usr/local/lib/opendsc/native-package-archives.sh

RUN --mount=type=bind,source=bootstrap-ca.crt,target=/tmp/opendsc-bootstrap-ca.crt,ro set -eu; \
    . /etc/os-release; \
    test "$ID" = ubuntu; \
    test "$VERSION_ID" = 26.04; \
    test "$(dpkg --print-architecture)" = amd64; \
    printf '%s\n' \
      "deb [signed-by=/usr/share/keyrings/ubuntu-archive-keyring.gpg] https://snapshot.ubuntu.com/ubuntu/$SNAPSHOT/ resolute main universe" \
      "deb [signed-by=/usr/share/keyrings/ubuntu-archive-keyring.gpg] https://snapshot.ubuntu.com/ubuntu/$SNAPSHOT/ resolute-updates main universe" \
      "deb [signed-by=/usr/share/keyrings/ubuntu-archive-keyring.gpg] https://snapshot.ubuntu.com/ubuntu/$SNAPSHOT/ resolute-security main universe" \
      > /etc/apt/opendsc-snapshot.list; \
    rm -f /etc/apt/apt.conf.d/docker-clean; \
    apt-get -o Dir::Etc::sourcelist=/etc/apt/opendsc-snapshot.list \
      -o Dir::Etc::sourceparts=- -o APT::Update::Error-Mode=any \
      -o Acquire::https::CaInfo=/tmp/opendsc-bootstrap-ca.crt update; \
    DEBIAN_FRONTEND=noninteractive apt-get \
      -o Dir::Etc::sourcelist=/etc/apt/opendsc-snapshot.list \
      -o Dir::Etc::sourceparts=- -o Acquire::https::CaInfo=/tmp/opendsc-bootstrap-ca.crt \
      install -y --no-install-recommends autoconf build-essential ca-certificates curl git \
      libncurses-dev libsctp-dev libssl-dev m4 python3 tar unzip xz-utils; \
    mkdir -p /usr/share/opendsc-builder; \
    dpkg-query -W -f='${Package}\t${Version}\t${source:Package}\t${source:Version}\t${Architecture}\t${db:Status-Abbrev}\n' \
      | LC_ALL=C sort > /usr/share/opendsc-builder/packages.tsv; \
    sha256sum /var/lib/apt/lists/snapshot.ubuntu.com*InRelease \
      | LC_ALL=C sort > /usr/share/opendsc-builder/indexes.sha256; \
    sha256sum /var/cache/apt/archives/*.deb \
      | LC_ALL=C sort > /usr/share/opendsc-builder/downloads.sha256; \
    mkdir /usr/share/opendsc-builder/installed-archives; \
    chown _apt:root /usr/share/opendsc-builder/installed-archives; \
    sh /usr/local/lib/opendsc/native-package-archives.sh \
      /usr/share/opendsc-builder/packages.tsv /var/cache/apt/archives \
      /usr/share/opendsc-builder/installed-archives /tmp/opendsc-bootstrap-ca.crt \
      /etc/apt/opendsc-snapshot.list /usr/share/opendsc-builder/installed-archives.sha256; \
    chown root:root /usr/share/opendsc-builder/installed-archives \
      /usr/share/opendsc-builder/installed-archives/*.deb
