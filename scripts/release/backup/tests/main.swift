// In-process AppKit integration test: no global events, screen recording,
// login Keychain, real clipboard, database or production executable.
#if !SYNTHETIC || !ENROLLMENT_TEST
#error("Compile only with the disposable enrollment test target.")
#endif
import AppKit
import Security

struct Stop: Error {
    let message: String
    init(_ message: String) { self.message = message }
}
let root = Bundle.main.executableURL!.deletingLastPathComponent()
let french = CommandLine.arguments.contains("--french")
// Synthetic Apple-style 6-6-6 password; no access to the user's passwords.
let group = { String((0..<6).map { _ in "abcdefghijklmnopqrstuvwxyz".randomElement()! }) }
let encryption = [group().capitalized, group(), String(group().prefix(5)) + "7"].joined(separator: "-")
let longest = " " + String(repeating: "~", count: 126) + " "
let database = " é" + UUID().uuidString + "e\u{301} "
var stage = 0

func check(_ ok: Bool, _ label: String) {
    if !ok {
        print("FAIL stage \(stage): \(label)")
        exit(1)
    }
}

func snapshot(_ view: NSView, name: String, fields: [NSSecureTextField]) {
    // Capture only this application's empty content view, before any input.
    check(fields.count == 2 && fields.allSatisfy {
        $0.stringValue.isEmpty && ($0.currentEditor()?.string.isEmpty ?? true)
    }, "not empty; refusing capture")
    guard let frame = view.superview,
          let rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else { exit(1) }
    frame.cacheDisplay(in: frame.bounds, to: rep)
    guard let data = rep.representation(using: .png, properties: [:]) else { exit(1) }
    do { try data.write(to: root.appendingPathComponent(name + ".png"), options: .withoutOverwriting) }
    catch { check(false, "cannot save blank dialog") }
}

func exercise(_ panel: EnrollmentPanel) {
    let view = panel.contentView!
    let fields = view.subviews.compactMap { $0 as? NSSecureTextField }
        .sorted { $0.frame.midY > $1.frame.midY }
    check(fields.count == 2 && fields.allSatisfy {
        $0.frame.width >= 460 && $0.frame.height >= 32 && view.bounds.contains($0.frame)
    } && !fields[0].frame.intersects(fields[1].frame), "two distinct full-width input fields")
    check(fields[0].currentEditor() != nil, "initial focus")
    let labels = view.subviews.compactMap { $0 as? NSTextField }.filter { !($0 is NSSecureTextField) }
    let buttons = view.subviews.compactMap { $0 as? NSStackView }.first!.views.compactMap { $0 as? NSButton }
    let databaseStep = stage % 2 == 1
    let heading = databaseStep ? (french ? "Base de données PostgreSQL" : "PostgreSQL database")
                               : (french ? "Chiffrement des sauvegardes" : "Backup encryption")
    check(labels.contains { $0.stringValue == heading }, "credential type and locale")
    check(labels.contains { $0.stringValue == (french ? "Confirmer le mot de passe" : "Confirm password") },
          "persistent confirmation label")
    if stage < 2 { snapshot(view, name: databaseStep ? "database" : "encryption", fields: fields) }
    let board = panel.testPasteboard
    defer { board.clearContents(); board.releaseGlobally() }

    func key(_ value: String, _ code: UInt16 = 0, _ flags: NSEvent.ModifierFlags = []) {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
            context: nil, characters: value, charactersIgnoringModifiers: value,
            isARepeat: false, keyCode: code)!
        NSApp.sendEvent(event)
    }
    func type(_ sample: String) { for ch in sample { key(String(ch)) } }
    func paste(_ sample: String) {
        board.clearContents()
        check(board.setString(sample, forType: .string), "private pasteboard")
        key("a", 0, .command)
        key("v", 9, .command)
        board.clearContents()
        check(fields.contains { $0.currentEditor()?.string == sample }, "Cmd+V edit")
    }
    func error(_ en: String, _ fr: String, focus: Int) {
        check(NSApp.modalWindow === panel && labels.contains { $0.stringValue.contains(french ? fr : en) },
              "missing inline validation: " + en)
        check(fields[focus].currentEditor() != nil, "focus after correction")
    }
    if stage == 0 {
        buttons[1].performClick(nil)
        error("Enter a password", "Saisissez un mot de passe", focus: 0)
        for invalid in [String(repeating: "é", count: 10), encryption + "\u{1F}", encryption + "\u{7F}"] {
            paste(invalid)
            buttons[1].performClick(nil)
            error("Use only printable ASCII", "Utilisez uniquement", focus: 0)
        }
        key("a", 0, .command)
        let short = String(encryption.prefix(4))
        type(short)
        check(fields[0].currentEditor()?.string == short, "typed short value")
        key("\t", 48)
        check(fields[1].currentEditor() != nil, "Tab")
        type(short)
        buttons[1].performClick(nil)
        error("Encryption requires", "Chiffrement :", focus: 0)
        for count in [19, 129] {
            paste(String(repeating: "x", count: count))
            buttons[1].performClick(nil)
            error("Encryption requires", "Chiffrement :", focus: 0)
        }
        paste(longest)
        key("\t", 48)
        key("\u{19}", 48, .shift)
        check(fields[0].currentEditor() != nil, "Shift+Tab")
        key("\t", 48)
        paste(database)
        buttons[1].performClick(nil)
        error("does not match", "différente", focus: 1)
        check(fields[0].stringValue == longest, "first entry retained with spaces")
        paste(longest)
        buttons[1].performClick(nil)
    } else if stage == 1 {
        paste(database + "\u{1F}")
        buttons[1].performClick(nil)
        error("control characters", "caractères de contrôle", focus: 0)
        paste(String(repeating: "é", count: 65))
        buttons[1].performClick(nil)
        error("128 UTF-8 bytes", "128 octets", focus: 0)
        paste(longest)
        key("\t", 48)
        paste(longest)
        buttons[1].performClick(nil)
        error("must be different", "doivent être différents", focus: 0)
        key("\u{1b}", 53)
    } else {
        let sample = databaseStep ? database : encryption
        if databaseStep { paste(sample) } else { type(sample) }
        key("\t", 48)
        check(fields[1].currentEditor() != nil, "confirmation focus")
        buttons[1].performClick(nil)
        error("Confirm your password", "Confirmez votre mot de passe", focus: 1)
        if databaseStep { type(sample) } else { paste(sample) }
        check(fields[1].currentEditor()?.string == sample, "active editor")
        if databaseStep { key("\r", 36) } else { buttons[1].performClick(nil) }
    }
    stage += 1
}

func drive(_ keys: Credentials) throws -> UUID {
    var ready: NSWindow?
    var last: NSWindow?
    let timer = Timer(timeInterval: 0.3, repeats: true) { _ in
        guard let panel = NSApp.modalWindow as? EnrollmentPanel, panel.isKeyWindow, panel !== last else { return }
        // Let activation and the initial focus ring finish before a capture.
        if panel !== ready { ready = panel; return }
        last = panel
        exercise(panel)
    }
    RunLoop.current.add(timer, forMode: .modalPanel)
    defer { timer.invalidate() }
    return try keys.configure()
}

umask(0o077)
alarm(45)
check(encryption.utf8.count == 20 && longest.utf8.count == 128, "boundary fixture lengths")
for byte in UInt8.min...UInt8.max {
    let bytes = Data(repeating: 0x41, count: 19) + [byte]
    check((Credentials.encryptionIssue(bytes) == nil) == (0x20...0x7E).contains(byte),
          "printable ASCII, including space and tilde, excluding controls and DEL")
}
print("PASS encryption byte repertoire")
NSApplication.shared.appearance = NSAppearance(named: french ? .aqua : .darkAqua)
do {
    let keys = try Credentials(setup: true)
    do {
        _ = try drive(keys)
        check(false, "expected cancellation")
    } catch let error as Stop {
        check(stage == 2 && error.message == (french ? "Configuration annulée." : "Configuration cancelled."),
              "cancellation during second step")
    }
    var keychain: SecKeychain?
    let path = root.appendingPathComponent("test.keychain").path
    check(SecKeychainOpen(path, &keychain) == errSecSuccess, "disposable Keychain")
    let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecMatchSearchList: [keychain!]]
    check(SecItemCopyMatching(query as CFDictionary, nil) == errSecItemNotFound, "no writes on cancellation")
    print("PASS blank windows, focus, inline validation, cancellation before any Keychain writes")
    let id = try drive(keys)
    let first = try keys.read(.encryption, id)
    let second = try keys.read(.database, id)
    check(stage == 4 && first == Data(encryption.utf8) && second == Data(database.utf8), "read-back")
    print("PASS typing, private Cmd+V, Tab/backtab, click/Return, separate Keychain read-back")
} catch { check(false, "unexpected enrollment failure") }
