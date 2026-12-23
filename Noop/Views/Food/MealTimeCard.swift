import NoopCore
import SwiftUI

struct MealTimeCard: View {
    /// Day key of the food: today, no time later than now can be chosen.
    let day: String
    @Binding var meal: Meal
    @Binding var time: Date

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: NoopTheme.Space.s) {
                    mealTitle
                    Spacer(minLength: 0)
                    MealMenu(meal: $meal)
                }
                VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                    mealTitle
                    MealMenu(meal: $meal)
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: NoopTheme.Space.s) {
                    timeTitle
                    Spacer(minLength: 0)
                    timePicker
                }
                VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                    timeTitle
                    timePicker
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
        .onChange(of: day, initial: true) {
            if day == LocalDay.today, time > Date() { time = Date() }
        }
    }

    private var mealTitle: some View {
        Text("Repas")
            .font(.subheadline)
            .foregroundStyle(NoopTheme.textPrimary)
            .accessibilityHidden(true)
    }

    private var timeTitle: some View {
        Text("Heure")
            .font(.subheadline)
            .foregroundStyle(NoopTheme.textPrimary)
            .accessibilityHidden(true)
    }

    private var timePicker: some View {
        DatePicker(
            "Heure", selection: $time, in: ...(day == LocalDay.today ? Date() : .distantFuture),
            displayedComponents: .hourAndMinute
        )
            .labelsHidden()
            .environment(\.locale, AppLocale.current)
            .frame(minHeight: 44)
    }
}
