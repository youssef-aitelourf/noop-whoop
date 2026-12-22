import Foundation
import NoopCore

/// A food just deleted, that can still be put back.
struct DeletedEntry {
    let id: UUID
    /// Made once: trying again after a lost answer does not add the food twice.
    let draft: EntryDraft
    let name: String
    var isRestoring = false
    var error: String?

    init(entry: NutritionEntry) {
        id = entry.id
        draft = EntryDraft(restoring: entry)
        name = entry.foodName
    }
}
