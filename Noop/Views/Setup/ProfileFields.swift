import NoopCore
import SwiftUI

/// Birth date, height, sex, how the day is spent and, during the setup, weight.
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
            activity
        }
        .noopCard()
        .noopFeedback(.selection, trigger: draft.sex)
        .noopFeedback(.selection, trigger: draft.activity)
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
                choice(title(of: option), isSelected: draft.sex == option) { draft.sex = option }
            }
        }
    }

    private var activity: some View {
        VStack(alignment: .leading, spacing: 0) {
            label("Hors sport, tu passes tes journées comment ?")
            ForEach(DayActivity.allCases) { option in
                choice(title(of: option), detail: detail(of: option), isSelected: draft.activity == option) {
                    draft.activity = option
                }
            }
            Text("La marche et le sport sont comptés à part : ne les inclus pas.")
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
                .padding(.top, NoopTheme.Space.xxs)
        }
    }

    private func choice(
        _ title: String, detail: String? = nil, isSelected: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: NoopTheme.Space.s) {
                VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                    Text(verbatim: title)
                        .foregroundStyle(NoopTheme.textPrimary)
                    if let detail {
                        Text(verbatim: detail)
                            .font(.footnote)
                            .foregroundStyle(NoopTheme.textSecondary)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? NoopTheme.accent : NoopTheme.textMuted)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, detail == nil ? 0 : NoopTheme.Space.xxs)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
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

    private func title(of activity: DayActivity) -> String {
        switch activity {
        case .seated: String(localized: "Surtout assis")
        case .standing: String(localized: "Souvent debout")
        case .physical: String(localized: "Travail physique")
        }
    }

    private func detail(of activity: DayActivity) -> String {
        switch activity {
        case .seated: String(localized: "Bureau, études")
        case .standing: String(localized: "Vente, enseignement")
        case .physical: String(localized: "Chantier, manutention")
        }
    }
}
