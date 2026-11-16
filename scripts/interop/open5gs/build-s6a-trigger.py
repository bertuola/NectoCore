#!/usr/bin/env python3
"""Build evaluation-only S6a fixtures from a pinned, already-built Open5GS checkout."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile

SOURCE_COMMIT = "157f611a530e292e40ec50f9d23f0ef5d4fcd6a6"
FD_COMMIT = "539ca5f2ded19413b756544ef8538755e9792877"
FIXTURE = "tests/attach/simple-test.c"
PATCH = Path(__file__).with_name("s6a-trigger.patch")
ULR_GATE_PATCH = PATCH.with_name("ulr-gate.patch")
ULR_GATE_HEADER = PATCH.with_name("ulr-gate.h")


def checked(args, cwd):
    return subprocess.run(
        args, cwd=cwd, check=True, text=True, stdout=subprocess.PIPE,
    ).stdout.strip()


def prepare_fixture(staging, original, ulr_gate=False):
    fixture = staging / FIXTURE
    fixture.parent.mkdir(parents=True)
    fixture.write_bytes(original)
    checked(["git", "init", "--quiet"], staging)
    checked(["git", "apply", "--check", str(PATCH)], staging)
    checked(["git", "apply", str(PATCH)], staging)
    if ulr_gate:
        checked(["git", "apply", "--check", str(ULR_GATE_PATCH)], staging)
        checked(["git", "apply", str(ULR_GATE_PATCH)], staging)
        fixture.with_name(ULR_GATE_HEADER.name).write_bytes(ULR_GATE_HEADER.read_bytes())
    if fixture.read_bytes() == original:
        raise ValueError("S6a fixture patch was not applied")
    return fixture


def commands(database, ninja, fixture, obj, binary):
    rows = [row for row in database if row["file"] == "../" + FIXTURE]
    if len(rows) != 1:
        raise ValueError("expected exactly one attach compile recipe")
    compile_args = shlex.split(rows[0]["command"])
    if not compile_args or compile_args[0] != "cc":
        raise ValueError("unsupported attach compiler")
    for flag, value in (("-o", obj), ("-MF", obj + ".d"), ("-MQ", obj), ("-c", fixture)):
        if compile_args.count(flag) != 1:
            raise ValueError("invalid attach compile recipe")
        compile_args[compile_args.index(flag) + 1] = value
    compile_args.extend(["-DOPEN5GS_TEST_S6A_ONLY=1", "-g"])
    lines = ninja.splitlines()
    entries = [i for i, line in enumerate(lines)
               if line.startswith("build tests/attach/attach: c_LINKER ")]
    if len(entries) != 1:
        raise ValueError("expected exactly one attach link recipe")
    index = entries[0]
    objects = shlex.split(lines[index].split("c_LINKER ", 1)[1].split(" | ", 1)[0])
    old_object = "tests/attach/attach.p/simple-test.c.o"
    if (objects.count(old_object) != 1 or index + 1 >= len(lines) or
            not lines[index + 1].startswith(" LINK_ARGS = ")):
        raise ValueError("invalid attach link recipe")
    objects[objects.index(old_object)] = obj
    link_args = shlex.split(lines[index + 1].split(" = ", 1)[1].replace("$$", "$"))
    return compile_args, ["cc", "-o", binary, *objects, *link_args]


def build(source, container, ulr_gate=False):
    source = source.resolve()
    if checked(["git", "rev-parse", "HEAD"], source) != SOURCE_COMMIT:
        raise ValueError("unreviewed Open5GS source revision")
    if checked(["git", "rev-parse", "HEAD"], source / "subprojects/freeDiameter") != FD_COMMIT:
        raise ValueError("unreviewed freeDiameter source revision")
    build_dir = source / "build"
    prefix = []
    if container:
        info = json.loads(checked(["podman", "info", "--format", "json"], source))
        if not info["host"]["security"]["rootless"]:
            raise ValueError("build container must be rootless")
        details, = json.loads(checked(["podman", "inspect", container], source))
        if not details["State"]["Running"] or not any(
            mount["Destination"] == "/work" and Path(mount["Source"]).resolve() == source
            for mount in details["Mounts"]
        ):
            raise ValueError("running build container must mount the checkout at /work")
        prefix = ["podman", "exec", "--user", "0", "-w", "/work/build", container]
    original = subprocess.run(
        ["git", "show", f"{SOURCE_COMMIT}:{FIXTURE}"], cwd=source,
        check=True, stdout=subprocess.PIPE,
    ).stdout
    database = json.loads((build_dir / "compile_commands.json").read_text())
    ninja = (build_dir / "build.ninja").read_text()
    target = build_dir / "tests/attach" / ("attach-s6a-ulr-gate" if ulr_gate else "attach-s6a")
    temporary = target.with_name(f"{target.name}.tmp-{os.getpid()}")
    try:
        with tempfile.TemporaryDirectory(prefix="f7-s6a-", dir=build_dir) as directory:
            staging = Path(directory)
            fixture = prepare_fixture(staging, original, ulr_gate)
            obj = staging / "trigger.o"
            compile_args, link_args = commands(
                database, ninja, str(fixture.relative_to(build_dir)),
                str(obj.relative_to(build_dir)), str(temporary.relative_to(build_dir)),
            )
            checked(prefix + compile_args, build_dir)
            checked(prefix + link_args, build_dir)
            receipt = {
                "evaluation_only": True,
                "source_commit": SOURCE_COMMIT,
                "freediameter_commit": FD_COMMIT,
                "patch_sha256": hashlib.sha256(PATCH.read_bytes()).hexdigest(),
                "fixture_sha256": hashlib.sha256(fixture.read_bytes()).hexdigest(),
                "binary_sha256": hashlib.sha256(temporary.read_bytes()).hexdigest(),
            }
            if ulr_gate:
                receipt["ulr_gate_sources_sha256"] = {
                    path.name: hashlib.sha256(path.read_bytes()).hexdigest()
                    for path in (ULR_GATE_PATCH, ULR_GATE_HEADER)
                }
            temporary.replace(target)
            return receipt
    finally:
        temporary.unlink(missing_ok=True)


def build_observer(source):
    source = source.resolve()
    if checked(["git", "rev-parse", "HEAD"], source) != SOURCE_COMMIT:
        raise ValueError("unreviewed Open5GS source revision")
    if checked(["git", "rev-parse", "HEAD"], source / "subprojects/freeDiameter") != FD_COMMIT:
        raise ValueError("unreviewed freeDiameter source revision")
    build_dir = source / "build"
    inputs = [PATCH.with_name(name) for name in
              ("observe-answer.c", "observe-answer.h", "observer-extension.c")]
    target = build_dir / "tests/attach/f7-observer.fdx"
    temporary = target.with_name(f"{target.name}.tmp-{os.getpid()}")
    try:
        checked([
            "cc", "-shared", "-fPIC", "-pthread", "-Wall", "-Wextra", "-Werror",
            "-Isubprojects/freeDiameter/include", "-I../subprojects/freeDiameter/include",
            str(inputs[0]), str(inputs[2]), "-Wl,--no-undefined",
            "-Lsubprojects/freeDiameter/libfdcore", "-lfdcore",
            "-Lsubprojects/freeDiameter/libfdproto", "-lfdproto",
            "-o", str(temporary),
        ], build_dir)
        receipt = {
            "evaluation_only": True, "source_commit": SOURCE_COMMIT,
            "freediameter_commit": FD_COMMIT,
            "observer_sources_sha256": {
                path.name: hashlib.sha256(path.read_bytes()).hexdigest() for path in inputs
            },
            "binary_sha256": hashlib.sha256(temporary.read_bytes()).hexdigest(),
        }
        temporary.replace(target)
        return receipt
    finally:
        temporary.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", required=True, type=Path)
    parser.add_argument(
        "--container",
        help="existing user-owned rootless compiler container with checkout mounted at /work",
    )
    parser.add_argument("--observer", action="store_true",
                        help="build the evaluation-only read-only endpoint observation extension")
    parser.add_argument("--ulr-gate", action="store_true",
                        help="build a separate bounded NAS-driver barrier before ULR")
    args = parser.parse_args()
    try:
        if args.observer and args.container:
            raise ValueError("observer build requires the native compiler")
        if args.observer and args.ulr_gate:
            raise ValueError("ULR gate applies only to S6a trigger builds")
        receipt = (build_observer(args.source) if args.observer
                   else build(args.source, args.container, args.ulr_gate))
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        component = "Endpoint observer" if args.observer else "S6a trigger"
        print(f"{component} build failed: {error}", file=sys.stderr)
        return 1
    print(json.dumps(receipt, sort_keys=True))
    return 0


if __name__ == "__main__":
    sys.exit(main())
