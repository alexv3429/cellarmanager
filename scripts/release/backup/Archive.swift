import Foundation

struct Receipt: Codable {
    let run: UUID
    let credential: UUID
    let project: String
    let takenAt: Date
    let sha256: String
    let imageSHA256: String
    let restorationVerified: Bool
}

struct Archive {
    let id: UUID
    let dir: URL
    var imageFile: URL { dir.appendingPathComponent("archive.dmg") }
    var volume: URL { dir.appendingPathComponent("mounted") }
    var dump: URL { volume.appendingPathComponent("production.dump") }
    var receipt: URL { dir.appendingPathComponent("receipt.json") }

    init(_ run: UUID, new: Bool) throws {
        id = run
        dir = root.appendingPathComponent(run.uuidString)
        if new {
            guard mkdir(dir.path, 0o700) == 0, mkdir(volume.path, 0o700) == 0 else {
                throw Stop("Cannot reserve a unique private backup directory.")
            }
        }
        try checkDirectory(dir)
    }

    private func mounted() throws -> Bool {
        var parent = stat(), child = stat()
        guard lstat(dir.path, &parent) == 0, lstat(volume.path, &child) == 0,
              child.st_mode & S_IFMT == S_IFDIR else { throw Stop("Unsafe mount directory.") }
        return parent.st_dev != child.st_dev
    }

    private func imageInfo(_ arguments: [String]) throws -> [String: Any] {
        let listing = Pipe()
        var bytes = Data()
        let reader = listing.fileHandleForReading
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async {
            bytes = reader.readDataToEndOfFile()
            group.leave()
        }
        defer { try? listing.fileHandleForWriting.close() }
        try run("/usr/bin/hdiutil", arguments, "Image identification",
                output: listing.fileHandleForWriting, cleanup: true)
        try listing.fileHandleForWriting.close()
        guard group.wait(timeout: .now() + 5) == .success,
              let info = try PropertyListSerialization.propertyList(from: bytes, format: nil) as? [String: Any]
        else { throw Stop("Cannot read disk image metadata.") }
        return info
    }

    // An unmounted filesystem can still have an unlocked device.
    private func checkAttachment(expectMounted: Bool) throws {
        let info = try imageInfo(["info", "-plist"])
        guard let images = info["images"] as? [[String: Any]] else { throw Stop("Cannot check attachments.") }
        let matches = images.filter { $0["image-path"] as? String == imageFile.path }
        if !expectMounted && matches.isEmpty { return }
        guard expectMounted, matches.count == 1,
              let entities = matches[0]["system-entities"] as? [[String: Any]],
              entities.compactMap({ $0["mount-point"] as? String }) == [volume.path]
        else { throw Stop("Unexpected attachment for \(id). Inspect the exact image in Disk Utility.") }
    }

    func close() throws {
        if try mounted() {
            try checkAttachment(expectMounted: true)
            try run("/usr/bin/hdiutil", ["detach", volume.path], "Safe detach; close files and retry close \(id)",
                    cleanup: true)
        }
        guard try !mounted() else { throw Stop("Image still mounted; retry close \(id).") }
        try checkAttachment(expectMounted: false)
    }

    private func attach(_ password: Data, readOnly: Bool) throws {
        try regularFile(imageFile)
        guard try imageInfo(["isencrypted", "-plist", imageFile.path])["encrypted"] as? Bool == true
        else { throw Stop("Unencrypted disk image rejected.") }
        let flags = readOnly ? ["-readonly"] : []
        try run("/usr/bin/hdiutil", ["attach", "-stdinpass", "-nobrowse", "-noautoopen",
                                   "-owners", "off", "-mountpoint", volume.path] + flags + [imageFile.path],
                "Encrypted mount", secret: password + [0])
        var fs = statfs()
        guard try mounted(), statfs(volume.path, &fs) == 0, (fs.f_flags & UInt32(MNT_RDONLY) != 0) == readOnly else {
            throw Stop("Unexpected volume mount mode.")
        }
        try checkAttachment(expectMounted: true)
    }

    func create(_ credentials: Credentials, _ version: UUID) throws {
        let password = try credentials.read(.encryption, version)
        let database = try credentials.read(.database, version)
        let taken: Date
        let hash: String
        do {
            try run("/usr/sbin/diskutil", ["image", "create", "blank", "--encrypt", "--stdinpassphrase",
                                          "--size", "512MiB", "--volumeName", "CM-" + id.uuidString.prefix(8),
                                          "--fs", "APFS", imageFile.path],
                    "AES-256 image creation", secret: password + [10])
            guard chmod(imageFile.path, 0o600) == 0 else { throw Stop("Cannot protect image.") }
            try attach(password, readOnly: false)
            taken = Date()
            try exportDatabase(dump, password: database, parent: dir)
            #if SYNTHETIC
            // Exercise a damaged payload that still has the PGDMP header.
            if FileManager.default.fileExists(atPath: root.appendingPathComponent("truncate").path) {
                let damaged = try FileHandle(forWritingTo: dump)
                try damaged.truncate(atOffset: 512)
                try damaged.close()
            }
            #endif
            hash = try checkArchive(dump)
        } catch {
            try close()
            throw error
        }
        try close()
        let record = try Receipt(run: id, credential: version, project: project, takenAt: taken,
                                 sha256: hash, imageSHA256: digest(imageFile), restorationVerified: false)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard interrupted == 0 else { throw Stop("Interrupted before recording completion.") }
        try encoder.encode(record).write(to: receipt, options: .withoutOverwriting)
        print("Created \(id). Closed. Isolated restoration still required.")
    }

    func reopen(_ credentials: Credentials) throws {
        try regularFile(receipt)
        try regularFile(imageFile)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard try !mounted(), let data = try? Data(contentsOf: receipt),
              let record = try? decoder.decode(Receipt.self, from: data), record.run == id,
              record.project == project, !record.restorationVerified,
              try digest(imageFile) == record.imageSHA256 else {
            throw Stop("Image already open, incomplete, or checksum mismatch.")
        }
        try checkAttachment(expectMounted: false)
        let password = try credentials.read(.encryption, record.credential)
        do {
            try attach(password, readOnly: true)
            guard try checkArchive(dump) == record.sha256 else { throw Stop("Archive checksum mismatch.") }
            guard interrupted == 0 else { throw Stop("Interrupted during reopening.") }
        } catch {
            try close()
            throw error
        }
        print("Read-only archive: \(dump.path)\nSHA-256: \(record.sha256)\nRun close \(id) after verification.")
    }
}
