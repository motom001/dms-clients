import AblagoCore
import PDFKit
import SwiftUI

/// A PDF that opens only with a password. It is tried on this iPhone, before anything goes to Ablago.
@Observable
final class ProtectedPDF {
    let file: Data
    var password = "" { didSet { if password != oldValue { check() } } }
    /// Ablago keeps the password for the next document like this one.
    var isRemembered = false
    /// What the remembered password is for.
    var purpose: String
    private(set) var isRight = false
    private(set) var preview: UIImage?

    /// nil: the file is no PDF or opens without a password.
    init?(_ file: Data, name: String) {
        guard file.starts(with: Data("%PDF-".utf8)), let document = PDFDocument(data: file), document.isLocked else { return nil }
        self.file = file
        purpose = (name as NSString).deletingPathExtension
    }

    /// What Ablago gets: the typed password, or the wish to try those it has remembered.
    var answer: DocumentPassword {
        let name = purpose.trimmingCharacters(in: .whitespacesAndNewlines)
        return isRight ? .typed(password, rememberedAs: isRemembered && !name.isEmpty ? name : nil) : .remembered
    }

    /// The document, opened with the typed password.
    func open() -> PDFDocument? {
        guard let document = PDFDocument(data: file), document.unlock(withPassword: password) else { return nil }
        return document
    }

    private func check() {
        let document = password.isEmpty ? nil : open()
        isRight = document != nil
        preview = document?.page(at: 0)?.thumbnail(of: CGSize(width: 240, height: 320), for: .cropBox)
    }
}

/// The fields for it, in the share sheet, before filing and when opening.
struct PasswordForm: View {
    @Bindable var pdf: ProtectedPDF
    /// Left empty, Ablago tries the remembered ones.
    var mayBeEmpty = true

    var body: some View {
        Section {
            SecureField("password.field", text: $pdf.password)
                .textContentType(.password)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("pdfPassword")
            if pdf.isRight {
                HStack(spacing: 14) {
                    if let preview = pdf.preview {
                        Image(uiImage: preview).resizable().scaledToFit().frame(height: 96)
                            .overlay { Rectangle().stroke(.separator) }
                            .accessibilityHidden(true)
                    }
                    Label("password.right", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                }
                Toggle("password.remember", isOn: $pdf.isRemembered).accessibilityIdentifier("rememberPassword")
                if pdf.isRemembered { TextField("password.purpose", text: $pdf.purpose) }
            } else if !pdf.password.isEmpty {
                Label("password.wrong", systemImage: "lock").foregroundStyle(.secondary)
            }
        } header: {
            Label("password.title", systemImage: "lock.doc")
        } footer: {
            Text(pdf.isRemembered ? "password.remember.text" : mayBeEmpty ? "password.empty" : "password.where")
        }
    }
}

/// How it ended, in one sentence.
func passwordOutcome(_ opened: OpenedDocument?, _ answer: DocumentPassword) -> String {
    guard let opened, opened.isOpen else { return String(localized: "password.stays") }
    if let hint = opened.hint { return hint }
    return switch answer {
    case .remembered: String(localized: "password.knew")
    case .typed(_, let name): String(localized: name == nil ? "password.opened" : "password.remembered")
    }
}
