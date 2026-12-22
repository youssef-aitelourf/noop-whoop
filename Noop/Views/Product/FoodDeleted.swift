import SwiftUI

// Written out: the @Entry macro warns about closures.
private struct FoodDeletedKey: EnvironmentKey {
    static let defaultValue: @MainActor (String) -> Void = { _ in }
}

extension EnvironmentValues {
    /// Tells the search that one of the user's products is gone, so it leaves the food sheet.
    var foodDeleted: @MainActor (String) -> Void {
        get { self[FoodDeletedKey.self] }
        set { self[FoodDeletedKey.self] = newValue }
    }
}
