import Foundation
import Security
import CryptoKit

struct Stop: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

let docker = "/Applications/Docker.app/Contents/Resources/bin/docker"
let image = "public.ecr.aws/supabase/postgres@sha256:6942962433a569e87f228b4d4ab7e11db5deca64e43babb3a038443ad6c4f1bb"
let socketPath = home + "/.docker/run/docker.sock"
let dockerOptions = ["--config", "/var/empty", "--host", "unix://" + socketPath]
let schemas = ["public", "private", "auth", "storage", "capture_guard", "supabase_migrations"]
var interrupted: sig_atomic_t = 0

func digest(_ file: URL) throws -> String {
    let input = try FileHandle(forReadingFrom: file)
    defer { try? input.close() }
    var hash = SHA256()
    while let chunk = try input.read(upToCount: 1024 * 1024), !chunk.isEmpty {
        if interrupted != 0 { throw Stop("Interrupted while hashing.") }
        hash.update(data: chunk)
    }
    return hash.finalize().map { String(format: "%02x", $0) }.joined()
}

// A caller-supplied Docker context could intercept stdin. Use only the local
// Desktop socket and check its actual peer, not merely the CLI on disk.
func checkDesktopPeer() throws {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw Stop("Cannot check Docker Desktop.") }
    defer { close(fd) }
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    guard socketPath.utf8.count < MemoryLayout.size(ofValue: address.sun_path) else {
        throw Stop("Docker socket path too long.")
    }
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: socketPath.utf8) }
    let connected = withUnsafePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t($0.pointee.sa_len)) }
    }
    var pid: pid_t = 0, size = socklen_t(MemoryLayout<pid_t>.size)
    guard connected == 0, getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &size) == 0, pid > 0 else {
        throw Stop("Cannot connect to local Docker Desktop.")
    }
    var guest: SecCode?
    var rule: SecRequirement?
    let requirement = "anchor apple generic and certificate leaf[subject.OU] = \"9BNSXJN65R\""
    guard SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributePid: pid] as CFDictionary, [], &guest) == errSecSuccess,
          let guest, SecRequirementCreateWithString(requirement as CFString, [], &rule) == errSecSuccess,
          let rule, SecCodeCheckValidity(guest, [], rule) == errSecSuccess else {
        throw Stop("Docker Desktop server signature check failed.")
    }
}

func requireDocker() throws {
    try checkDesktopPeer()
    var code: SecStaticCode?
    var rule: SecRequirement?
    let requirement = "anchor apple generic and identifier \"docker\" and certificate leaf[subject.OU] = \"9BNSXJN65R\""
    guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: docker) as CFURL, [], &code) == errSecSuccess,
          let code, SecRequirementCreateWithString(requirement as CFString, [], &rule) == errSecSuccess,
          let rule, SecStaticCodeCheckValidity(code, [], rule) == errSecSuccess else {
        throw Stop("Docker Desktop CLI signature check failed.")
    }
}

// Never run a shell, inherit the caller's environment, or forward subprocess
// diagnostics. Password input is a private pipe, never a command argument.
func run(_ executable: String, _ arguments: [String], _ step: String, secret: Data? = nil,
         input: FileHandle? = nil, output: FileHandle? = nil, seconds: Int = 90,
         cleanup: Bool = false) throws {
    if !cleanup && interrupted != 0 { throw Stop("Interrupted before \(step).") }
    let task = Process()
    task.executableURL = URL(fileURLWithPath: executable)
    task.currentDirectoryURL = URL(fileURLWithPath: "/")
    task.arguments = arguments
    task.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": "/var/empty", "LC_ALL": "C"]
    let pipe = Pipe()
    task.standardInput = secret == nil ? (input ?? FileHandle.nullDevice) : pipe
    task.standardOutput = output ?? FileHandle.nullDevice
    task.standardError = FileHandle.nullDevice
    let done = DispatchSemaphore(value: 0)
    task.terminationHandler = { _ in done.signal() }
    try task.run()
    var writeFailed = false
    if let secret {
        do { try pipe.fileHandleForWriting.write(contentsOf: secret) } catch { writeFailed = true }
        try? pipe.fileHandleForWriting.close()
    }
    let deadline = DispatchTime.now() + .seconds(seconds)
    while done.wait(timeout: .now() + .milliseconds(150)) != .success {
        if DispatchTime.now() > deadline || (!cleanup && interrupted != 0) {
            if task.isRunning { task.terminate() }
            _ = done.wait(timeout: .now() + .seconds(10))
            throw Stop("\(step) interrupted or timed out. Check the run before retrying.")
        }
    }
    guard task.terminationStatus == 0, !writeFailed else {
        throw Stop("\(step) failed (exit \(task.terminationStatus)).")
    }
}

func pgClient(_ program: String, _ network: String) -> [String] {
    dockerOptions + ["run", "--rm", "--pull=never", "--log-driver=none", "--read-only",
                     "--cap-drop=ALL", "--security-opt=no-new-privileges", "--user", "postgres",
                     "--network", network, "-i", "--entrypoint", "/nix/var/nix/profiles/default/bin/" + program]
}

func regularFile(_ file: URL) throws {
    var st = stat()
    guard lstat(file.path, &st) == 0, st.st_mode & S_IFMT == S_IFREG, st.st_nlink == 1 else {
        throw Stop("Missing or unsafe file.")
    }
}

func exportDatabase(_ file: URL, password: Data, parent: URL) throws {
    let ca = root.appendingPathComponent("server-ca.crt")
    try regularFile(ca)
    #if SYNTHETIC
    let host = "localhost", username = "postgres", network = "container:" + fixture
    #else
    let host = "aws-0-eu-central-1.pooler.supabase.com", username = "postgres.sxdqcvnjtayfxinyospb"
    let network = "bridge"
    guard try digest(ca) == "700723581420dd1ac98fd7e9ac529f0ef210eadcaf87fc868a3ad7d114c2f3b7" else {
        throw Stop("Unexpected production CA certificate.")
    }
    #endif
    let args = pgClient("pg_dump", network) + [
        "--mount", "type=bind,source=\(ca.path),target=/server-ca.crt,readonly",
        "-e", "PGSSLMODE=verify-full", "-e", "PGSSLROOTCERT=/server-ca.crt",
        "-e", "PGCONNECT_TIMEOUT=15", image, "--host", host, "--port", "5432",
        "--username", username, "--dbname", "postgres", "--password", "--lock-wait-timeout=8s",
        "--format=custom", "--strict-names"
    ] + schemas.map { "--schema=" + $0 }
    let fd = open(file.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
    guard fd >= 0 else { throw Stop("Cannot create new archive (errno \(errno)).") }
    let out = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? out.close() }
    var disk = stat(), base = stat(), destination = stat()
    guard fstat(fd, &destination) == 0, lstat(parent.path, &base) == 0,
          lstat(file.deletingLastPathComponent().path, &disk) == 0,
          disk.st_dev == destination.st_dev, base.st_dev != destination.st_dev else {
        throw Stop("Archive is not on the mounted volume.")
    }
    try requireDocker()
    try run(docker, args, "PostgreSQL export", secret: password + [10], output: out, seconds: 1800)
    try out.synchronize()
    try out.close()
}

func checkArchive(_ file: URL) throws -> String {
    try regularFile(file)
    let handle = try FileHandle(forReadingFrom: file)
    defer { try? handle.close() }
    guard try handle.read(upToCount: 5) == Data("PGDMP".utf8), try handle.seekToEnd() >= 512 else {
        throw Stop("Missing or incomplete PostgreSQL archive.")
    }
    try handle.seek(toOffset: 0)
    // Decode the entire stream, without a database connection. Not a restore.
    try run(docker, pgClient("pg_restore", "none") + [image, "--exit-on-error", "--file=/dev/null"],
            "Archive decoding", input: handle, seconds: 900)
    return try digest(file)
}
