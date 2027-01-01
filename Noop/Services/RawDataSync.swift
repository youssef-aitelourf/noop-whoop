import CryptoKit
import Foundation
import Network
import NoopCore
import Observation
import UIKit
import UserNotifications

/// Sends the raw files to the account's server, and says on screen how far it is.
///
/// While the strap is connected its notifications keep the app awake, so this also runs in the
/// background. A file leaves the iPhone only once the server has confirmed it.
@Observable
@MainActor
final class RawDataSync {
    struct Waiting: Equatable {
        var files = 0
        var bytes = 0
    }

    /// Heart rate, memory of the strap, events and app data.
    private(set) var waitingLight = Waiting()
    /// Optical signal and movement.
    private(set) var waitingHeavy = Waiting()
    private(set) var refusedFiles = 0
    private(set) var isSending = false
    private(set) var lastSentAt: Date?
    /// Last strap-lane file confirmed for this account: the only lane Vigie computes the days from.
    var lastStrapSentAt: Date? { strapMark.date(for: nutrition.account.map(Self.ownerKey)) }
    private(set) var lastReceivedAt: Date?
    private(set) var lastHeavyAt: Date?
    private(set) var lastError: String?
    private(set) var hasRoom = true
    private(set) var isOnCheapNetwork = true

    /// Records the optical signal and the movement at 100 Hz.
    var recordsFullSignal: Bool {
        didSet {
            UserDefaults.standard.set(!recordsFullSignal, forKey: Keys.fullSignalOff)
            onFullSignalChanged()
        }
    }

    var sendsHeavyOnMobile: Bool {
        didSet {
            UserDefaults.standard.set(sendsHeavyOnMobile, forKey: Keys.heavyOnMobile)
            Task { await tick() }
        }
    }

    @ObservationIgnored let journal: RawJournal
    @ObservationIgnored var onFullSignalChanged: () -> Void = {}
    /// At least one strap file reached the server: Vigie computes the days again.
    @ObservationIgnored var onStrapSent: () -> Void = {}
    @ObservationIgnored private let nutrition: NutritionStore
    @ObservationIgnored private let strapMark = StrapUploadMark()
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var hasNetwork = true
    @ObservationIgnored private var lastTickAt = Date.distantPast
    @ObservationIgnored private var lastReminderAt = Date.distantPast
    @ObservationIgnored private var loop: Task<Void, Never>?

    private enum Keys {
        static let fullSignalOff = "raw.fullSignalOff"
        static let heavyOnMobile = "raw.heavyOnMobile"
        static let lastSent = "raw.lastSentAt"
        static let lastCopy = "raw.lastAppCopyAt."
        static let reminder = "noop.raw.silence"
    }

    private static let interval: TimeInterval = 60
    private static let copyInterval: TimeInterval = 24 * 3600
    private static let silence: TimeInterval = 24 * 3600
    private static let minFreeBytes: Int64 = 3 * 1_073_741_824

    init(nutrition: NutritionStore, folder: URL = NoopPersistence.shared.fileURL.deletingLastPathComponent()) {
        self.nutrition = nutrition
        self.folder = folder
        journal = RawJournal(root: folder.appending(path: "raw", directoryHint: .isDirectory))
        recordsFullSignal = !UserDefaults.standard.bool(forKey: Keys.fullSignalOff)
        sendsHeavyOnMobile = UserDefaults.standard.bool(forKey: Keys.heavyOnMobile)
        lastSentAt = UserDefaults.standard.object(forKey: Keys.lastSent) as? Date
    }

    func start() {
        guard loop == nil else { return }
        journal.note("app-started", [
            "app": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
            "system": UIDevice.current.systemVersion,
            "timeZone": TimeZone.current.identifier,
            "secondsFromUTC": String(TimeZone.current.secondsFromGMT()),
        ])
        monitor.pathUpdateHandler = { [weak self] path in
            let isUp = path.status == .satisfied
            let isCheap = isUp && !path.isExpensive && !path.isConstrained
            Task { @MainActor in self?.networkChanged(isUp: isUp, isCheap: isCheap) }
        }
        monitor.start(queue: DispatchQueue(label: "com.youssefaitelourf.noop.raw.network", qos: .utility))
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                try? await Task.sleep(for: .seconds(Self.interval))
            }
        }
    }

    // MARK: From the strap

    /// Without an account nothing leaves the iPhone: the heavy signal would only fill it.
    var wantsFullSignal: Bool { recordsFullSignal && hasRoom && nutrition.isConnected }

    func received(_ lane: RawLane) {
        let now = Date()
        // The screen does not need more than one change a second.
        if now.timeIntervalSince(lastReceivedAt ?? .distantPast) > 1 { lastReceivedAt = now }
        if lane == .stream, now.timeIntervalSince(lastHeavyAt ?? .distantPast) > 1 { lastHeavyAt = now }
        // In the background the loop above may be asleep: the strap sets the pace.
        if now.timeIntervalSince(lastTickAt) > Self.interval { Task { await tick() } }
    }

    // MARK: Sending

    /// Signed out, or another account: its last strap upload no longer judges anyone's days.
    func forgetStrapUpload() {
        strapMark.forget()
    }

    func sendNow() async {
        journal.closeFiles(all: true)
        await tick()
    }

    private func networkChanged(isUp: Bool, isCheap: Bool) {
        let isBetter = (isUp && !hasNetwork) || (isCheap && !isOnCheapNetwork)
        hasNetwork = isUp
        isOnCheapNetwork = isCheap
        if isBetter { Task { await tick() } }
    }

    private func tick() async {
        guard !isSending else { return }
        isSending = true
        lastTickAt = Date()
        defer { isSending = false }
        var background = UIBackgroundTaskIdentifier.invalid
        background = UIApplication.shared.beginBackgroundTask(withName: "raw") {
            UIApplication.shared.endBackgroundTask(background)
            background = .invalid
        }
        defer { if background != .invalid { UIApplication.shared.endBackgroundTask(background) } }

        checkRoom()
        let journal = journal
        await Task.detached(priority: .utility) { journal.closeFiles() }.value
        // While the account's file cannot be read, whose data this is stays unknown.
        guard !nutrition.isUnreadable, journal.setOwner(nutrition.account.map(Self.ownerKey)) else { return }
        await copyAppDataIfDue()
        let strapSentBefore = lastStrapSentAt
        await send()
        refresh()
        if lastStrapSentAt != strapSentBefore { onStrapSent() }
    }

    private func send() async {
        guard let account = nutrition.account, !nutrition.needsPassword else { return }
        let files = refresh()
        for file in files {
            // The account changed while a file was on its way: the rest is not for the new one.
            guard nutrition.account == account else { return }
            // Read again each time: Wi-Fi can go in the middle.
            if file.lane == .stream, !isOnCheapNetwork, !sendsHeavyOnMobile { continue }
            guard let content = try? await Task.detached(priority: .utility, operation: { try Data(contentsOf: file.url) }).value
            else { continue }
            guard nutrition.account == account else { return }
            do {
                try await nutrition.call { try await $0.sendRaw(file, content: content) }
                journal.markSent(file)
                confirmed(file.lane, for: account)
            } catch NoopServerError.refused(let status, let message) where status == 413 || status == 422 {
                journal.markRefused(file)
                lastError = message
            } catch NoopServerError.refused(let status, _) where status == 404 || status == 405 {
                lastError = String(localized: "Ton serveur ne connaît pas encore les données brutes. Mets-le à jour.")
                return
            } catch is CancellationError {
                return
            } catch {
                lastError = error.localizedDescription
                return
            }
            refresh()
        }
    }

    private func confirmed(_ lane: RawLane, for account: NutritionStore.Account) {
        lastError = nil
        let now = Date()
        lastSentAt = now
        UserDefaults.standard.set(now, forKey: Keys.lastSent)
        if lane == .strap { strapMark.record(now, for: Self.ownerKey(account)) }
        if Date().timeIntervalSince(lastReminderAt) > 600 { armReminder() }
    }

    @discardableResult
    private func refresh() -> [RawFile] {
        let files = journal.readyFiles()
        var light = Waiting()
        var heavy = Waiting()
        for file in files {
            if file.lane == .stream {
                heavy.files += 1
                heavy.bytes += file.size
            } else {
                light.files += 1
                light.bytes += file.size
            }
        }
        if light != waitingLight { waitingLight = light }
        if heavy != waitingHeavy { waitingHeavy = heavy }
        let refused = journal.refusedCount()
        if refused != refusedFiles { refusedFiles = refused }
        return files
    }

    private func checkRoom() {
        let values = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        // Unknown, or zero while the iPhone is locked: no reason to stop.
        guard let free = values?.volumeAvailableCapacityForImportantUsage, free > 0 else { return }
        let enough = free > Self.minFreeBytes
        guard enough != hasRoom else { return }
        hasRoom = enough
        journal.note(enough ? "room-back" : "room-missing", ["freeBytes": String(free)])
        onFullSignalChanged()
    }

    private static func ownerKey(_ account: NutritionStore.Account) -> String {
        let text = "\(account.serverURL.absoluteString)|\(account.email.lowercased())"
        return SHA256.hash(data: Data(text.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Copy of the app's data

    /// Once a day: what the app keeps in its own files. The keys are in the Keychain, never here.
    private func copyAppDataIfDue() async {
        guard let account = nutrition.account else { return }
        let key = Keys.lastCopy + Self.ownerKey(account)
        let last = UserDefaults.standard.object(forKey: key) as? Date ?? .distantPast
        guard abs(Date().timeIntervalSince(last)) > Self.copyInterval else { return }
        NoopPersistence.shared.flush()
        let folder = folder
        let journal = journal
        let isDone = await Task.detached(priority: .utility) { () -> Bool in
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return false }
            let files = names.filter { $0.hasSuffix(".json") || $0.hasSuffix(".jsonl") }.sorted()
            // All of them read first: a locked iPhone would otherwise copy the others again every minute.
            var contents: [Data] = []
            for name in files {
                guard let content = try? Data(contentsOf: folder.appending(path: name)) else { return false }
                contents.append(content)
            }
            for (name, content) in zip(files, contents) { journal.appendAppFile(name: name, content: content) }
            guard (try? journal.sync(.app)) != nil else { return false }
            // Ready at once: the files were closed before this copy, and it would wait 10 minutes.
            journal.closeFile(.app)
            return true
        }.value
        if isDone { UserDefaults.standard.set(Date(), forKey: key) }
    }

    // MARK: Reminder

    /// Asked when a strap is connected by hand: from then on, silence is worth a warning.
    func askForReminders() {
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            armReminder()
        }
    }

    /// Pushed back by each file sent: it only shows after a whole day without any.
    private func armReminder() {
        guard UserDefaults.standard.string(forKey: Whoop4BLEManager.pairedDefaultsKey) != nil else { return }
        lastReminderAt = Date()
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Données du bracelet")
        content.body = String(localized: "Rien n'a été envoyé à ton serveur depuis 24 heures. Ouvre Vigie près de ton bracelet.")
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: Self.silence, repeats: false)
        let request = UNNotificationRequest(identifier: Keys.reminder, content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request)
    }

    func cancelReminder() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Keys.reminder])
    }
}
