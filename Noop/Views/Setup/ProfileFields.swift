import NoopCore
import SwiftUI

/// Birth date, height, sex and, during the setup, weight.
struct ProfileFields: View {
    @Binding var draft: ProfileDraft
    var weight: Binding<String>?

    @FocusState private var focus: Field?

    private enum Field {
        case height, weight
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
            birthDate
            number("Taille", unit: "cm", text: $draft.height, field: .height)
            if !draft.height.isEmpty, draft.heightCm == nil {
                FormMessage(text: String(localized: "Entre une taille entre 100 et 250 cm."))
            }
            if let weight {
                number("Poids", unit: "kg", text: weight, field: .weight)
                if !weight.wrappedValue.isEmpty, WeightLog.parse(weight.wrappedValue) == nil {
                    FormMessage(text: String(localized: "Entre un poids entre 30 et 300 kg."))
                }
            }
            sex
        }
        .noopCard()
        .sensoryFeedback(.selection, trigger: draft.sex)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("OK") { focus = nil }
            }
        }
    }

    private var birthDate: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            label("Date de naissance")
            if draft.birthDate == nil {
                SettingsButton(title: "Choisir une date") {
                    draft.birthDate = ProfileDraft.calendar.date(byAdding: .year, value: -30, to: Date())
                }
            } else {
                DatePicker(
                    "Date de naissance",
                    selection: Binding(get: { draft.birthDate ?? Date() }, set: { draft.birthDate = $0 }),
                    in: ProfileDraft.birthDates,
                    displayedComponents: .date
                )
                .datePickerStyle(.wheel)
                .labelsHidden()
                .environment(\.calendar, ProfileDraft.calendar)
                .environment(\.locale, AppLocale.current)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func number(
        _ title: LocalizedStringKey, unit: String, text: Binding<String>, field: Field
    ) -> some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            label(title)
            HStack(spacing: NoopTheme.Space.xs) {
                TextField(title, text: text)
                    .keyboardType(.decimalPad)
                    .focused($focus, equals: field)
                    .foregroundStyle(NoopTheme.textPrimary)
                    .monospacedDigit()
                    .noopField(isFocused: focus == field)
                    .accessibilityLabel(title)
                    .accessibilityHint(Text(verbatim: unit))
                Text(verbatim: unit)
                    .foregroundStyle(NoopTheme.textSecondary)
                    .accessibilityHidden(true)
            }
        }
    }

    private var sex: some View {
        VStack(alignment: .leading, spacing: 0) {
            label("Sexe")
            ForEach(BodyProfile.Sex.allCases) { option in
                Button {
                    draft.sex = option
                } label: {
                    HStack(spacing: NoopTheme.Space.s) {
                        Text(verbatim: title(of: option))
                            .foregroundStyle(NoopTheme.textPrimary)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: draft.sex == option ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(draft.sex == option ? NoopTheme.accent : NoopTheme.textMuted)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .accessibilityAddTraits(draft.sex == option ? .isSelected : [])
            }
        }
    }

    private func label(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(NoopTheme.textSecondary)
    }

    private func title(of sex: BodyProfile.Sex) -> String {
        switch sex {
        case .male: String(localized: "Homme")
        case .female: String(localized: "Femme")
        case .unspecified: String(localized: "Ne pas préciser")
        }
    }
}
