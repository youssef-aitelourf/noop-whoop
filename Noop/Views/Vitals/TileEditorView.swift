import NoopCore
import SwiftUI

/// Opens `TileEditorView`.
struct OrganizeButton: View {
    @State private var showEditor = false

    var body: some View {
        Button {
            showEditor = true
        } label: {
            Label("Organiser", systemImage: "square.grid.2x2")
        }
        .buttonStyle(.noopPill)
        .sheet(isPresented: $showEditor) {
            TileEditorView()
        }
    }
}

struct TileEditorView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    private var hidden: [VitalsTile] {
        VitalsTile.allCases.filter { !appState.vitalsTiles.contains($0) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(appState.vitalsTiles) { tile in
                        TileEditorRow(tile: tile, isShown: true)
                    }
                    .onMove { appState.moveTile(from: $0, to: $1) }
                } header: {
                    header("Affichées")
                }
                .listRowBackground(NoopTheme.card)
                .listRowSeparatorTint(NoopTheme.separator)

                if !hidden.isEmpty {
                    Section {
                        ForEach(hidden) { tile in
                            TileEditorRow(tile: tile, isShown: false)
                        }
                    } header: {
                        header("Masquées")
                    }
                    .listRowBackground(NoopTheme.card)
                    .listRowSeparatorTint(NoopTheme.separator)
                }
            }
            // Always in edit mode, for the drag handles.
            .environment(\.editMode, .constant(.active))
            .noopFeedback(.selection, trigger: appState.vitalsTiles)
            .scrollContentBackground(.hidden)
            .background(NoopTheme.background)
            .navigationTitle("Organiser")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Terminé") { dismiss() }
                }
            }
        }
    }

    private func header(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(NoopTheme.textSecondary)
            .textCase(nil)
    }
}

private struct TileEditorRow: View {
    let tile: VitalsTile
    let isShown: Bool

    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.xs))
            : AnyLayout(HStackLayout(spacing: NoopTheme.Space.xs))
        layout {
            Label(tile.title, systemImage: tile.symbol)
                .foregroundStyle(NoopTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: NoopTheme.Space.xs) {
                if isShown {
                    button("chevron.up", "Monter \(tile.title)", disabled: tile == appState.vitalsTiles.first) {
                        appState.moveTile(tile, by: -1)
                    }
                    button("chevron.down", "Descendre \(tile.title)", disabled: tile == appState.vitalsTiles.last) {
                        appState.moveTile(tile, by: 1)
                    }
                    button("minus", "Retirer \(tile.title)") { appState.setTile(tile, visible: false) }
                } else {
                    button("plus", "Ajouter : \(tile.title)") { appState.setTile(tile, visible: true) }
                }
            }
        }
    }

    private func button(
        _ symbol: String, _ label: LocalizedStringKey, disabled: Bool = false, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
        }
        .buttonStyle(.noopIcon)
        .disabled(disabled)
        .accessibilityLabel(label)
    }
}
