import Foundation
import NoopCore
import Observation
import SwiftUI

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

/// Deletions of the Nutrition page. They belong to the page, not to a day: changing day keeps the offer to undo.
@Observable
@MainActor
final class MealDeletion {
    private(set) var deleting: Set<UUID> = []
    var error: String?
    var deleted: DeletedEntry?

    /// What was offered belongs to the account that is leaving.
    func reset() {
        deleted = nil
        error = nil
    }

    func delete(_ entry: NutritionEntry, in nutrition: NutritionStore) {
        guard !deleting.contains(entry.id) else { return }
        deleting.insert(entry.id)
        error = nil
        Task {
            defer { deleting.remove(entry.id) }
            do {
                try await nutrition.delete(entry)
                deleted = DeletedEntry(entry: entry)
                AccessibilityNotification.Announcement(String(localized: "Aliment supprimé")).post()
            } catch is CancellationError {
            } catch {
                report(error)
            }
        }
    }

    func restore(in nutrition: NutritionStore) {
        guard var current = deleted, !current.isRestoring else { return }
        current.isRestoring = true
        current.error = nil
        deleted = current
        Task {
            do {
                try await nutrition.add(current.draft)
                if deleted?.id == current.id { deleted = nil }
            } catch is CancellationError {
                if deleted?.id == current.id { deleted?.isRestoring = false }
            } catch {
                if deleted?.id == current.id {
                    deleted?.isRestoring = false
                    deleted?.error = error.localizedDescription
                } else {
                    // Another deletion took the bar: the failure must still be said.
                    report(error)
                }
            }
        }
    }

    private func report(_ failure: Error) {
        error = failure.localizedDescription
        AccessibilityNotification.Announcement(failure.localizedDescription).post()
    }
}
