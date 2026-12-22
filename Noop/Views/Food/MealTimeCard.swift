import NoopCore
import SwiftUI

struct MealTimeCard: View {
    @Binding var meal: Meal
    @Binding var time: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    mealTitle
                    Spacer(minLength: 0)
                    mealMenu
                }
                VStack(alignment: .leading, spacing: 4) {
                    mealTitle
                    mealMenu
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    timeTitle
                    Spacer(minLength: 0)
                    timePicker
                }
                VStack(alignment: .leading, spacing: 4) {
                    timeTitle
                    timePicker
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
    }

    private var mealTitle: some View {
        Text("Repas")
            .font(.subheadline)
            .foregroundStyle(NoopTheme.textPrimary)
            .accessibilityHidden(true)
    }

    private var mealMenu: some View {
        Menu {
            Picker("Repas", selection: $meal) {
                ForEach(Meal.allCases) { meal in
                    Text(verbatim: meal.title).tag(meal)
                }
            }
        } label: {
            Text(verbatim: meal.title)
                .frame(minHeight: 32)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(Text("Repas"))
        .accessibilityValue(Text(verbatim: meal.title))
    }

    private var timeTitle: some View {
        Text("Heure")
            .font(.subheadline)
            .foregroundStyle(NoopTheme.textPrimary)
            .accessibilityHidden(true)
    }

    private var timePicker: some View {
        DatePicker("Heure", selection: $time, displayedComponents: .hourAndMinute)
            .labelsHidden()
            .environment(\.locale, AppLocale.current)
            .frame(minHeight: 44)
    }
}
