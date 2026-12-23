import NoopCore
import SwiftUI

struct CoachMemorySheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var selectedCategory: CoachMemoryCategory = .goal
    @State private var draftContent = ""
    @FocusState private var isEditing: Bool

    private static var starterExamples: [(CoachMemoryCategory, String)] {
        [
            (.goal, String(localized: "Objectif : semi-marathon en 1h35")),
            (.preference, String(localized: "Sensible au café après 14h")),
        ]
    }

    private var trimmedDraft: String {
        draftContent.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
                    categoryPicker
                    Group {
                        newEntry
                        examples
                        if !appState.coachMemory.isEmpty {
                            savedMemories
                        }
                    }
                    .padding(.horizontal, NoopTheme.Space.screen)
                }
                .padding(.vertical, NoopTheme.Space.m)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(NoopTheme.background.ignoresSafeArea())
            .navigationTitle("Mémoire Coach")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private var categoryPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: NoopTheme.Space.xs) {
                ForEach(CoachMemoryCategory.allCases) { category in
                    let selected = selectedCategory == category
                    Button {
                        selectedCategory = category
                    } label: {
                        Label(category.label, systemImage: category.sfSymbol)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(selected ? NoopTheme.onAccent : NoopTheme.textSecondary)
                            .padding(.horizontal, NoopTheme.Space.m)
                            .frame(minHeight: 44)
                            .background(selected ? NoopTheme.accent : NoopTheme.card, in: Capsule())
                            .noopContrastOutline(Capsule())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        // Margins, not padding: the pills scroll out under the screen edges.
        .contentMargins(.horizontal, NoopTheme.Space.screen, for: .scrollContent)
        .noopFeedback(.selection, trigger: selectedCategory)
    }

    private var newEntry: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            Text("Nouvelle entrée")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(NoopTheme.textSecondary)
            TextField("Fait durable sur l'athlète…", text: $draftContent, axis: .vertical)
                .lineLimit(2 ... 5)
                .focused($isEditing)
                .foregroundStyle(NoopTheme.textPrimary)
                .noopField(isFocused: isEditing, fill: NoopTheme.card)
            Button("Ajouter à la mémoire") {
                appState.addCoachMemory(category: selectedCategory, content: trimmedDraft)
                draftContent = ""
            }
            .buttonStyle(.noopPrimary)
            .disabled(trimmedDraft.isEmpty)
        }
    }

    private var examples: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            Text("Exemples")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(NoopTheme.textSecondary)
            ForEach(Self.starterExamples, id: \.1) { category, example in
                CoachSuggestionPill(text: example, fillsWidth: true) {
                    selectedCategory = category
                    draftContent = example
                }
            }
        }
    }

    private var savedMemories: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            Text("Mémoires enregistrées")
                .font(.title3.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(appState.coachMemory) { item in
                    if item.id != appState.coachMemory.first?.id {
                        Hairline()
                    }
                    row(item)
                }
            }
            .padding(.horizontal, NoopTheme.Space.m)
            .noopCard(padding: 0)
        }
    }

    private func row(_ item: CoachMemoryItem) -> some View {
        HStack(spacing: NoopTheme.Space.s) {
            Image(systemName: item.category.sfSymbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(NoopTheme.textSecondary)
                .frame(minWidth: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                Text(item.category.label)
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textSecondary)
                Text(item.content)
                    .font(.body)
                    .foregroundStyle(NoopTheme.textPrimary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button(role: .destructive) {
                appState.deleteCoachMemory(id: item.id)
            } label: {
                Image(systemName: "trash")
                    .foregroundStyle(NoopTheme.recoveryRed)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("Supprimer")
        }
        .padding(.vertical, NoopTheme.Space.s)
    }
}
