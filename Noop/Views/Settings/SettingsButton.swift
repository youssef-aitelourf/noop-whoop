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

/// The way to the settings, at the top right of a tab.
struct SettingsToolbarItem: ToolbarContent {
    @Environment(AppState.self) private var appState

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                appState.showSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .accessibilityLabel("Réglages")
        }
    }
}
