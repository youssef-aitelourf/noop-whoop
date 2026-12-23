import SwiftUI
import UIKit

/// An exact technical value with a button that puts it on the clipboard.
struct CopyableValue: View {
    let value: String

    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            Text(value)
                .font(.footnote.monospaced())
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
            .sensoryFeedback(.success, trigger: copied) { _, isCopied in isCopied }
        }
        .padding([.horizontal, .top], NoopTheme.Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            NoopTheme.cardElevated,
            in: RoundedRectangle(cornerRadius: NoopTheme.Radius.small, style: .continuous)
        )
    }
}
