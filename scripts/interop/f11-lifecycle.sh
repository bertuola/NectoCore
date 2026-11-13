#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat >&2 <<'EOF'
Usage:
  f11-lifecycle.sh upgrade CURRENT_LINK NEW_RELEASE STATE_FILE BACKUP_FILE KEY_FILE MIGRATOR [UNIT] [--external ARCHIVE_PATH=LOCAL_PATH ...]
  f11-lifecycle.sh rollback CURRENT_LINK STATE_FILE

The command must run as root or as the configured OpenDSC service account.
EOF
}

external_mappings=()

fail() {
    printf 'F11 release workflow failed: %s\n' "$*" >&2
    exit 1
}

service_user=${OPENDSC_SERVICE_USER:-opendsc}
peer_node=${OPENDSC_NODE:-opendsc@127.0.0.1}

run_service() {
    if [[ $(id -un) == "$service_user" ]]; then
        "$@"
    elif [[ $(id -u) -eq 0 ]]; then
        runuser -u "$service_user" -- "$@"
    else
        fail "run as root or service account $service_user"
    fi
}

release_version() {
    local data=$1/releases/start_erl.data
    [[ -f $data ]] || fail "release metadata is missing: $data"
    local version
    version=$(awk 'NF == 2 { print $2 }' "$data")
    [[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "invalid release version in $data"
    printf '%s' "$version"
}

canonical_directory() {
    [[ -d $1 ]] || fail "release directory does not exist: $1"
    readlink -f -- "$1"
}

atomic_switch() {
    local link=$1 target=$2 temporary="${1}.f11.$$.tmp"
    [[ ! -e $temporary && ! -L $temporary ]] || fail "temporary release link already exists"
    ln -s -- "$target" "$temporary"
    mv -Tf -- "$temporary" "$link"
}

safe_line_value() {
    [[ $1 != *$'\n'* && $1 != *$'\r'* ]] || fail "newlines are not allowed in release paths"
}

check_state_parent() {
    local parent owner expected
    parent=$(dirname -- "$1")
    [[ -d $parent && ! -L $parent ]] || fail "release state parent must be a real directory"
    [[ $(stat -c '%a' -- "$parent") == 700 ]] ||
        fail "release state parent must have mode 0700"
    owner=$(stat -c '%u' -- "$parent")
    expected=$(id -u "$service_user") || fail "service account does not exist: $service_user"
    [[ $owner == "$expected" || $(id -u) -eq 0 ]] ||
        fail "release state parent must be owned by $service_user"
}

write_state() {
    local state=$1 temporary="${1}.tmp.$$"
    shift
    [[ ! -e $state && ! -L $state ]] || fail "release state already exists"
    [[ ! -e $temporary && ! -L $temporary ]] || fail "temporary state file already exists"
    (umask 077; printf '%s\n' "$@" >"$temporary")
    chmod 600 "$temporary"
    ln -T -- "$temporary" "$state"
    rm -- "$temporary"
    [[ -f $state && ! -L $state ]] || fail "cannot publish release state"
}

read_state() {
    local state=$1
    [[ -f $state && ! -L $state ]] || fail "release state file is missing or unsafe"
    [[ $(stat -c '%a' -- "$state") == 600 ]] || fail "release state file must have mode 0600"
    mapfile -t state_values <"$state"
    [[ ${#state_values[@]} -ge 8 && ${state_values[7]} =~ ^(0|[1-9]|1[0-2])$ ]] ||
        fail "release state file has invalid contents"
    local expected_count=$((8 + state_values[7]))
    [[ ${#state_values[@]} -eq $expected_count ]] ||
        fail "release state file has invalid contents"
    previous_release=${state_values[0]}
    new_release=${state_values[1]}
    backup_file=${state_values[2]}
    key_file=${state_values[3]}
    service_unit=${state_values[4]}
    previous_version=${state_values[5]}
    new_version=${state_values[6]}
    external_mappings=("${state_values[@]:8}")
    [[ $previous_version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ &&
       $new_version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
        fail "release state contains invalid version identifiers"
    local mapping relative source
    for mapping in "${external_mappings[@]}"; do
        safe_line_value "$mapping"
        relative=${mapping%%=*}
        source=${mapping#*=}
        [[ $relative == external/* && -n $source && $source != "$mapping" ]] ||
            fail "release state contains an invalid external-file mapping"
    done
}

emit_release_event() {
    local release=$1 event=$2 phase=$3 outcome=$4 from_version=$5 to_version=$6
    case "$event:$phase:$outcome" in
        node.upgrade_started:upgrade:started | \
            node.upgrade_completed:upgrade:succeeded | \
            node.upgrade_completed:upgrade:failed | \
            node.rollback_performed:rollback:succeeded | \
            node.rollback_performed:rollback:failed) ;;
        *) fail "invalid release event request" ;;
    esac
    local expression
    expression="opendsc_lifecycle:emit_release_event(<<\"$event\">>, #{phase => $phase, outcome => $outcome, from_version => <<\"$from_version\">>, to_version => <<\"$to_version\">>})."
    run_service "$release/bin/opendsc" eval "$expression"
}

verify_backup() {
    run_service "$1/bin/opendsc-backup" verify --input "$2" --key-file "$3"
}

restore_backup() {
    local release=$1 backup=$2 key=$3 mapping
    shift 3
    local external_args=()
    for mapping in "$@"; do
        external_args+=(--external "$mapping")
    done
    run_service "$release/bin/opendsc-backup" restore \
        --input "$backup" --key-file "$key" "${external_args[@]}"
}

start_and_check() {
    systemctl start "$1"
    systemctl is-active --quiet "$1"
}

upgrade() {
    [[ $# -ge 6 ]] || {
        usage
        exit 2
    }

    local current_link=$1 new_release_arg=$2 state_file=$3 backup_file=$4 key_file=$5 migrator=$6
    shift 6
    local unit=opendsc.service
    if [[ $# -gt 0 && $1 != --external ]]; then
        unit=$1
        shift
    fi
    while [[ $# -gt 0 ]]; do
        [[ $1 == --external && $# -ge 2 ]] || {
            usage
            exit 2
        }
        safe_line_value "$2"
        [[ $2 == external/*=* && -n ${2#*=} ]] ||
            fail "--external requires ARCHIVE_PATH=LOCAL_PATH"
        external_mappings+=("$2")
        shift 2
    done
    [[ ${#external_mappings[@]} -le 12 ]] || fail "at most 12 external-file mappings are allowed"
    safe_line_value "$current_link"
    safe_line_value "$new_release_arg"
    safe_line_value "$state_file"
    safe_line_value "$backup_file"
    safe_line_value "$key_file"
    safe_line_value "$unit"

    [[ -L $current_link ]] || fail "active release path must be a symlink"
    local old_release new_release old_version next_version
    old_release=$(readlink -f -- "$current_link")
    new_release=$(canonical_directory "$new_release_arg")
    [[ $old_release != "$new_release" ]] || fail "new release is already active"
    [[ -x $new_release/bin/opendsc-backup && -x $new_release/bin/opendsc ]] ||
        fail "new release is missing the lifecycle CLI"
    [[ -x $migrator ]] || fail "configuration migration executable is unavailable"
    old_version=$(release_version "$old_release")
    next_version=$(release_version "$new_release")

    check_state_parent "$state_file"
    [[ ! -e $state_file && ! -L $state_file ]] || fail "release state already exists"
    [[ ! -e $backup_file && ! -L $backup_file ]] || fail "backup output already exists"
    systemctl is-active --quiet "$unit" || fail "service must be active before upgrade"

    local external_args=()
    local mapping
    for mapping in "${external_mappings[@]}"; do
        external_args+=(--external "$mapping")
    done
    run_service "$old_release/bin/opendsc-backup" create \
        --mode online --node "$peer_node" --output "$backup_file" --key-file "$key_file" \
        "${external_args[@]}"
    verify_backup "$old_release" "$backup_file" "$key_file"
    write_state "$state_file" \
        "$old_release" "$new_release" "$backup_file" "$key_file" "$unit" \
        "$old_version" "$next_version" "${#external_mappings[@]}" "${external_mappings[@]}"
    emit_release_event "$old_release" node.upgrade_started upgrade started \
        "$old_version" "$next_version"

    systemctl stop "$unit"
    atomic_switch "$current_link" "$new_release"
    if ! run_service "$migrator" "$old_release" "$new_release" "$backup_file"; then
        rollback_after_upgrade_failure "$current_link" "$state_file"
        fail "configuration migration failed; previous release/configuration restored"
    fi

    if ! start_and_check "$unit"; then
        rollback_after_upgrade_failure "$current_link" "$state_file"
        fail "new release did not become ready; previous release/configuration restored"
    fi

    emit_release_event "$new_release" node.upgrade_completed upgrade succeeded \
        "$old_version" "$next_version"
    printf 'Upgrade ready: %s -> %s\n' "$old_version" "$next_version"
}

rollback_after_upgrade_failure() {
    local current_link=$1 state_file=$2
    read_state "$state_file"
    systemctl stop "$service_unit" || true
    atomic_switch "$current_link" "$previous_release"
    verify_backup "$previous_release" "$backup_file" "$key_file"
    restore_backup "$previous_release" "$backup_file" "$key_file" "${external_mappings[@]}"
    start_and_check "$service_unit" || fail "automatic rollback release failed readiness"
    emit_release_event "$previous_release" node.rollback_performed rollback succeeded \
        "$new_version" "$previous_version"
    emit_release_event "$previous_release" node.upgrade_completed upgrade failed \
        "$previous_version" "$new_version"
}

rollback() {
    [[ $# -eq 2 ]] || {
        usage
        exit 2
    }
    local current_link=$1 state_file=$2
    read_state "$state_file"
    [[ -L $current_link ]] || fail "active release path must be a symlink"
    local active_release
    active_release=$(readlink -f -- "$current_link")
    [[ $active_release == "$new_release" ]] || fail "active release differs from recorded upgrade"
    systemctl is-active --quiet "$service_unit" || fail "service must be active before rollback"
    verify_backup "$previous_release" "$backup_file" "$key_file"
    systemctl stop "$service_unit"
    atomic_switch "$current_link" "$previous_release"
    restore_backup "$previous_release" "$backup_file" "$key_file" "${external_mappings[@]}"
    verify_backup "$previous_release" "$backup_file" "$key_file"
    start_and_check "$service_unit" || fail "rolled-back release failed readiness"
    emit_release_event "$previous_release" node.rollback_performed rollback succeeded \
        "$new_version" "$previous_version"
    printf 'Rollback ready: %s -> %s; restored configuration from verified backup\n' \
        "$new_version" "$previous_version"
}

case "${1:-}" in
    upgrade)
        shift
        upgrade "$@"
        ;;
    rollback)
        shift
        rollback "$@"
        ;;
    *)
        usage
        exit 2
        ;;
esac
