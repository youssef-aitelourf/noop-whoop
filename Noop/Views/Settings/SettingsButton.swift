import SwiftUI

struct SettingsButton: View {
    let title: LocalizedStringKey
    var isProminent = false
    var isBusy = false
    var role: ButtonRole?
    let action: () -> Void

    var body: some View {
        if isProminent {
            button.buttonStyle(.borderedProminent)
        } else {
            button.buttonStyle(.bordered)
        }
    }

    private var button: some View {
        Button(role: role, action: action) {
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
        .tint(role == .destructive ? NoopTheme.recoveryRed : NoopTheme.strainCyan)
    }
}
