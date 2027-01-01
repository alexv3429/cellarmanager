import Foundation

let home = String(cString: getpwuid(getuid()).pointee.pw_dir)
#if SYNTHETIC
let root = Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("synthetic")
let fixture = "cm-backup-" + root.deletingLastPathComponent().lastPathComponent.lowercased()
let project = "synthetic"
#else
let root = URL(fileURLWithPath: home + "/Library/Application Support/CellarManager/ReleaseBackups")
let project = "sxdqcvnjtayfxinyospb"
#endif

func checkDirectory(_ dir: URL) throws {
    var s = stat()
    guard lstat(dir.path, &s) == 0, s.st_uid == getuid(), s.st_mode & S_IFMT == S_IFDIR,
          s.st_mode & 0o077 == 0, let resolved = realpath(dir.path, nil) else {
        throw Stop("Expected a private owner-only directory without symlinks.")
    }
    defer { free(resolved) }
    guard String(cString: resolved) == dir.path else { throw Stop("Redirected directory.") }
}

func execute(_ args: [String]) throws {
    umask(0o077)
    var limit = rlimit(rlim_cur: 0, rlim_max: 0)
    guard setrlimit(RLIMIT_CORE, &limit) == 0 else { throw Stop("Cannot disable core dumps.") }
    signal(SIGPIPE, SIG_IGN)
    for sig in [SIGINT, SIGHUP, SIGTERM] { signal(sig) { _ in interrupted = 1 } }
    try checkDirectory(root)
    let lock = open(root.appendingPathComponent("lock").path, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
    guard lock >= 0, flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw Stop("Backup helper busy.") }
    defer { close(lock) }
    let current = root.appendingPathComponent("current")
    if args == ["configure"] {
        let version = try Credentials(setup: true).configure()
        try Data(version.uuidString.utf8).write(to: current, options: .atomic)
        print("Configured separate credentials. No backup created.")
        return
    }
    if args.count == 2, let id = UUID(uuidString: args[1]), ["open","close"].contains(args[0]) {
        let archive = try Archive(id, new: false)
        if args[0] == "close" { return try archive.close() }
        try requireDocker()
        return try archive.reopen(Credentials(setup: false))
    }
    guard let text = try? String(contentsOf: current, encoding: .utf8), let version = UUID(uuidString: text) else {
        throw Stop("Missing credentials. Owner configuration required.")
    }
    try requireDocker()
    let keys = try Credentials(setup: false)
    #if SYNTHETIC
    if args == ["initialize-fixture"] {
        try run(docker, dockerOptions + ["exec","-i","--user","postgres",fixture,"initdb",
                "-D","/fixture/db","--auth-local=trust","--auth-host=scram-sha-256","--pwfile=/dev/stdin"],
                "Synthetic database initialization", secret: keys.read(.database, version) + [10])
        return
    }
    #endif
    guard args == ["create"] else { throw Stop("Use configure, create, open UUID or close UUID.") }
    let archive = try Archive(UUID(), new: true)
    FileHandle.standardOutput.write(Data("Run: \(archive.id)\n".utf8))
    try archive.create(keys, version)
}

do {
    try execute(Array(CommandLine.arguments.dropFirst()))
} catch let error as Stop {
    print("Stopped: \(error.message)")
    exit(1)
} catch {
    print("Stopped: local file or tool error. Check permissions, space and mounts.")
    exit(1)
}
