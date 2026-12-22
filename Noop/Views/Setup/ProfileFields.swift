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
        VStack(alignment: .leading, spacing: 16) {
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
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("OK") { focus = nil }
            }
        }
    }

    private var birthDate: some View {
        VStack(alignment: .leading, spacing: 6) {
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
        VStack(alignment: .leading, spacing: 6) {
            label(title)
            HStack(spacing: 8) {
                TextField(title, text: text)
                    .keyboardType(.decimalPad)
                    .focused($focus, equals: field)
                    .foregroundStyle(NoopTheme.textPrimary)
                    .monospacedDigit()
                    .padding(10)
                    .frame(minHeight: 44)
                    .background(NoopTheme.cardElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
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
                    HStack(spacing: 12) {
                        Text(verbatim: title(of: option))
                            .foregroundStyle(NoopTheme.textPrimary)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: draft.sex == option ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(draft.sex == option ? NoopTheme.strainCyan : NoopTheme.textMuted)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(draft.sex == option ? .isSelected : [])
            }
        }
    }

    private func label(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.caption.weight(.medium))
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
