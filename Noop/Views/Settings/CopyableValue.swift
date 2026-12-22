import SwiftUI
import UIKit

/// An exact technical value with a button that puts it on the clipboard.
struct CopyableValue: View {
    let value: String

    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(value)
                .font(.caption.monospaced())
                .foregroundStyle(NoopTheme.textPrimary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                UIPasteboard.general.string = value
                copied = true
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    copied = false
                }
            } label: {
                Label(copied ? "Copié" : "Copier", systemImage: copied ? "checkmark" : "doc.on.doc")
                    .font(.subheadline.weight(.semibold))
                    .frame(minWidth: 44, minHeight: 44)
            }
            .tint(NoopTheme.strainCyan)
        }
        .padding([.horizontal, .top], 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NoopTheme.cardElevated)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
