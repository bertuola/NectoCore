"""Create private evaluation certificates for a distinct freeDiameter identity."""

import os
from pathlib import Path
import re
import subprocess

LABEL = r"[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?"
IDENTITY = re.compile(rf"(?:{LABEL}\.)+{LABEL}\Z")


def create(directory, identity):
    """Retain a private CA and hostname-verified leaf; never disable stack checks."""
    directory = Path(directory)
    info = directory.stat()
    if (info.st_uid != os.getuid() or info.st_mode & 0o077 or
            len(identity) > 253 or not IDENTITY.fullmatch(identity)):
        raise ValueError("unsafe evaluation certificate directory or identity")
    names = ("evaluation-ca.key", "evaluation-ca.crt", "evaluation-peer.key",
             "evaluation-peer.csr", "evaluation-peer.crt", "evaluation-peer.extensions")
    if any((directory / name).exists() or (directory / name).is_symlink() for name in names):
        raise ValueError("evaluation certificate files already exist")
    files = {name: str(directory / name) for name in names}
    for path in files.values():
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
        os.close(fd)
    Path(files["evaluation-peer.extensions"]).write_text(
        "basicConstraints=critical,CA:FALSE\n"
        "keyUsage=critical,digitalSignature,keyEncipherment\n"
        "extendedKeyUsage=serverAuth,clientAuth\n"
        f"subjectAltName=DNS:{identity}\n",
    )
    commands = (
        ["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "2",
         "-subj", "/CN=F7 evaluation CA", "-addext", "basicConstraints=critical,CA:TRUE",
         "-keyout", files["evaluation-ca.key"], "-out", files["evaluation-ca.crt"]],
        ["openssl", "req", "-new", "-newkey", "rsa:2048", "-nodes", "-subj", f"/CN={identity}",
         "-keyout", files["evaluation-peer.key"], "-out", files["evaluation-peer.csr"]],
        ["openssl", "x509", "-req", "-in", files["evaluation-peer.csr"],
         "-CA", files["evaluation-ca.crt"], "-CAkey", files["evaluation-ca.key"],
         "-set_serial", "1", "-days", "2", "-sha256",
         "-extfile", files["evaluation-peer.extensions"], "-out", files["evaluation-peer.crt"]],
        ["openssl", "verify", "-CAfile", files["evaluation-ca.crt"],
         "-verify_hostname", identity, files["evaluation-peer.crt"]],
    )
    for command in commands:
        result = subprocess.run(command, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                timeout=30, check=False)
        if result.returncode:
            raise ValueError("evaluation certificate generation or verification failed")
    return files["evaluation-ca.crt"], files["evaluation-peer.crt"], files["evaluation-peer.key"]
