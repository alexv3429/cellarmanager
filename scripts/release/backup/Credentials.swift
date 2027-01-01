import AppKit
import Security

// File Keychain is intentional: a local-only, per-executable ACL, not an
// iCloud item or an access group requiring a provisioning profile.
struct Credentials {
    enum Purpose: String { case database, encryption }
    private let keychain: SecKeychain

    init(setup: Bool) throws {
        guard SecKeychainSetUserInteractionAllowed(false) == errSecSuccess else {
            throw Stop("Cannot disable interactive Keychain fallback.")
        }
        var chain: SecKeychain?
        #if SYNTHETIC
        let path = root.appendingPathComponent("test.keychain").path
        if setup {
            let random = Data(UUID().uuidString.utf8)
            let status = random.withUnsafeBytes {
                SecKeychainCreate(path, UInt32($0.count), $0.baseAddress, false, nil, &chain)
            }
            guard status == errSecSuccess else { throw Stop("Disposable Keychain creation failed (\(status)).") }
        }
        #else
        let path = home + "/Library/Keychains/login.keychain-db"
        #endif
        if chain == nil {
            guard SecKeychainOpen(path, &chain) == errSecSuccess else { throw Stop("Cannot open local Keychain.") }
        }
        guard let chain else { throw Stop("Keychain unavailable.") }
        keychain = chain
    }

    private func attributes(_ purpose: Purpose, _ version: UUID) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword,
         kSecAttrService: "CellarManager.backup.\(purpose.rawValue)",
         kSecAttrAccount: version.uuidString]
    }

    private func add(_ secret: Data, _ purpose: Purpose, _ version: UUID) throws {
        var access: SecAccess?
        let label = "CellarManager backup: \(purpose.rawValue) \(version.uuidString)"
        // A nil trusted list means only the creating executable, NOT all applications.
        guard SecAccessCreate(label as CFString, nil, &access) == errSecSuccess, let access else {
            throw Stop("Cannot restrict Keychain access.")
        }
        var attr = attributes(purpose, version)
        attr[kSecUseKeychain] = keychain
        attr[kSecAttrAccess] = access
        attr[kSecAttrLabel] = label
        attr[kSecValueData] = secret
        let status = SecItemAdd(attr as CFDictionary, nil)
        guard status == errSecSuccess else { throw Stop("Cannot add \(purpose.rawValue) credential (\(status)).") }
    }

    func read(_ purpose: Purpose, _ version: UUID) throws -> Data {
        var query = attributes(purpose, version)
        query[kSecMatchSearchList] = [keychain]
        query[kSecReturnData] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data, !data.isEmpty else {
            if status == errSecItemNotFound { throw Stop("Missing \(purpose.rawValue) credential.") }
            throw Stop("Keychain access denied or locked (\(status)).")
        }
        return data
    }

    #if !SYNTHETIC
    private func prompt(_ title: String) throws -> Data {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.activate()
        let dialog = NSAlert()
        dialog.messageText = title
        dialog.informativeText = "CellarManager · Production backup\nEnter and confirm. Store a separate recovery copy first."
        dialog.addButton(withTitle: "Continue")
        dialog.addButton(withTitle: "Cancel")
        let fields = [NSSecureTextField(), NSSecureTextField()]
        fields[0].placeholderString = "Password"
        fields[1].placeholderString = "Confirm password"
        let view = NSStackView(views: fields)
        view.orientation = .vertical
        view.frame = NSRect(x: 0, y: 0, width: 340, height: 60)
        dialog.accessoryView = view
        dialog.window.initialFirstResponder = fields[0]
        fields[0].nextKeyView = fields[1]
        defer { fields.forEach { $0.stringValue = "" } }
        guard dialog.runModal() == .alertFirstButtonReturn else { throw Stop("Configuration cancelled.") }
        let bytes = Data(fields[0].stringValue.utf8)
        guard !bytes.isEmpty, bytes.count <= 128, bytes == Data(fields[1].stringValue.utf8),
              !bytes.contains(where: { $0 < 32 }) else { throw Stop("Invalid or mismatched passwords.") }
        return bytes
    }
    #endif

    func configure() throws -> UUID {
        let version = UUID()
        #if SYNTHETIC
        let encryption = Data(("CM-KC-TEST-IMAGE-" + UUID().uuidString).utf8)
        let database = Data(("CM-KC-TEST-DB-" + UUID().uuidString).utf8)
        #else
        let encryption = try prompt("Backup encryption password")
        let database = try prompt("PostgreSQL database password (not the app login)")
        #endif
        guard encryption.count >= 20, encryption != database else {
            throw Stop("Use distinct passwords and at least 20 bytes for encryption.")
        }
        try add(encryption, .encryption, version)
        try add(database, .database, version)
        guard try read(.database, version) == database, try read(.encryption, version) == encryption else {
            throw Stop("Keychain enrollment verification failed.")
        }
        return version
    }
}
