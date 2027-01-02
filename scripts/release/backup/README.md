# Local macOS production backup helper

For an explicitly authorized release only. This is not a migration, restore,
upload or deployment tool. It does not replace [release safety](../../../docs/release-safety.md).
A merge does not authorize installation, enrollment or a production backup.

## One-time owner setup (not part of testing)

Use a trusted, unlocked owner session on the Mac. Requires Apple silicon,
Apple Command Line Tools (Swift, codesign), the macOS diskutil image interface
and Docker Desktop at its default location. Tested on macOS 27.2.1.
Inspect the reviewed source before installing. Use the same signed executable
for subsequent releases; never run through sudo or give a shell, Node or the
security command blanket Keychain access.

1. Store a new, strong, unique encryption password in the owner's independent
   password manager. Confirm access from another device. Keep it separate
   from the database password and the images. Use at least 20 printable ASCII
   characters for encryption; both entries must fit in 128 UTF-8 bytes.
2. Obtain the public Supabase pooler CA from the trusted project configuration.
   Verify its SHA-256 against the pin below. Never substitute a downloaded
   server leaf certificate or disable TLS verification. The local Docker
   image must already be available; the helper will not pull another version.
3. From the reviewed repository root run these commands once. Set
   `CM_PUBLIC_CA` to the absolute path of the **public certificate** only.
   Stop on any error; never overwrite an installed binary.

```sh
set -eu
umask 077
cm_store="$HOME/Library/Application Support/CellarManager/ReleaseBackups"
mkdir -p -m 700 "$cm_store"
test ! -e "$cm_store/cm-backup"
test ! -e "$cm_store/server-ca.crt"
test "$(shasum -a 256 "$CM_PUBLIC_CA" | cut -d' ' -f1)" = 700723581420dd1ac98fd7e9ac529f0ef210eadcaf87fc868a3ad7d114c2f3b7
install -m 600 "$CM_PUBLIC_CA" "$cm_store/server-ca.crt"
docker image inspect --format '{{.Id}}' public.ecr.aws/supabase/postgres@sha256:6942962433a569e87f228b4d4ab7e11db5deca64e43babb3a038443ad6c4f1bb
/bin/sh scripts/release/backup/build.sh production "$cm_store/cm-backup"
"$cm_store/cm-backup" configure
```

4. The owner alone enters and confirms the **encryption password** and then
   the **PostgreSQL database password**, not the app login, in native secure
   fields. Never send these through chat, an agent, command arguments, a
   recorded session or environment variables. Enrollment creates two local
   login Keychain items and selects their version only after both read back.
   Record the non-secret UUID from `current` with the recovery password.

The two-step dialog follows the Mac's preferred language (French, otherwise
English). Use Tab / Shift-Tab between fields, Command-V to paste, Return to
submit, and Escape to cancel. A validation error stays on the same step and
focuses the field to correct. Cancelling either step writes no credentials.
Enrollment checks local storage, not the database login.

Local ad-hoc signing (`codesign -s -` with hardened runtime) needs neither a
paid Apple Developer subscription nor a signing certificate. It binds access
to this executable, not to an organization. It is not for distribution.
[File Keychain ACLs](https://developer.apple.com/documentation/security/access-control-lists)
are intentional: the older Mac file-Keychain API supports a local trusted
application list without shared entitlements. It emits deprecation warnings;
retest on macOS upgrades. Never grant access to all applications.

**Rotation:** rerun `configure` privately with the new pair after changing
the relevant password. The new version does not overwrite earlier entries.
Keep old encryption passwords for the life of their images. Retire obsolete
database entries through Keychain Access when no longer needed. Rebuilding
or replacing the signed helper can require new enrollment; never relax an
old ACL to make the new binary work.

**Independent recovery:** retain the image, its digest and the corresponding
password separately. On another trusted Mac, use Disk Utility to open the
image read-only with the saved encryption password. Compare the image and
`production.dump` hashes with independently retained evidence. No database
password or helper is required to decrypt. Follow the isolated recovery
procedure and eject normally. Never execute SQL from an untrusted archive.

## Routine operator use

After explicit authorization, invoke the installed binary directly. No owner
Terminal commands or interactive Keychain prompts are expected. The only
inputs are the verb and, where required, a run UUID:

```sh
cm_backup="$HOME/Library/Application Support/CellarManager/ReleaseBackups/cm-backup"
"$cm_backup" create
"$cm_backup" open "$CM_RUN_ID"
# Keep the mount only while reading the dump for recovery checks or preflight.
"$cm_backup" close "$CM_RUN_ID"
```

- `create` allocates a private UUID directory, creates a 512 MiB APFS AES-256
  image, verifies encryption and attachment, then streams one custom-format
  pg_dump directly into it. The six required schemas are public, private,
  auth, storage, capture_guard and supabase_migrations. A full decode with
  pg_restore to a null sink, SHA-256 checks and confirmed detach precede
  `receipt.json`. No image or prior receipt is replaced.
- `open` verifies the image hash, unlocks only that run at its fixed read-only
  mount, rechecks the dump and prints its absolute path and SHA-256. Use that
  actual `mounted/production.dump` path, **not the DMG**, for existing
  preflight. Reopen for promotion if necessary. Never modify the creation
  receipt. Its `restorationVerified` is always false. Only a separate verified
  isolated restoration, with ledger, permissions and protected data checks,
  can support a release attestation. Record actual restore time, project,
  serving/candidate SHA pair, replay and other evidence outside Git.
- `close` verifies the exact image and mount, never forces ejection and checks
  for lingering attachments. Close after every use, including preflight errors.
  If busy, close this run's readers, leave the mounted directory in Terminal,
  and retry `close`. On interruption, use the printed UUID. If the mount is
  missing but a device is attached, identify the exact image path in Disk
  Utility or `hdiutil info` and eject only that device normally. Do not retry
  creation until the prior process has stopped and its image is detached.
  An incomplete run, malformed receipt, failed hash, locked Keychain or
  unavailable Docker is a stop, never evidence of recovery. Preserve the
  previous archive, resolve the failure and create a fresh run.
- This is a local logical snapshot only. It does not capture Storage object
  bytes, cluster roles, hosted settings or offline queues. Existing off-site,
  retention, verification and release requirements remain separate.

## Trust boundary and repeatable acceptance

The local Mac account, Apple system tools and Docker Desktop including its VM
are trusted. A hostile administrator or compromised host is outside this model.
The signed Docker CLI and the local socket peer are checked. The client image,
TLS root digest, pooler, project, user, port and schemas are fixed. Passwords
use private stdin pipes; the database password transits local Docker, never
Docker argv, environment or logs. Only the public CA is bind-mounted. Neither
the image nor the backup volume is shared with Docker. Checksums alongside
the archive detect accidental damage, not hostile replacement of both files.

Run `/bin/sh scripts/release/backup/tests/enrollment.sh` in an unlocked Mac
session. Leave the test windows in front and do not enter anything. This
drives the actual AppKit panels in French and English with in-process key
events, a private pasteboard and disposable file Keychains. It checks focus,
typing, paste, correction, cancellation and credential read-back. The printed
temporary directory contains window-only captures taken **before** input,
after checking that both secure fields and their editors are empty.

Separately, run `node scripts/release/backup/acceptance.mjs` with the pinned
image present. It compiles both variants but runs only the synthetic one:
a disposable file Keychain, random credentials, a TLS PostgreSQL fixture
without external networking and no production connection. This is separate
from Linux CI. It checks access denial, two changing snapshots, schema scope,
read-only access, busy detach, corruption, interruption during a live export,
failed connection and prior backup preservation. Inspect the printed scratch
directory if a check fails. The test removes only its dedicated container.
