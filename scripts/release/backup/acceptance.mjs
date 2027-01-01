// Manual macOS integration test. Never uses the production binary, login
// Keychain, network, production certificate, database or backup directory.
import assert from "node:assert/strict"
import { spawn, spawnSync } from "node:child_process"
import { once } from "node:events"
import { setTimeout as sleep } from "node:timers/promises"
import { createHash } from "node:crypto"
import { closeSync, existsSync, mkdirSync, mkdtempSync, openSync, readFileSync, statSync, unlinkSync, writeFileSync, writeSync } from "node:fs"
import { fileURLToPath } from "node:url"

const base = mkdtempSync("/private/tmp/cm-backup-test-")
const root = base + "/synthetic"
const helper = base + "/backup"
const fixture = "cm-backup-" + base.split("/").at(-1).toLowerCase()
const docker = "/Applications/Docker.app/Contents/Resources/bin/docker"
const image = "public.ecr.aws/supabase/postgres@sha256:6942962433a569e87f228b4d4ab7e11db5deca64e43babb3a038443ad6c4f1bb"
const cwd = fileURLToPath(new URL(".", import.meta.url))
function checkSecret(value) {
  if (value.includes("CM-KC-TEST-")) throw Error("Synthetic secret exposed")
}
const run = (binary, args, expected = 0, options = {}) => {
  const result = spawnSync(binary, args, { cwd, encoding: "utf8", timeout: 150_000, ...options })
  checkSecret(result.stdout + result.stderr)
  // No copying arbitrary tool output into logs, even in tests.
  if (result.status !== expected) {
    if (binary === helper || binary === helper + "-denied") console.log(result.stdout)
    throw Error(binary + " unexpected exit: " + (result.signal || result.status))
  }
  return result.stdout.trim()
}
const dockerOptions = ["--config", "/var/empty", "--host", "unix://" + process.env.HOME + "/.docker/run/docker.sock"]
const dk = (...args) => run(docker, [...dockerOptions, ...args])
const exec = (...args) => dk("exec", "--user", "postgres", fixture, ...args)
const check = (args, match, status = 0) => {
  const output = run(helper, args, status)
  assert.match(output, match)
  return output
}
const idOf = output => output.match(/Run: ([A-F0-9-]{36})/)[1]
const disk = id => root + "/" + id + "/archive.dmg"
const receipt = id => root + "/" + id + "/receipt.json"
const mounted = id => root + "/" + id + "/mounted"
const sha = path => createHash("sha256").update(readFileSync(path)).digest("hex")
const closed = id => {
  assert.equal(statSync(mounted(id)).dev, statSync(root).dev)
  assert(!run("/usr/bin/hdiutil", ["info", "-plist"]).includes(disk(id)))
}
const assertSafeFailure = output => {
  const id = idOf(output)
  closed(id)
  assert(!existsSync(receipt(id)))
}
console.log("Synthetic run directory:", base)
mkdirSync(root, { mode: 0o700 })
run("/bin/sh", ["build.sh", "production", base + "/compile-only"])
run("/bin/sh", ["build.sh", "synthetic", helper])
check(["create"], /Missing credentials/, 1)
check(["configure"], /Configured/)
console.log("PASS missing setup and isolated enrollment")
let container
try {
  container = dk("run", "-d", "--pull=never", "--network=none", "--log-driver=none",
    "--user=postgres", "--tmpfs", "/fixture:rw,mode=0700,uid=100,gid=101",
    "--name", fixture, "--entrypoint", "/bin/sh", image, "-c", "exec sleep 1800")
  assert.match(container, /^[0-9a-f]{64}$/)
  exec("/bin/sh", "-ec", "umask 077; /nix/store/*-openssl-*-bin/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj /CN=localhost -addext subjectAltName=DNS:localhost -keyout /fixture/key -out /fixture/ca.crt")
  writeFileSync(root + "/server-ca.crt", exec("cat", "/fixture/ca.crt") + "\n", { mode: 0o600 })
  run("/bin/cp", [helper, helper + "-denied"])
  run("/usr/bin/codesign", ["--force", "-s", "-", "--options", "runtime", "--identifier",
    "local.cellarmanager.backup.denied", helper + "-denied"])
  for (const command of ["initialize-fixture", "create"]) {
    assert.match(run(helper + "-denied", [command], 1), /Keychain access denied/)
  }
  console.log("PASS refused a differently signed reader for both secrets")
  run(helper, ["initialize-fixture"])
  exec("pg_ctl", "-D", "/fixture/db", "-l", "/fixture/db.log", "-w", "-o",
    "-k /fixture -c listen_addresses=localhost -c ssl=on -c ssl_cert_file=/fixture/ca.crt -c ssl_key_file=/fixture/key", "start")
  const query = sql => exec("psql", "-h", "/fixture", "-XAtq", "-v", "ON_ERROR_STOP=1", "-c", sql)
  query("create schema private; create schema auth; create schema storage; create schema capture_guard; create schema supabase_migrations; create table public.fixture as select i from generate_series(1,10000) i")
  const schemas = ["public", "private", "auth", "storage", "capture_guard", "supabase_migrations"]
  for (const schema of [...schemas, "excluded"]) {
    if (schema === "excluded") query("create schema excluded")
    query("create table " + schema + ".marker (n int)")
  }
  const create = () => {
    const id = idOf(check(["create"], /Isolated restoration still required/))
    const metadata = readFileSync(receipt(id), "utf8")
    checkSecret(metadata)
    const record = JSON.parse(metadata)
    assert.equal(record.run, id)
    assert.equal(record.restorationVerified, false)
    assert.equal(record.project, "synthetic")
    closed(id)
    assert.equal(sha(disk(id)), record.imageSHA256)
    console.log("PASS encrypted backup", id)
    return id
  }
  const first = create()
  const original = sha(disk(first))
  query("insert into public.fixture values (10001)")
  const second = create()
  assert.notEqual(first, second)
  const open = id => {
    check(["open", id], /Read-only archive/)
    const path = mounted(id) + "/production.dump"
    assert.equal(sha(path), JSON.parse(readFileSync(receipt(id))).sha256)
    assert.throws(() => openSync(path, "r+"), { code: "EROFS" })
    const sql = run(docker, [...dockerOptions, "exec", "-i", "--user", "postgres", fixture, "pg_restore",
      "--exit-on-error", "--file=-"], 0, { input: readFileSync(path) })
    for (const schema of schemas) assert(sql.includes("CREATE TABLE " + schema + ".marker"))
    assert(!sql.includes("excluded.marker"))
    assert.equal(sql.match(/^\d+$/gm)?.length, id === first ? 10000 : 10001)
    return path
  }
  const path = open(first)
  const fd = openSync(path, "r")
  try {
    check(["close", first], /Safe detach/, 1)
    assert.notEqual(statSync(mounted(first)).dev, statSync(root).dev)
  } finally { closeSync(fd) }
  check(["close", first], /^$/)
  closed(first)
  console.log("PASS read-only reopening, busy refusal and safe detach")
  open(second)
  check(["close", second], /^$/)
  const bad = openSync(disk(second), "r+")
  writeSync(bad, Buffer.from("damage"), 0, 6, 1024)
  closeSync(bad)
  check(["open", second], /checksum mismatch/, 1)
  closed(second)
  console.log("PASS damaged image rejected")
  writeFileSync(root + "/truncate", "")
  assertSafeFailure(check(["create"], /Archive decoding failed/, 1))
  unlinkSync(root + "/truncate")
  console.log("PASS truncated PGDMP rejected")
  // Hold a synthetic table lock and interrupt the helper only after pg_dump
  // has authenticated and reached the export, not during disk creation.
  dk("exec", "-d", "--user", "postgres", fixture, "psql", "-h", "/fixture",
    "-c", "begin; lock table public.fixture in access exclusive mode; select pg_sleep(120); rollback")
  const child = spawn(helper, ["create"], { cwd, timeout: 90_000 })
  let log = ""
  for (const stream of [child.stdout, child.stderr]) stream.on("data", data => { log += data })
  const end = once(child, "close")
  const deadline = Date.now() + 60_000
  let waiting = false
  while (Date.now() < deadline && child.exitCode === null) {
    if (query("select count(*) from pg_stat_activity join pg_stat_ssl using(pid) where ssl and application_name='pg_dump' and wait_event_type='Lock'") === "1") {
      waiting = true
      break
    }
    await sleep(250)
  }
  child.kill("SIGTERM")
  const [code] = await end
  checkSecret(log)
  assert(waiting)
  assert.equal(code, 1)
  assert.match(log, /interrupted/)
  assertSafeFailure(log)
  console.log("PASS interrupted live pg_dump: no receipt, closed image")
  exec("pg_ctl", "-D", "/fixture/db", "-w", "stop")
  assertSafeFailure(check(["create"], /PostgreSQL export failed/, 1))
  assert.equal(sha(disk(first)), original)
  open(first)
  check(["close", first], /^$/)
  console.log("PASS failed connection and preservation of previous archive")
} finally {
  if (container && /^[0-9a-f]{64}$/.test(container)) dk("rm", "-fv", container)
}
