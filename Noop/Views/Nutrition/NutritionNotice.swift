import SwiftUI

/// A short line about the state of the account, with the one thing to do about it.
struct NutritionNotice: View {
    let text: String
    let action: LocalizedStringKey
    let perform: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                message
                button
            }
            VStack(spacing: 0) {
                message
                button
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var message: some View {
        Text(verbatim: text)
            .font(.footnote)
            .foregroundStyle(NoopTheme.textSecondary)
            .multilineTextAlignment(.center)
    }

    private var button: some View {
        Button(action: perform) {
            Text(action)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(NoopTheme.strainCyan)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
