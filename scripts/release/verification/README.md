# Isolated verification resources (macOS)

This is the resource boundary for a **local check**, not a restore or a
release attestation. It does not open a backup, read credentials, install
anything, or change [release safety](../../../docs/release-safety.md).
The [signed backup helper](../backup/README.md) is unchanged.

From the repo root, with local Docker Desktop already running and the
helper's exact PostgreSQL image cached:

```sh
python3 -B scripts/release/verification/resources.py
```

This checks capacity, starts an empty sandbox, reads the PostgreSQL tool
version and verifies cleanup. No server starts in the resource check.
For in-process verification code use `with verification() as box:` in the
main thread and `box.run("pg_config", "--version")` inside the block.
Check success **after** the block, not on first output. Commands run only
inside that sandbox, with bounded timeouts. Never put secrets in arguments.
Use stdin for streams; stdout is for small non-sensitive diagnostics only.
Do not pass through arbitrary scripts or attach an external client.

## Resource envelope

- The macOS memory pressure level must be normal. On a transient warning,
  wait at most 30 seconds; critical pressure blocks immediately. Check host
  filesystem space and the VM's own available memory and overlay space
  before admitting work. These are point-in-time checks, not reservations.
- Use the limits from the successful isolated verification: 510 MiB peak
  including tmpfs, about 1.94 CPU cores at peak, and a 247 MiB restored
  cluster. Require room for the whole tested 1,536 MiB cgroup envelope
  (about three times the observed peak). Cap at two CPUs, disable swap.
  The 1,152 MiB scratch ceiling is **inside** that budget, not extra RAM.
  Reserve an equivalent floor on each filesystem: sufficient headroom for
  one envelope even on a sparse Docker VM disk. This is a conservative
  low-disk guard, not a claim that the RAM-backed job writes 1,536 MiB to
  disk. Re-measure before using this envelope for substantially larger data.
- The Docker CLI signature, fixed user socket and local image digest
  are checked without pulling. No caller-supplied Docker context. No host
  mounts, ports, Docker log collection, additional networks or volumes.
  Scratch is a private tmpfs; no persistent database files. A separate
  container TTL of one hour bounds orphan lifetime, not SQL execution.

## Failure and interruption

An owner-only registry at `~/Library/Application Support/CellarManager/ReleaseVerification`
holds a stable advisory lock (not a PID file) and temporary UUID-named
Docker ID receipts. Docker also reserves the same container name atomically
across checkouts. Never remove the lock to resolve contention.

Normal completion, command errors, timeouts, SIGINT, SIGHUP and SIGTERM use
the same finalizer. A new run first checks for an abandoned receipt after
acquiring the lock. A full ID, execution label, name, image and isolation
configuration must agree. A running orphan must have only the expected init
and idle sleeper, with no active exec. A busy container, unexpected state,
unknown label owner or inconsistent receipt is a stop, never permission to
clean up by name. No action targets the pre-existing Supabase stacks.
Auto-removal and the sleeper deadline bound a running orphan even after
uncatchable process loss; a created but unstarted container needs the next
check. A crash before Docker writes the full ID may require manual inspection.

If cleanup cannot be verified, keep the receipt. Wait for any active work
to finish, make sure the same local Docker engine is available and retry the
resource check. Inspect unresolved IDs individually; never prune or force
removal. For capacity errors, retry when resources are available; the tool
does not adjust Docker settings or restart anything.

## Tests

`npm run release:test` runs offline guards on CI. Separately run
`python3 -B scripts/release/verification/acceptance.py` on macOS. It uses
a disposable registry, two independent 100,000-row synthetic clusters and
a separate running control. It exercises command failure, timeout, signal,
injected low VM capacity, lock contention, abrupt exit with active work,
and an injected stop failure with retry. It checks cleanup and the control's
identity, PID, start time and restart count after each case. No real backup,
hosted connection, Keychain item or mounted image is used.
