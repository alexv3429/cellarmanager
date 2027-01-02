import AppKit
import Security

// File Keychain is intentional: a local-only, per-executable ACL, not an
// iCloud item or an access group requiring a provisioning profile.
struct Credentials {
    enum Purpose: String { case database, encryption }
    enum EncryptionIssue { case invalidCharacter, invalidLength }

    static func encryptionIssue(_ bytes: Data) -> EncryptionIssue? {
        // Printable ASCII is one byte per character. Check the original bytes.
        guard bytes.allSatisfy({ (0x20...0x7E).contains($0) }) else { return .invalidCharacter }
        return (20...128).contains(bytes.count) ? nil : .invalidLength
    }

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

    func configure() throws -> UUID {
        let version = UUID()
        #if SYNTHETIC && !ENROLLMENT_TEST
        let encryption = Data(("CM-KC-TEST-IMAGE-" + UUID().uuidString).utf8)
        let database = Data(("CM-KC-TEST-DB-" + UUID().uuidString).utf8)
        #else
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.activate()
        let encryption = try EnrollmentPanel(.encryption).prompt()
        let database = try EnrollmentPanel(.database).prompt(differentFrom: encryption)
        #endif
        guard Self.encryptionIssue(encryption) == nil, encryption != database else {
            throw Stop("Use distinct passwords and 20–128 printable ASCII characters for encryption.")
        }
        try add(encryption, .encryption, version)
        try add(database, .database, version)
        guard try read(.database, version) == database, try read(.encryption, version) == encryption else {
            throw Stop("Keychain enrollment verification failed.")
        }
        return version
    }
}
