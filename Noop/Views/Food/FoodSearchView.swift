import NoopCore
import SwiftUI

struct FoodSearchView: View {
    /// Meal the food goes to. Without one, the hour decides.
    let meal: Meal?
    let date: String
    /// Read by a scanner opened on its own: it is acted on as soon as the lists are in.
    var scan: FoodSearchList.Scanned?

    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState

    var body: some View {
        NavigationStack {
            FoodSearchList(meal: meal, date: date, scan: scan) { dismiss() }
        }
        .environment(\.foodAdded) { [appState] added in
            appState.showStatus(Self.confirmation(added))
        }
        .statusToast()
    }

    private static func confirmation(_ meal: Meal) -> String {
        switch meal {
        case .breakfast: String(localized: "Ajouté au petit-déjeuner")
        case .lunch: String(localized: "Ajouté au déjeuner")
        case .dinner: String(localized: "Ajouté au dîner")
        case .snack: String(localized: "Ajouté aux snacks")
        }
    }
}
