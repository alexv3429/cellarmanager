"""Local-only, single-owner Docker lifecycle for release verification (macOS)."""
import fcntl
import json
import os
from pathlib import Path
import pwd
import re
import signal
import stat
import subprocess
import sys
import time
import uuid
from contextlib import contextmanager

HOME = Path(pwd.getpwuid(os.getuid()).pw_dir)
STATE = HOME / "Library/Application Support/CellarManager/ReleaseVerification"
CLI = "/Applications/Docker.app/Contents/Resources/bin/docker"
ENDPOINT = (CLI, "--config", "/var/empty", "--host", f"unix://{HOME}/.docker/run/docker.sock")
IMAGE = "public.ecr.aws/supabase/postgres@sha256:6942962433a569e87f228b4d4ab7e11db5deca64e43babb3a038443ad6c4f1bb"
LABEL = "local.cellarmanager.release-verification"
# Docker's atomic name reservation excludes even a second checkout using a
# separate test registry. The execution ID is the label and receipt stem.
NAME = "cm-release-verification"
MIB = 1024 ** 2
MEMORY = 1536 * MIB
SCRATCH = "rw,noexec,nosuid,nodev,mode=0700,uid=100,gid=101,size=1152m"
LIFETIME = 3600
FULL_ID = re.compile(r"[a-f0-9]{64}")


class Blocked(RuntimeError):
    pass


def command(args, timeout=15, stdin=None):
    # No inherited Docker context, environment secrets or raw diagnostics.
    try:
        return subprocess.run(
            args, check=True, timeout=timeout, start_new_session=True,
            env={"PATH": "/usr/bin:/bin:/usr/sbin:/sbin"},
            stdin=subprocess.DEVNULL if stdin is None else stdin,
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL
        ).stdout.decode().strip()
    except (OSError, UnicodeError, subprocess.SubprocessError) as error:
        reason = "timed out" if isinstance(error, subprocess.TimeoutExpired) else "failed"
        raise Blocked(f"{Path(args[0]).name} {reason}") from None


def docker(*args, **options):
    try:
        return command([*ENDPOINT, *args], **options)
    except Blocked as error:
        raise Blocked(f"{error} during {args[0]}") from None


def host_check(directory):
    deadline = time.monotonic() + 30
    while True:
        pressure = command(["/usr/sbin/sysctl", "-n", "kern.memorystatus_vm_pressure_level"])
        if pressure != "2" or time.monotonic() >= deadline:
            break
        time.sleep(2)  # Brief warning during Docker teardown; do not start until normal.
    if pressure != "1":
        raise Blocked("macOS memory pressure is not normal")
    fs = os.statvfs(directory)
    capacity("Mac disk", fs.f_bavail * fs.f_frsize)


def capacity(resource, available):
    if available < MEMORY:
        raise Blocked(f"{resource}: {available // MIB} MiB available; need {MEMORY // MIB} MiB")


def image_check():
    fmt = '{{json (index .Config "Volumes")}}'
    if docker("image", "inspect", "--format", fmt, IMAGE) not in ("null", "{}"):
        raise Blocked("Unexpected automatic image volumes")


@contextmanager
def lock(directory):
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    metadata = directory.lstat()
    if (not stat.S_ISDIR(metadata.st_mode) or metadata.st_uid != os.getuid()
            or metadata.st_mode & 0o077):
        raise Blocked("Unsafe verification registry")
    # Keep one stable inode across invocations, including after a crash.
    fd = os.open(directory / "lock", os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "r+"):
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise Blocked("Another verification is active") from None
        yield


def containers():
    return set(docker("ps", "-aq", "--no-trunc", "--filter", f"label={LABEL}").splitlines())


def managed():
    # Expected ledger: one container, zero volumes, zero networks.
    for kind in ("volume", "network"):
        if docker(kind, "ls", "-q", "--filter", f"label={LABEL}"):
            raise Blocked(f"Unexpected labelled {kind}; left untouched")
    return containers()


def identity(path, container):
    token = path.stem
    if not (re.fullmatch("[a-f0-9]{32}", token) and FULL_ID.fullmatch(container)):
        raise Blocked("Invalid verification identifier")
    record = json.loads(docker("inspect", "--type=container", container))[0]
    config, host = record["Config"], record["HostConfig"]
    if not (record["Id"] == container and record["Name"] == "/" + NAME
            and config["Labels"].get(LABEL) == token and config["Image"] == IMAGE
            and config["User"] == "postgres" and config["Entrypoint"] == ["/bin/sh"]
            and config["Cmd"] == ["-ec", f"exec sleep {LIFETIME}"]
            and host["ReadonlyRootfs"] and host["AutoRemove"] and host["Init"]
            and host["NanoCpus"] == 2_000_000_000 and host["LogConfig"]["Type"] == "none"
            and host["SecurityOpt"] == ["no-new-privileges"] and host["CapDrop"] == ["ALL"]
            and host["NetworkMode"] == "none" and not host["PortBindings"]
            and host["Tmpfs"] == {"/verify": SCRATCH}
            and not host["Binds"] and not record["Mounts"]):
        raise Blocked("Container ownership or isolation mismatch; left untouched")
    return record


def release(path, current=None):
    if not re.fullmatch("[a-f0-9]{32}", path.stem) or not path.is_file() or path.is_symlink():
        raise Blocked("Unexpected ownership record")
    container = path.read_text().strip()
    if not FULL_ID.fullmatch(container) or (current and current != container):
        raise Blocked("Incomplete or inconsistent container ID; inspect registry before retry")
    if container in containers():
        record = identity(path, container)
        state = record["State"]["Status"]
        if state == "running":
            if not current:
                rows = docker("top", container, "-eo", "pid,comm").splitlines()[1:]
                processes = [row.split()[-1] for row in rows]
                if record.get("ExecIDs") or processes != ["docker-init", "sleep"]:
                    raise Blocked("Abandoned verification still busy; left untouched")
            docker("stop", "--timeout=10", container, timeout=20)
        elif state in ("created", "exited"):
            docker("rm", container)
        else:
            raise Blocked(f"Unexpected verification state: {state}")
        # Docker stop may return before AutoRemove finishes.
        deadline = time.monotonic() + 5
        while container in containers():
            if time.monotonic() >= deadline:
                raise Blocked("Cleanup incomplete; ownership record retained")
            time.sleep(0.1)
    path.unlink()


def reclaim(directory):
    # A Docker label alone is never permission to stop anything.
    for path in directory.glob("*.cid"):
        release(path)
    if managed():
        raise Blocked("Unrecognized verification resources; left untouched")


class Sandbox:
    def __init__(self, path):
        self.path = path
        self.id = None

    def start(self):
        token = self.path.stem
        self.id = docker(
            "create", "--pull=never", "--cidfile", str(self.path),
            "--name", NAME, "--label", f"{LABEL}={token}",
            "--rm", "--init", "--log-driver=none", "--network=none",
            "--read-only", "--cap-drop=ALL", "--security-opt=no-new-privileges",
            "--user=postgres", "--tmpfs", "/verify:" + SCRATCH, "--cpus=2",
            f"--memory={MEMORY}", f"--memory-swap={MEMORY}",
            "--entrypoint", "/bin/sh", IMAGE, "-ec", f"exec sleep {LIFETIME}"
        )
        if self.path.read_text().strip() != self.id:
            raise Blocked("Docker did not record the expected container ID")
        identity(self.path, self.id)
        docker("start", self.id)

    def run(self, *args, timeout=30, stdin=None):
        return docker("exec", "-i", self.id, *args, stdin=stdin, timeout=timeout)

    def check_vm(self):
        # Check the Docker VM, not the Mac's free pages or the size of the image.
        values = self.run("/bin/sh", "-ec", """
            test -w /verify
            awk '/^MemAvailable:/{print $2}' /proc/meminfo
            df -Pk / | awk 'END{print $4}'
            cat /sys/fs/cgroup/memory.max /sys/fs/cgroup/memory.swap.max
        """).splitlines()
        memory, disk, limit, swap = map(int, values)
        if limit != MEMORY or swap != 0:
            raise Blocked("Memory cap or swap isolation unavailable")
        capacity("Docker available memory", memory * 1024)
        capacity("Docker disk", disk * 1024)
        return {"availableMiB": memory // 1024, "diskMiB": disk // 1024}


@contextmanager
def verification(directory=STATE):
    if sys.platform != "darwin" or os.getuid() == 0:
        raise Blocked("Use the local non-root macOS owner session")
    command(["/usr/bin/codesign", "--verify", "-R",
             '=anchor apple generic and identifier "docker" and certificate leaf[subject.OU] = "9BNSXJN65R"', CLI])
    with lock(directory):
        if docker("info", "--format", "{{.OperatingSystem}}") != "Docker Desktop":
            raise Blocked("Local Docker Desktop required")
        reclaim(directory)
        host_check(directory)
        image_check()
        box = Sandbox(directory / (uuid.uuid4().hex + ".cid"))
        pending = []
        def interrupt(signum, frame):
            raise Blocked("Verification interrupted")
        def defer(signum, frame):
            pending.append(signum)
        signals = (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)
        previous = {s: signal.signal(s, defer) for s in signals}
        try:
            box.start()
            for s in signals:
                signal.signal(s, interrupt)
            if pending:
                raise Blocked("Verification interrupted")
            box.capacity = box.check_vm()
            yield box
            state = identity(box.path, box.id)["State"]
            if state["Status"] != "running" or state["OOMKilled"]:
                raise Blocked("Sandbox lost before verification completed")
        finally:
            for s in signals:
                signal.signal(s, defer)
            try:
                if box.path.exists():
                    release(box.path, current=box.id)
                if managed():
                    raise Blocked("Unexpected managed resources; left untouched")
            except Exception as error:
                raise Blocked(f"Cleanup not verified; keep {box.path.name} and retry: {error}") from error
            finally:
                for s in signals:
                    signal.signal(s, previous[s])
        if pending:
            raise Blocked("Verification interrupted")


if __name__ == "__main__":
    start = time.monotonic()
    try:
        with verification() as sandbox:
            print(sandbox.path.stem, sandbox.capacity, sandbox.run("pg_config", "--version"))
        print(f"Resource check and cleanup passed in {time.monotonic() - start:.2f}s")
    except (Blocked, OSError, ValueError) as failure:
        sys.exit(str(failure))
