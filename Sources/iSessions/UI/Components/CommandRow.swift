import SwiftUI
import AppKit

enum Clipboard {
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

/// Copies `text` and says so for a moment.
struct CopyButton: View {
    let text: String
    var title = "Copiar"

    @State private var copied = false

    var body: some View {
        Button(copied ? "Copiado" : title) {
            Clipboard.copy(text)
            copied = true
            Task {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                copied = false
            }
        }
    }
}

/// A command to run in the Terminal, shown whole, with a button that copies it. The app never
/// runs it.
struct CommandRow: View {
    let command: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(command)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            CopyButton(text: command)
                .controlSize(.small)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Theme.track)
        )
    }
}
