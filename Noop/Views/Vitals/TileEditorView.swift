import NoopCore
import SwiftUI

struct TileEditorView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(VitalsTile.allCases) { tile in
                        Toggle(tile.title, isOn: visibility(of: tile))
                    }
                } header: {
                    Text("Choisis ce que tu veux voir sur Vitals.")
                        .font(.subheadline)
                        .foregroundStyle(NoopTheme.textSecondary)
                        .textCase(nil)
                }
                .listRowBackground(NoopTheme.card)
                .listRowSeparatorTint(NoopTheme.border)
            }
            .tint(NoopTheme.recoveryGreen)
            .foregroundStyle(NoopTheme.textPrimary)
            .scrollContentBackground(.hidden)
            .background(NoopTheme.background)
            .navigationTitle("Données affichées")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Terminé") { dismiss() }
                        .tint(NoopTheme.textPrimary)
                }
            }
        }
    }

    private func visibility(of tile: VitalsTile) -> Binding<Bool> {
        Binding(
            get: { appState.vitalsTiles.contains(tile) },
            set: { appState.setTile(tile, visible: $0) }
        )
    }
}
