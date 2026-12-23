import SwiftUI

struct SettingsButton: View {
    let title: LocalizedStringKey
    var isProminent = false
    var isBusy = false
    var role: ButtonRole?
    let action: () -> Void

    var body: some View {
        Button(role: role, action: action) {
            HStack(spacing: NoopTheme.Space.xs) {
                if isBusy {
                    ProgressView()
                }
                Text(title)
            }
        }
        .buttonStyle(NoopButtonStyle(kind: kind))
    }

    private var kind: NoopButtonStyle.Kind {
        if role == .destructive { return .destructive }
        return isProminent ? .primary : .secondary
    }
}
