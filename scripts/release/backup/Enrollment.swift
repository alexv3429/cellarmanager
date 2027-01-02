import AppKit

// Command-line accessory apps have no Edit menu. Keep the shortcuts local
// to the active secure editor; never provide copy or cut actions.
final class EnrollmentPanel: NSPanel, NSTextFieldDelegate {
    private let encryption: Bool
    private let french = Locale.preferredLanguages.first?.hasPrefix("fr") == true
    private let password = NSSecureTextField()
    private let confirmation = NSSecureTextField()
    private let feedback = NSTextField(wrappingLabelWithString: "")
    private var previous: Data?
    private var accepted: Data?

    private func local(_ en: String, _ fr: String) -> String { french ? fr : en }

    init(_ purpose: Credentials.Purpose) {
        encryption = purpose == .encryption
        super.init(contentRect: NSRect(x: 0, y: 0, width: 540, height: 416),
                   styleMask: [.titled], backing: .buffered, defer: false)
        title = local("CellarManager · Production backup", "CellarManager · Sauvegarde de production")
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        let body = contentView!
        func label(_ text: String, _ size: CGFloat, _ weight: NSFont.Weight) -> NSTextField {
            let item = NSTextField(wrappingLabelWithString: text)
            item.font = .systemFont(ofSize: size, weight: weight)
            return item
        }
        let step = label(encryption ? local("Step 1 of 2", "Étape 1 sur 2") :
                         local("Step 2 of 2", "Étape 2 sur 2"), 12, .semibold)
        step.textColor = .secondaryLabelColor
        let heading = label(encryption
            ? local("Backup encryption", "Chiffrement des sauvegardes")
            : local("PostgreSQL database", "Base de données PostgreSQL"), 22, .bold)
        let instructions = label(encryption
            ? local("Choose a unique password (20–128 printable ASCII characters). Save a recovery copy in your password manager before continuing.",
                    "Choisissez un mot de passe unique (20 à 128 caractères ASCII imprimables). Conservez une copie dans votre gestionnaire de mots de passe avant de continuer.")
            : local("Enter the database password for cellarmanager-v02-dev. Do not use the app login or your backup encryption password.",
                    "Utilisez le mot de passe de la base cellarmanager-v02-dev, et non celui du compte CellarManager ni celui du chiffrement."), 14, .regular)
        let first = label(encryption ? local("Encryption password", "Mot de passe de chiffrement")
                          : local("Database password", "Mot de passe de la base"), 13, .semibold)
        let second = label(local("Confirm password", "Confirmer le mot de passe"), 13, .semibold)
        feedback.font = .systemFont(ofSize: 13, weight: .medium)
        feedback.textColor = .systemRed
        for (field, caption) in [(password, first), (confirmation, second)] {
            field.setAccessibilityLabel(caption.stringValue)
            field.controlSize = .large
            field.font = .systemFont(ofSize: 16)
            field.bezelStyle = .roundedBezel
            field.delegate = self
        }
        let cancel = NSButton(title: local("Cancel", "Annuler"), target: self, action: #selector(cancelOperation(_:)))
        cancel.keyEquivalent = "\u{1b}"
        let next = NSButton(title: encryption ? local("Continue", "Continuer") : local("Save", "Enregistrer"),
                            target: self, action: #selector(submit))
        next.keyEquivalent = "\r"
        let actions = NSStackView(views: [cancel, next])
        actions.spacing = 12

        // Pin both edges, not just the container's width: an empty secure
        // text field has no useful intrinsic width on some macOS versions.
        var top = body.topAnchor
        for (item, gap): (NSView, CGFloat) in [(step, 22), (heading, 4), (instructions, 8),
            (first, 20), (password, 6), (second, 16), (confirmation, 6), (feedback, 10), (actions, 8)] {
            body.addSubview(item)
            item.translatesAutoresizingMaskIntoConstraints = false
            item.topAnchor.constraint(equalTo: top, constant: gap).isActive = true
            item.trailingAnchor.constraint(equalTo: body.trailingAnchor, constant: -26).isActive = true
            if item !== actions {
                item.leadingAnchor.constraint(equalTo: body.leadingAnchor, constant: 26).isActive = true
            }
            top = item.bottomAnchor
        }
        NSLayoutConstraint.activate([
            body.widthAnchor.constraint(equalToConstant: 540),
            password.heightAnchor.constraint(greaterThanOrEqualToConstant: 34),
            confirmation.heightAnchor.constraint(greaterThanOrEqualToConstant: 34),
            feedback.heightAnchor.constraint(greaterThanOrEqualToConstant: 36),
            actions.bottomAnchor.constraint(equalTo: body.bottomAnchor, constant: -22)
        ])
        body.layoutSubtreeIfNeeded()
        setContentSize(body.fittingSize)
        autorecalculatesKeyViewLoop = false
        initialFirstResponder = password
        password.nextKeyView = confirmation
        confirmation.nextKeyView = next
        next.nextKeyView = cancel
        cancel.nextKeyView = password
    }

    func prompt(differentFrom other: Data? = nil) throws -> Data {
        previous = other
        defer {
            _ = makeFirstResponder(nil)
            password.stringValue = ""
            confirmation.stringValue = ""
            accepted = nil
            previous = nil
            orderOut(nil)
        }
        center()
        makeKeyAndOrderFront(nil)
        makeFirstResponder(password)
        guard NSApp.runModal(for: self) == .OK, let result = accepted else {
            throw Stop(local("Configuration cancelled.", "Configuration annulée."))
        }
        return result
    }

    override func cancelOperation(_ sender: Any?) {
        NSApp.stopModal(withCode: .cancel)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           let editor = firstResponder as? NSTextView,
           editor === password.currentEditor() || editor === confirmation.currentEditor() {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "v":
                // Use a private board in the UI test, never the owner's clipboard.
                #if SYNTHETIC
                let board = testPasteboard
                #else
                let board = NSPasteboard.general
                #endif
                if let text = board.string(forType: .string) {
                    editor.insertText(text, replacementRange: editor.selectedRange())
                } else {
                    feedback.stringValue = local("No text to paste.", "Aucun texte à coller.")
                }
                return true
            case "a": editor.selectAll(nil); return true
            default: break
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    #if SYNTHETIC
    let testPasteboard = NSPasteboard.withUniqueName()
    #endif

    func controlTextDidChange(_ notification: Notification) {
        feedback.stringValue = ""
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertNewline(_:)): submit()
        case #selector(NSResponder.insertTab(_:)):
            if control === password { makeFirstResponder(confirmation) }
            else { selectNextKeyView(control) }
        case #selector(NSResponder.insertBacktab(_:)):
            if control === confirmation { makeFirstResponder(password) }
            else { selectPreviousKeyView(control) }
        case #selector(NSResponder.cancelOperation(_:)): cancelOperation(nil)
        default: return false
        }
        return true
    }

    private func reject(_ message: String, _ field: NSSecureTextField) {
        feedback.stringValue = message
        field.selectText(nil)
    }

    @objc private func submit() {
        // Commit the active field editor before reading the two controls.
        guard makeFirstResponder(nil) else { return }
        let bytes = Data(password.stringValue.utf8)
        if bytes.isEmpty {
            return reject(local("Enter a password.", "Saisissez un mot de passe."), password)
        }
        if encryption {
            switch Credentials.encryptionIssue(bytes) {
            case .invalidCharacter:
                return reject(local("Use only printable ASCII characters (space through ~).",
                                    "Utilisez uniquement des caractères ASCII imprimables (de l’espace à ~)."), password)
            case .invalidLength:
                return reject(local("Encryption requires 20–128 characters.",
                                    "Chiffrement : 20 à 128 caractères requis."), password)
            case nil: break
            }
        } else if bytes.count > 128 {
            return reject(local("The password exceeds 128 UTF-8 bytes.",
                                "Le mot de passe dépasse 128 octets en UTF-8."), password)
        } else if bytes.contains(where: { $0 < 32 }) {
            return reject(local("Remove line breaks and control characters.",
                                "Retirez les sauts de ligne et les caractères de contrôle."), password)
        }
        if bytes == previous {
            return reject(local("The database and encryption passwords must be different.",
                                "Les mots de passe de la base et du chiffrement doivent être différents."), password)
        }
        if confirmation.stringValue.isEmpty {
            return reject(local("Confirm your password.", "Confirmez votre mot de passe."), confirmation)
        }
        guard bytes == Data(confirmation.stringValue.utf8) else {
            return reject(local("The confirmation does not match. Enter it again.",
                                "La confirmation est différente. Saisissez-la de nouveau."), confirmation)
        }
        accepted = bytes
        NSApp.stopModal(withCode: .OK)
    }
}
