import NoopCore
import SwiftUI

/// A way to add food that was picked, from the + of the bar or from the one of a meal.
struct FoodAddRequest: Identifiable {
    let id = UUID()
    let choice: AddFoodMenu.Choice
    /// The day on screen when the menu opened.
    let date: String
    /// Without one, the hour decides.
    var meal: Meal?
}

extension View {
    /// The search, the scanner and the description, over whichever page is open.
    func foodAddFlow() -> some View { modifier(FoodAddFlow()) }
}

private struct FoodAddFlow: ViewModifier {
    @Environment(AppState.self) private var appState
    @State private var search: SearchTarget?
    @State private var scanner: FoodAddRequest?
    @State private var describing: FoodAddRequest?
    /// Acted on once the scanner has closed.
    @State private var scanned: (scan: FoodSearchList.Scanned, target: FoodAddRequest)?
    /// The sentence being described, not sent yet.
    @State private var sentence = ""

    private struct SearchTarget: Identifiable {
        let id = UUID()
        let meal: Meal?
        let date: String
        var scan: FoodSearchList.Scanned?
    }

    private var account: String? {
        appState.nutrition.account.map { "\($0.serverURL.absoluteString) \($0.email)" }
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: appState.foodRequest?.id) { open() }
            .onChange(of: account) { sentence = "" }
            .sheet(item: $search) { target in
                FoodSearchView(meal: target.meal, date: target.date, scan: target.scan)
                    .statusToast()
            }
            .fullScreenCover(item: $scanner, onDismiss: openScan) { target in
                BarcodeScannerView(
                    onFound: { scanned = (.found($0), target) },
                    onCreate: { scanned = (.unknown($0), target) }
                )
                .statusToast()
            }
            .sheet(item: $describing) { target in
                DescribeMealView(date: target.date, meal: target.meal, text: $sentence)
                    .statusToast()
            }
    }

    private func open() {
        guard let request = appState.foodRequest else { return }
        appState.foodRequest = nil
        switch request.choice {
        case .search: search = SearchTarget(meal: request.meal, date: request.date)
        case .scan: scanner = request
        case .describe: describing = request
        }
    }

    /// The search goes on with what the camera read. Closed without a result, nothing opens.
    private func openScan() {
        if let scanned {
            search = SearchTarget(meal: scanned.target.meal, date: scanned.target.date, scan: scanned.scan)
        }
        scanned = nil
    }
}
