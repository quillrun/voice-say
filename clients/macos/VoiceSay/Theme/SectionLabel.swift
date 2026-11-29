// SectionLabel — the one section eyebrow ("TEXT", "UP NEXT", …) on the
// TypeScale.

import SwiftUI

struct SectionLabel: View {
    let text: String
    var tone: Color = Tokens.dim

    var body: some View {
        HStack(spacing: Spacing.xs) {
            Text(text)
                .font(TypeScale.eyebrow)
                .kerning(TypeScale.eyebrowKerning)
        }
        .foregroundStyle(tone)
    }
}
