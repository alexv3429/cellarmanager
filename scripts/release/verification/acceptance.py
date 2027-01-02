"""Synthetic macOS acceptance only. Never opens a backup or connects to a server."""
from contextlib import contextmanager
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time
from unittest.mock import patch
import uuid

import resources as r


@contextmanager
def expect(message):
    try:
        yield
    except r.Blocked as error:
        if message not in str(error):
            raise
    else:
        raise AssertionError(f"Expected failure: {message}")


def snapshot(control):
    record = json.loads(r.docker("inspect", "--type=container", control))[0]
    state = record["State"]
    assert state["Running"] and record["Id"] == control
    return control, record["Name"], state["StartedAt"], state["Pid"], record["RestartCount"]


def fixture(box):
    box.run("initdb", "-D", "/verify/data", "-A", "trust", "--no-locale")
    box.run("pg_ctl", "-D", "/verify/data", "-w", "-l", "/verify/log", "-o",
            "-k /verify -c listen_addresses='' -c shared_preload_libraries=''", "start")
    assert box.run("psql", "-h", "/verify", "-XAtq", "-v", "ON_ERROR_STOP=1",
                   "-d", "postgres", "-c",
                   "create table sample as select i from generate_series(1,100000) i;"
                   "select count(*) from sample") == "100000"
    box.run("pg_ctl", "-D", "/verify/data", "-w", "-m", "smart", "stop")
    peak = int(box.run("cat", "/sys/fs/cgroup/memory.peak"))
    cpu = int(box.run("cat", "/sys/fs/cgroup/cpu.stat").split()[1])
    print(f"  {box.capacity}, peak={peak/r.MIB:.2f} MiB, cpu={cpu/1e6:.2f}s", flush=True)


def exercise(root, control):
    initial = snapshot(control)
    @contextmanager
    def case(name):
        start = time.monotonic()
        yield
        assert not r.managed() and not list(root.glob("*.cid"))
        assert initial == snapshot(control)
        print(f"PASS {name}: {time.monotonic()-start:.2f}s, clean, control unchanged", flush=True)

    for name in ("cold", "repeat"):
        with case(name), r.verification(root) as box:
            fixture(box)

    with case("command failure"), expect("failed during exec"), r.verification(root) as box:
        box.run("false")
    with case("timeout"), expect("timed out"), r.verification(root) as box:
        box.run("sleep", "30", timeout=0.25)
    with case("SIGTERM"), expect("interrupted"), r.verification(root):
        os.kill(os.getpid(), signal.SIGTERM)
    with case("insufficient VM memory"), expect("Docker available memory"):
        with patch.object(r.Sandbox, "run", return_value=f"1024\n9999999\n{r.MEMORY}\n0"):
            with r.verification(root):
                raise AssertionError("Low-memory run admitted")

    def child(mode):
        subprocess.run([sys.executable, "-B", __file__, mode, str(root)], timeout=55, check=True)

    with case("concurrent verifier"), r.verification(root) as box:
        child("contend")
        assert box.run("id", "-un") == "postgres"

    with case("abrupt exit with active work"):
        child("abandon")
        with expect("still busy"), r.verification(root):
            raise AssertionError("Reclaimed a busy container")
        # Wait only for this known disposable workload to become idle.
        abandoned, = r.containers()
        deadline = time.monotonic() + 10
        while len(r.docker("top", abandoned, "-eo", "pid,comm").splitlines()) > 3:
            assert time.monotonic() < deadline
            time.sleep(0.1)
        with r.verification(root) as box:
            assert box.id != abandoned

    with case("denied stop and retry"):
        original = r.docker
        def deny_stop(*args, **kwargs):
            if args[0] == "stop":
                raise r.Blocked("Injected refusal")
            return original(*args, **kwargs)
        with expect("Cleanup not verified"), patch.object(r, "docker", deny_stop):
            with r.verification(root) as box:
                pass
        assert box.path.exists() and r.containers() == {box.id}
        with r.verification(root) as replacement:
            assert replacement.id != box.id


def acceptance():
    r.host_check(Path(tempfile.gettempdir()))
    assert not r.managed(), "Existing managed resources: stop before testing"
    root = Path(tempfile.mkdtemp(prefix="cm-resource-test-"))
    print(f"Synthetic registry: {root}", flush=True)
    name = "cm-independent-control-" + uuid.uuid4().hex
    control = r.docker("run", "-d", "--rm", "--pull=never", "--network=none",
                       "--log-driver=none", "--read-only", "--name", name,
                       "--user=postgres", "--entrypoint", "/bin/sh", r.IMAGE,
                       "-ec", "exec sleep 600")
    try:
        exercise(root, control)
    finally:
        if snapshot(control)[1] == "/" + name:
            r.docker("stop", "--timeout=10", control, timeout=20)
        if not list(root.glob("*.cid")):
            (root / "lock").unlink(missing_ok=True)
            root.rmdir()


if __name__ == "__main__":
    if not __debug__:
        sys.exit("Run acceptance with assertions enabled")
    if len(sys.argv) == 1:
        acceptance()
    elif sys.argv[1] == "contend":
        with expect("Another verification"), r.verification(Path(sys.argv[2])):
            raise AssertionError("Concurrent run admitted")
    elif sys.argv[1] == "abandon":
        with r.verification(Path(sys.argv[2])) as interrupted:
            r.docker("exec", "-d", interrupted.id, "sleep", "5")
            os._exit(0)  # Simulate uncatchable parent loss.
