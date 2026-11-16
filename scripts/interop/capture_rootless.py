"""Host-side control of an owned tcpdump in Podman's rootless network namespace.

This establishes process ownership, not the trusted CI runner's host-UID boundary.
"""

import os
import signal
import subprocess

PID_PREFIX = b"F7_CAPTURE_PID="
SCRIPT = """printf 'F7_CAPTURE_PID=%s\\n' "$$" >&2
IFS= read -r permission || exit 1
test "$permission" = authorized || exit 1
exec "$@"
"""


class RootlessCommand:
    """Authorize an owned rootless command before execution, then use its pinned pidfd."""

    def __init__(self, command):
        if (os.getuid() == 0 or not hasattr(os, "pidfd_open") or
                not hasattr(signal, "pidfd_send_signal")):
            raise ValueError("rootless capture requires a non-root Linux pidfd controller")
        check = subprocess.run(
            ["podman", "info", "--format", "{{.Host.Security.Rootless}}"],
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=10, check=False,
        )
        if check.returncode != 0 or check.stdout.strip() != b"true":
            raise ValueError("rootless Podman is unavailable")
        self.process = subprocess.Popen(
            ["podman", "unshare", "--rootless-netns", "sh", "-c", SCRIPT,
             "capture", *command],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        )
        self.stdout = self.process.stdout
        self.stderr = self.process.stderr
        self.pidfd = None
        self.target_pid = None

    @property
    def pid(self):
        return self.target_pid if self.target_pid is not None else self.process.pid

    def owns_pid(self, pid):
        if self.process.poll() is not None or os.stat(f"/proc/{pid}").st_uid != os.getuid():
            return False
        current = pid
        for _ in range(16):
            if current == self.process.pid:
                return True
            if current <= 1:
                return False
            with open(f"/proc/{current}/status", encoding="ascii") as stream:
                parents = [line.split()[1] for line in stream if line.startswith("PPid:")]
            if len(parents) != 1:
                return False
            current = int(parents[0])
        return False

    def authorize(self, pid):
        if self.pidfd is not None or type(pid) is not int or pid <= 0:
            raise ValueError("invalid rootless capture process announcement")
        fd = os.pidfd_open(pid)
        try:
            with open(f"/proc/self/fdinfo/{fd}", encoding="ascii") as stream:
                identities = [int(line.split()[1]) for line in stream if line.startswith("Pid:")]
            if identities != [pid] or not self.owns_pid(pid):
                raise ValueError("rootless capture process is not owned by this invocation")
            self.pidfd = fd
            self.target_pid = pid
            self.process.stdin.write(b"authorized\n")
            self.process.stdin.flush()
            self.process.stdin.close()
        finally:
            if self.pidfd != fd:
                os.close(fd)

    def poll(self):
        return self.process.poll()

    def wait(self, timeout):
        return self.process.wait(timeout=timeout)

    def send_signal(self, signum):
        if self.pidfd is None:
            raise ValueError("rootless capture process has not been authorized")
        signal.pidfd_send_signal(self.pidfd, signum)

    def kill(self):
        if self.pidfd is not None:
            self.send_signal(signal.SIGKILL)
        else:
            # Without authorization the child cannot exec the command; EOF cancels its gate.
            self.process.stdin.close()
            self.process.kill()

    def close(self):
        if not self.process.stdin.closed:
            self.process.stdin.close()
        if self.pidfd is not None:
            os.close(self.pidfd)
            self.pidfd = None


class RootlessCapture(RootlessCommand):
    """Keep tcpdump's UID mapped to its controller for the whole capture session."""

    def __init__(self, arguments):
        super().__init__(["tcpdump", "-Z", "root", *arguments])
