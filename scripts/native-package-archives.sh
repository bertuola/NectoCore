#!/bin/sh
set -eu

fail() {
    printf 'Archive reconciliation error: %s\n' "$1" >&2
    exit 1
}

test "$#" -eq 6 || fail "Expected packages, cache, target, CA, sources, and manifest paths"
packages=$1
cache=$2
target=$3
ca=$4
sources=$5
manifest=$6

test -d "$target" || fail "Target directory does not exist"
test -z "$(ls -A "$target")" || fail "Target directory is not empty"
test ! -e "$manifest" || fail "Manifest already exists"
tmp=$(mktemp -d)
manifest_tmp=
cleanup() {
    rm -f "$tmp/installed" "$tmp/unsorted" "$tmp/cached" "$tmp/extra" \
        "$tmp/missing" "$tmp/archives" "$tmp/checksums"
    rmdir "$tmp"
    if [ -n "$manifest_tmp" ]; then rm -f "$manifest_tmp"; fi
}
trap cleanup EXIT

cd "$target"
for archive in "$cache"/*.deb; do
    if [ -f "$archive" ]; then cp "$archive" .; fi
done
awk -F '\t' '$6 ~ /^ii/ {print $1 "\t" $2 "\t" $5}' "$packages" \
    > "$tmp/unsorted"
LC_ALL=C sort "$tmp/unsorted" > "$tmp/installed"
test -s "$tmp/installed" || fail "No installed package identities"

archive_identities() {
    for archive in ./*.deb; do
        if [ -f "$archive" ]; then
            name=$(dpkg-deb -f "$archive" Package)
            version=$(dpkg-deb -f "$archive" Version)
            arch=$(dpkg-deb -f "$archive" Architecture)
            printf '%s\t%s\t%s\n' "$name" "$version" "$arch"
        fi
    done
}

archive_identities > "$tmp/unsorted"
LC_ALL=C sort "$tmp/unsorted" > "$tmp/cached"
comm -13 "$tmp/installed" "$tmp/cached" > "$tmp/extra"
test ! -s "$tmp/extra" || fail "Unexpected cached package identity"
comm -23 "$tmp/installed" "$tmp/cached" > "$tmp/missing"
awk -F '\t' '{print $1 "=" $2}' "$tmp/missing" > "$tmp/unsorted"
xargs -r apt-get -o "Dir::Etc::sourcelist=$sources" \
    -o Dir::Etc::sourceparts=- -o "Acquire::https::CaInfo=$ca" \
    download < "$tmp/unsorted"
archive_identities > "$tmp/unsorted"
LC_ALL=C sort "$tmp/unsorted" > "$tmp/archives"
cmp "$tmp/installed" "$tmp/archives" || fail "Installed package archives do not match"
sha256sum ./*.deb > "$tmp/checksums"
manifest_tmp=$(mktemp "$manifest.XXXXXXXX")
LC_ALL=C sort "$tmp/checksums" > "$manifest_tmp"
ln "$manifest_tmp" "$manifest"
