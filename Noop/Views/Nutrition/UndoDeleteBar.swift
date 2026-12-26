import SwiftUI

struct UndoDeleteBar: View {
    let deleted: DeletedEntry
    let restore: () -> Void
    /// Given when the bar does not leave by itself.
    var close: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    message
                    Spacer(minLength: 0)
                    button
                    closeButton
                }
                VStack(alignment: .leading, spacing: 4) {
                    message
                    HStack(spacing: 12) {
                        button
                        closeButton
                    }
                }
            }
            if let error = deleted.error {
                Text(verbatim: error)
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(NoopTheme.Space.s)
        .background(NoopTheme.cardElevated, in: RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous))
        .noopContrastOutline(RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous))
    }

    private var message: some View {
        Text("Supprimé : \(deleted.name)")
            .font(.subheadline)
            .foregroundStyle(NoopTheme.textPrimary)
    }

    @ViewBuilder
    private var closeButton: some View {
        if let close {
            Button(action: close) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.noopIcon)
            .accessibilityLabel("Fermer")
        }
    }

    private var button: some View {
        Button(action: restore) {
            HStack(spacing: 8) {
                if deleted.isRestoring {
                    ProgressView()
                }
                Text("Annuler")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NoopTheme.accent)
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .disabled(deleted.isRestoring)
    }
}
