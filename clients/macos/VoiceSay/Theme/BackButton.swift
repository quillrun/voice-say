// BackButton — the accent-outlined "Back" control in the header of every
// full-window screen. Esc is the shortcut unless a layer above the screen
// (shortcuts sheet, voice picker) owns it.

import SwiftUI

struct BackButton: View {
    let action: () -> Void
    let escapeDisabled: Bool
    var horizontal: CGFloat = Spacing.md
    var vertical: CGFloat = Spacing.sm

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.xs) {
                Image(systemName: "chevron.left").font(.system(size: 12, weight: .semibold))
                Text("Back").font(.system(size: 12, weight: .semibold, design: .monospaced))
            }
            .foregroundStyle(Tokens.accent)
            .padding(.horizontal, horizontal).padding(.vertical, vertical)
            .overlay(RoundedRectangle(cornerRadius: Radius.sm).stroke(Tokens.accent.opacity(0.45)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(escapeDisabled ? nil : .cancelAction)
        .help("Back (Esc)")
    }
}
