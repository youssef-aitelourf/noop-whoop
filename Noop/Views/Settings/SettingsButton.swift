import SwiftUI

struct SettingsButton: View {
    let title: LocalizedStringKey
    var isProminent = false
    var isBusy = false
    var role: ButtonRole?
    let action: () -> Void

    var body: some View {
        if isProminent {
            button(label.filledButtonLabel()).buttonStyle(.borderedProminent)
        } else {
            button(label).buttonStyle(.bordered)
        }
    }

    private var label: some View {
        HStack(spacing: 8) {
            if isBusy {
                ProgressView()
            }
            Text(title)
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 32)
    }

    private func button(_ label: some View) -> some View {
        Button(role: role, action: action) { label }
            .tint(role == .destructive ? NoopTheme.recoveryRed : NoopTheme.strainCyan)
    }
}
