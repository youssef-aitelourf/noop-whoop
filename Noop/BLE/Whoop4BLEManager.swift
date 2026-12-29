@preconcurrency import CoreBluetooth
import Foundation
import NoopCore

// MARK: - Whoop4BLEManager
//
// Gestionnaire CoreBluetooth natif pour le bracelet WHOOP 4.0.
//
// - Opération permanente en arrière-plan (`bluetooth-central` + restauration d'état CoreBluetooth).
// - Reconnexion automatique (2 s → 5 s → 15 s) en plus de la connexion « pending » persistante d'iOS.
// - INVARIANT DE DURABILITÉ : l'historique du bracelet n'est JAMAIS acquitté (ACK) avant que
//   le lot correspondant ne soit écrit avec succès dans SQLite. Si l'écriture échoue,
//   aucun ACK n'est envoyé et le bracelet conserve ses données.
// - Jamais de journalisation d'octets bruts (numéro de série, trames…).

@MainActor
final class Whoop4BLEManager: NSObject {
    // MARK: Callbacks (MainActor)

    var onStatusChanged: ((StrapLiveStatus) -> Void)?
    var onDiscoveredChanged: (([DiscoveredStrap]) -> Void)?
    var onRealtimeSample: ((BleSensorSample) -> Void)?
    var onHistoryChunkCommitted: ((Int) -> Void)?
    /// 100 Hz accelerometer magnitudes (in g) decoded from a channel 5 realtime raw frame, with phone timestamp.
    var onImuFrame: (([Double], Date) -> Void)?
    /// Something was written in the raw journal.
    var onRawReceived: ((RawLane) -> Void)?
    /// Whether the optical signal and the movement at 100 Hz are recorded now.
    var wantsFullSignal: () -> Bool = { false }

    static let pairedDefaultsKey = "whoop4.pairedPeripheralUUID"

    // MARK: Constants

    private enum Const {
        static let restoreIdentifier = "com.youssefaitelourf.noop.ble.central"
        static let reconnectBackoff: [Double] = [2, 5, 15]
        static let historyWatchdogSeconds: Double = 20
        static let historySettleSeconds: Double = 1.5
        static let handshakeStepTimeoutSeconds: Double = 5
        /// The first write can open the iOS pairing window: leave time to answer it.
        static let pairingTimeoutSeconds: Double = 45
        static let realtimeFlushBatch = 10
        static let realtimeBufferCap = 2_000
        static let maxLogLines = 30
        static let historyFrameType: UInt8 = 0x2F
        /// A damaged batch is asked for again after this.
        static let batchRetrySeconds: Double = 3
        /// Without any heavy packet for this long, it is asked for again.
        static let fullSignalSilence: TimeInterval = 60
        static let detailsInterval: TimeInterval = 3_600
    }

    /// UUIDs WHOOP 4.0 (service `6108 0001`, caractéristiques `0002`–`0005`).
    @MainActor private enum UUIDs {
        static let service = CBUUID(string: "61080001-8d6d-82b8-614a-1c8cb0f8dcc6")
        static let cmdWrite = CBUUID(string: "61080002-8d6d-82b8-614a-1c8cb0f8dcc6")
        static let cmdResponse = CBUUID(string: "61080003-8d6d-82b8-614a-1c8cb0f8dcc6")
        static let events = CBUUID(string: "61080004-8d6d-82b8-614a-1c8cb0f8dcc6")
        static let data = CBUUID(string: "61080005-8d6d-82b8-614a-1c8cb0f8dcc6")
        static let standardHRService = CBUUID(string: "180D")
        static let standardHRMeasurement = CBUUID(string: "2A37")
        static let notifying: [CBUUID] = [cmdResponse, events, data]
        static let deviceInformation = CBUUID(string: "180A")
        static let batteryService = CBUUID(string: "180F")
        static let batteryLevel = CBUUID(string: "2A19")
        static let discovered: [CBUUID] = [service, standardHRService, deviceInformation, batteryService]
    }

    private enum HandshakeStep: Int {
        case battery, hello, clock, clockLegacy, stopRaw, realtimeHR, done
    }

    // MARK: State

    private(set) var status = StrapLiveStatus() {
        didSet { onStatusChanged?(status) }
    }

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var discoveredPeripherals: [UUID: CBPeripheral] = [:]
    private var discoveredStraps: [UUID: DiscoveredStrap] = [:]

    private var cmdCharacteristic: CBCharacteristic?
    private var pendingNotifyUUIDs: Set<CBUUID> = []
    private var reassemblers: [CBUUID: Whoop4FrameReassembler] = [:]

    private var wantsScan = false
    private var isScanning = false
    private var autoReconnect = true
    private var reconnectAttempt = 0
    private var reconnectTask: Task<Void, Never>?

    private var handshakeStep: HandshakeStep = .done
    private var handshakeTimeoutTask: Task<Void, Never>?
    private var settleTask: Task<Void, Never>?

    private var sequence: UInt8 = 0

    // Historique
    private var historySyncActive = false
    private var historyWatchdogTask: Task<Void, Never>?
    private var pendingHistoryChunk: [BleSensorSample] = []
    private var pendingRawFrames: [Data] = []
    private var syncSchedule = Whoop4SyncSchedule()
    private var recordsInThisSync = 0
    private var unreadableVersions: Set<UInt8> = []
    private var lastPruneAt: Date?

    // Appairage
    private var pairingRetry = Whoop4PairingRetry()
    private var reconnectHeld = false
    private var refusedNotify: [CBCharacteristic] = []
    private var clockWarned = false

    // Raw journal
    private let journal: RawJournal
    private var tap = Whoop4RawTap()
    private var batchGuard = Whoop4BatchGuard()
    private var skippedBeforeBatch = 0
    private var fullSignalAsked = false
    private var lastFullSignalAt: Date?
    private var detailsAskedAt: Date?
    private var hasReadStandardServices = false

    // Temps réel
    private var pendingRealtime: [BleSensorSample] = []
    private var lastProprietarySampleAt: Date?

    private let logFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    // MARK: Init

    init(journal: RawJournal) {
        self.journal = journal
        super.init()
        status.totalStoredSamples = NoopSQLiteStore.shared.totalSampleCount()
        central = CBCentralManager(
            delegate: self,
            queue: nil,
            options: [
                CBCentralManagerOptionRestoreIdentifierKey: Const.restoreIdentifier,
                CBCentralManagerOptionShowPowerAlertKey: true
            ]
        )
    }

    // MARK: Persisted pairing

    private var pairedUUID: UUID? {
        get {
            UserDefaults.standard.string(forKey: Self.pairedDefaultsKey).flatMap(UUID.init(uuidString:))
        }
        set {
            if let newValue {
                UserDefaults.standard.set(newValue.uuidString, forKey: Self.pairedDefaultsKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.pairedDefaultsKey)
            }
        }
    }

    // MARK: - Public controls

    func startScanning() {
        clearPairingRefusal()
        wantsScan = true
        guard central.state == .poweredOn else {
            log("Bluetooth pas encore prêt — recherche en attente")
            return
        }
        beginScan()
    }

    func stopScanning() {
        wantsScan = false
        endScan()
        if status.state == .scanning {
            setState(peripheral?.state == .connected ? .connected : .disconnected)
        }
    }

    func connect(peripheralId: UUID) {
        clearPairingRefusal()
        autoReconnect = true
        let target = discoveredPeripherals[peripheralId]
            ?? central.retrievePeripherals(withIdentifiers: [peripheralId]).first
        guard let target else {
            log("Bracelet introuvable — relancez la recherche")
            return
        }
        pairedUUID = peripheralId
        wantsScan = false
        endScan()
        beginConnect(target)
    }

    func disconnect() {
        clearPairingRefusal()
        autoReconnect = false
        teardownSession(reason: "Déconnexion manuelle")
        if let peripheral {
            central.cancelPeripheralConnection(peripheral)
        }
        setState(central.state == .poweredOn ? .disconnected : .bluetoothUnavailable)
    }

    func forgetPairedStrap() {
        disconnect()
        pairedUUID = nil
        peripheral = nil
        status.peripheralId = nil
        status.peripheralName = nil
        status.serialNumber = nil
        status.batteryPercent = nil
        status.liveHeartRate = nil
        status.liveRrMs = nil
        status.onWrist = nil
        log("Bracelet oublié")
    }

    /// The app is back on screen: read what the strap stored meanwhile.
    func appBecameActive() {
        syncMemoryIfDue(reopened: true)
    }

    /// Writes a calibration marker (`step-calibration-start`, `step-calibration-end`) into the `.nraw` journal.
    func recordCalibrationNote(_ event: String, fields: [String: String] = [:]) {
        journal.note(event, fields)
    }

    /// Triggers a WHOOP 4.0 wrist vibration (`cmd 79 = RUN_HAPTICS_PATTERN`, patternId 2).
    @discardableResult
    func buzzStrap(loops: UInt8 = 3) -> Bool {
        guard peripheral?.state == .connected, cmdCharacteristic != nil else {
            log("Vibration impossible : bracelet non connecté")
            return false
        }
        write(Whoop4Command.runHapticsPattern(patternId: 2, loops: loops, seq: nextSeq()))
        log("Vibration WHOOP déclenchée (\(loops) impulsions)")
        return true
    }

    /// Stops any active haptic vibration on the WHOOP 4.0 (`cmd 122 = STOP_HAPTICS`).
    @discardableResult
    func stopHaptics() -> Bool {
        guard peripheral?.state == .connected, cmdCharacteristic != nil else {
            log("Arrêt vibration impossible : bracelet non connecté")
            return false
        }
        write(Whoop4Command.stopHaptics(seq: nextSeq()))
        log("Vibration WHOOP arrêtée")
        return true
    }

    /// Resyncs the WHOOP 4.0 RTC (`cmd 10`) and arms the firmware alarm (`cmd 66`, 9-byte payload).
    @discardableResult
    func setAlarm(fireDate: Date) -> Bool {
        guard peripheral?.state == .connected, cmdCharacteristic != nil else {
            log("Alarme en attente : bracelet non connecté")
            return false
        }
        let nowUnix = UInt32(max(0, Int64(Date().timeIntervalSince1970)))
        let fireUnix = UInt32(max(0, Int64(fireDate.timeIntervalSince1970)))
        write(Whoop4Command.setClock(unix: nowUnix, legacy: false, seq: nextSeq()))
        write(Whoop4Command.setClock(unix: nowUnix, legacy: true, seq: nextSeq()))
        write(Whoop4Command.setAlarmTime(unix: fireUnix, seq: nextSeq()))
        log("Alarme WHOOP armée pour \(logFormatter.string(from: fireDate))")
        return true
    }

    /// Disarms the currently armed firmware alarm on the WHOOP 4.0 (`cmd 69 = DISABLE_ALARM`).
    @discardableResult
    func disableAlarm() -> Bool {
        guard peripheral?.state == .connected, cmdCharacteristic != nil else {
            return false
        }
        write(Whoop4Command.disableAlarm(seq: nextSeq()))
        log("Alarme WHOOP désarmée")
        return true
    }

    private func syncMemoryIfDue(reopened: Bool = false) {
        guard status.state == .connected, handshakeStep == .done, !historySyncActive,
              syncSchedule.isDue(at: Date(), reopened: reopened) else { return }
        triggerHistorySync()
    }

    func triggerHistorySync() {
        guard peripheral?.state == .connected, cmdCharacteristic != nil else {
            log("Synchro impossible : bracelet non connecté")
            return
        }
        guard !historySyncActive else {
            log("Synchro déjà en cours")
            return
        }
        historySyncActive = true
        syncSchedule.started(at: Date())
        recordsInThisSync = 0
        setState(.syncingHistory)
        if fullSignalAsked {
            fullSignalAsked = false
            write(Whoop4Command.stopRawR10R11(seq: nextSeq()))
        }
        log("Synchro de la mémoire du bracelet…")
        write(Data(Whoop4Command.sendHistoricalData(seq: nextSeq())))
        armHistoryWatchdog()
    }

    // MARK: - Scanning internals

    private func beginScan() {
        guard !isScanning else { return }
        isScanning = true

        // Bracelets déjà connectés au système (autre app, reconnexion iOS…).
        let connected = central.retrieveConnectedPeripherals(
            withServices: [UUIDs.service, UUIDs.standardHRService]
        )
        for p in connected where isLikelyWhoop(name: p.name, advertisedServices: nil, peripheral: p) {
            registerDiscovered(p, rssi: 0)
        }

        central.scanForPeripherals(
            withServices: [UUIDs.service, UUIDs.standardHRService],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
        if !status.state.isOnline && status.state != .connecting && status.state != .handshaking {
            setState(.scanning)
        }
        log("Recherche des bracelets WHOOP…")
    }

    private func endScan() {
        guard isScanning else { return }
        isScanning = false
        central.stopScan()
    }

    private func isLikelyWhoop(name: String?, advertisedServices: [CBUUID]?, peripheral: CBPeripheral) -> Bool {
        if let services = advertisedServices, services.contains(UUIDs.service) { return true }
        if let name, name.uppercased().contains("WHOOP") { return true }
        return peripheral.identifier == pairedUUID
    }

    private func registerDiscovered(_ p: CBPeripheral, rssi: Int, localName: String? = nil) {
        discoveredPeripherals[p.identifier] = p
        let name = p.name ?? localName ?? "WHOOP 4.0"
        discoveredStraps[p.identifier] = DiscoveredStrap(id: p.identifier, name: name, rssi: rssi)
        publishDiscovered()
    }

    private func publishDiscovered() {
        let sorted = discoveredStraps.values.sorted {
            $0.rssi == $1.rssi ? $0.name < $1.name : $0.rssi > $1.rssi
        }
        onDiscoveredChanged?(sorted)
    }

    // MARK: - Connection internals

    private func beginConnect(_ target: CBPeripheral) {
        if let current = peripheral, current.identifier != target.identifier {
            central.cancelPeripheralConnection(current)
        }
        peripheral = target
        target.delegate = self
        status.peripheralId = target.identifier
        status.peripheralName = target.name ?? status.peripheralName ?? "WHOOP 4.0"
        setState(.connecting)
        log("Connexion à \(status.peripheralName ?? "WHOOP")…")
        // `connect` n'expire jamais : iOS garde la demande en attente et reconnecte en arrière-plan.
        central.connect(
            target,
            options: [
                CBConnectPeripheralOptionNotifyOnConnectionKey: true,
                CBConnectPeripheralOptionNotifyOnDisconnectionKey: true
            ]
        )
        scheduleReconnectCheck()
    }

    /// Tente de rattacher le bracelet appairé (retrieve → connect), sinon scan silencieux.
    private func attemptReconnectToPaired() {
        guard central.state == .poweredOn, autoReconnect, !reconnectHeld, let uuid = pairedUUID else { return }
        if let current = peripheral, current.identifier == uuid, current.state == .connected {
            if cmdCharacteristic == nil { current.discoverServices(UUIDs.discovered) }
            return
        }
        let known = central.retrievePeripherals(withIdentifiers: [uuid]).first
            ?? central.retrieveConnectedPeripherals(withServices: [UUIDs.service]).first(where: { $0.identifier == uuid })
        if let known {
            beginConnect(known)
        } else {
            // Inconnu d'iOS : scan en tâche de fond, connexion auto dès qu'il est vu.
            log("Bracelet appairé introuvable — scan de reprise")
            beginScan()
        }
    }

    private func scheduleReconnectCheck() {
        reconnectTask?.cancel()
        guard autoReconnect, !reconnectHeld, pairedUUID != nil else { return }
        let backoff = Const.reconnectBackoff
        let delay = backoff[min(reconnectAttempt, backoff.count - 1)]
        reconnectAttempt += 1
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            guard self.peripheral?.state != .connected else { return }
            self.attemptReconnectToPaired()
        }
    }

    private func teardownSession(reason: String?) {
        reconnectTask?.cancel()
        handshakeTimeoutTask?.cancel()
        settleTask?.cancel()
        historyWatchdogTask?.cancel()
        flushRealtime()
        journal.note("link-closed", ["reason": reason ?? ""])
        // Lot d'historique non acquitté : abandonné, le bracelet le renverra.
        pendingHistoryChunk.removeAll()
        pendingRawFrames.removeAll()
        historySyncActive = false
        handshakeStep = .done
        refusedNotify.removeAll()
        cmdCharacteristic = nil
        pendingNotifyUUIDs.removeAll()
        reassemblers.removeAll()
        status.liveHeartRate = nil
        status.liveRrMs = nil
        if let reason { log(reason) }
    }

    private func setState(_ state: StrapConnectionState) {
        guard status.state != state else { return }
        status.state = state
    }

    // MARK: - Pairing refused

    private nonisolated static func isPairingRefusal(_ error: Error?) -> Bool {
        guard let error else { return false }
        if let code = (error as? CBATTError)?.code {
            return [.insufficientAuthentication, .insufficientEncryption, .insufficientAuthorization].contains(code)
        }
        if let code = (error as? CBError)?.code {
            return [.peerRemovedPairingInformation, .encryptionTimedOut].contains(code)
        }
        return false
    }

    private func clearPairingRefusal() {
        pairingRetry.reset()
        reconnectHeld = false
        if status.pairingRefused { status.pairingRefused = false }
    }

    /// Says it on screen, lets go of the strap and tries again later, then stops: insisting every two
    /// seconds would only drain the strap.
    private func pairingWasRefused() {
        guard !reconnectHeld else { return }
        reconnectHeld = true
        status.pairingRefused = true
        teardownSession(reason: "Le bracelet refuse l'appairage")
        if let peripheral { central.cancelPeripheralConnection(peripheral) }
        setState(.disconnected)
        guard let delay = pairingRetry.refused() else {
            log("Nouveaux essais arrêtés")
            return
        }
        log("Nouvel essai dans \(Int(delay)) s")
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            self.reconnectHeld = false
            self.attemptReconnectToPaired()
        }
    }

    // MARK: - Handshake

    private func beginHandshakeIfReady() {
        guard handshakeStep == .done, cmdCharacteristic != nil, pendingNotifyUUIDs.isEmpty else { return }
        setState(.handshaking)
        log("Notifications actives — initialisation")
        handshakeStep = .battery
        sendHandshakeCommand()
    }

    private func sendHandshakeCommand() {
        let command: Data
        switch handshakeStep {
        case .battery:
            command = Data(Whoop4Command.getBatteryLevel(seq: nextSeq()))
        case .hello:
            command = Data(Whoop4Command.getHelloHarvard(seq: nextSeq()))
        case .clock, .clockLegacy:
            command = Whoop4Command.setClock(
                unix: UInt32(Date().timeIntervalSince1970), legacy: handshakeStep == .clockLegacy, seq: nextSeq()
            )
        case .stopRaw:
            command = Data(Whoop4Command.stopRawR10R11(seq: nextSeq()))
        case .realtimeHR:
            command = Data(Whoop4Command.toggleRealtimeHR(enabled: true, seq: nextSeq()))
        case .done:
            return
        }
        write(command)
        let expected = handshakeStep
        let timeout = expected == .battery ? Const.pairingTimeoutSeconds : Const.handshakeStepTimeoutSeconds
        handshakeTimeoutTask?.cancel()
        handshakeTimeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(timeout))
            guard !Task.isCancelled, let self, self.handshakeStep == expected else { return }
            self.log("Délai dépassé à l'étape \(expected.rawValue + 1)/\(HandshakeStep.done.rawValue) — on continue")
            self.advanceHandshake()
        }
    }

    private func advanceHandshake() {
        handshakeTimeoutTask?.cancel()
        guard let next = HandshakeStep(rawValue: handshakeStep.rawValue + 1) else { return }
        handshakeStep = next
        if next == .done {
            // The first reading waits for the link to settle, just below.
            syncSchedule.started(at: Date())
            setState(.connected)
            log("Bracelet prêt — flux temps réel 1 Hz actif")
            settleTask?.cancel()
            settleTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(Const.historySettleSeconds))
                guard !Task.isCancelled, let self, self.peripheral?.state == .connected else { return }
                self.triggerHistorySync()
            }
        } else {
            sendHandshakeCommand()
        }
    }

    /// Everything about the last connection is forgotten: the strap stops its heavy signal by itself.
    private func startRawSession(_ note: String, _ peripheral: CBPeripheral) {
        tap.reset()
        skippedBeforeBatch = 0
        fullSignalAsked = false
        lastFullSignalAt = nil
        detailsAskedAt = nil
        hasReadStandardServices = false
        journal.note(note, [
            "strap": peripheral.identifier.uuidString,
            "timeZone": TimeZone.current.identifier,
            "secondsFromUTC": String(TimeZone.current.secondsFromGMT()),
        ])
    }

    // MARK: - Writes

    private func nextSeq() -> UInt8 {
        sequence &+= 1
        return sequence
    }

    private func write(_ data: Data) {
        guard let peripheral, let cmdCharacteristic else { return }
        journal.append(.sent, channel: 2, payload: data)
        peripheral.writeValue(data, for: cmdCharacteristic, type: .withResponse)
    }

    // MARK: - Incoming frames

    /// Kept before anything tries to understand it: a mistake further on cannot lose a measure.
    private func keepRaw(characteristic uuid: CBUUID, data: Data) {
        let channel = Self.channel(of: uuid)
        let tapped = tap.tap(channel: channel, data)
        let isAnswer = uuid != UUIDs.standardHRMeasurement && uuid != UUIDs.batteryLevel && !UUIDs.notifying.contains(uuid)
        journal.append(isAnswer ? .read : tapped.kind, channel: channel, lane: tapped.lane, payload: tapped.payload)
        if tapped.lane == .stream { lastFullSignalAt = Date() }
        onRawReceived?(tapped.lane)
    }

    /// `6108000N` gives N, a standard characteristic its 16-bit number.
    private static func channel(of uuid: CBUUID) -> UInt16 {
        let bytes = [UInt8](uuid.data)
        let last = bytes.count >= 4 ? 2 : 0
        guard bytes.count >= last + 2 else { return 0 }
        return UInt16(bytes[last]) << 8 | UInt16(bytes[last + 1])
    }

    private func handleNotification(characteristic uuid: CBUUID, data: Data) {
        keepRaw(characteristic: uuid, data: data)
        if uuid == UUIDs.batteryLevel {
            // WHOOP 4.0's standard GATT 0x2A19 frequently emits stale/bogus 10% (0x0A) readings
            // even at >90% charge. Keep the raw frame in the journal above, but drive the UI
            // exclusively from proprietary GET_BATTERY_LEVEL (cmd 26) and EVENT #3 (BATTERY_LEVEL).
            return
        }
        guard uuid == UUIDs.standardHRMeasurement || UUIDs.notifying.contains(uuid) else { return }
        if uuid == UUIDs.standardHRMeasurement {
            handleStandardHR(data)
            return
        }
        let receivedAt = Date()
        let frames = reassemblers[uuid, default: Whoop4FrameReassembler()].append(data)
        for frame in frames {
            if uuid == UUIDs.data,
               let magnitudes = Whoop4RawDataDecoder.decodeAccelMagnitudes(from: frame) {
                onImuFrame?(magnitudes, receivedAt)
            }
            if frame.packetType == Const.historyFrameType {
                // Kept as received, whether or not this version can read it.
                pendingRawFrames.append(frame.rawFrame)
                if historySyncActive { armHistoryWatchdog() }
            }
            let packet = Whoop4Decoder.decode(frame: frame)
            handle(packet: packet)
        }
    }

    private func handle(packet: Whoop4Packet) {
        switch packet {
        case .batteryLevel(let percent):
            status.batteryPercent = percent
            log("Batterie : \(Int(percent.rounded())) %")

        case .helloHarvard(let serial):
            status.serialNumber = serial
            log("Identifiant du bracelet reçu")

        case .realtimeHR(let sample):
            lastProprietarySampleAt = Date()
            ingestRealtime(sample)

        case .historicalRecord(let sample):
            pendingHistoryChunk.append(sample)

        case .unreadableHistory(let version):
            if unreadableVersions.insert(version).inserted {
                log("Mesures au format \(version) non lues, copie brute gardée")
            }

        case .historyStart:
            // The strap sends again, from the start, all that was not acknowledged.
            pendingHistoryChunk.removeAll()
            pendingRawFrames.removeAll()
            skippedBeforeBatch = reassemblers[UUIDs.data]?.skippedBytes ?? 0
            if historySyncActive { armHistoryWatchdog() }
            log("Transfert historique démarré")

        case .historyEnd(let unix, let ackBlock8):
            let trimCursor: UInt32 = if ackBlock8.count >= 4 {
                UInt32(ackBlock8[ackBlock8.startIndex])
                    | (UInt32(ackBlock8[ackBlock8.startIndex + 1]) << 8)
                    | (UInt32(ackBlock8[ackBlock8.startIndex + 2]) << 16)
                    | (UInt32(ackBlock8[ackBlock8.startIndex + 3]) << 24)
            } else {
                unix
            }
            commitHistoryChunk(trimCursor: trimCursor) { seq in
                Whoop4Command.historicalDataResult(ackBlock8: ackBlock8, seq: seq)
            }

        case .historyComplete:
            historyWatchdogTask?.cancel()
            historyWatchdogTask = nil
            historySyncActive = false
            flushRealtime()
            pendingHistoryChunk.removeAll()
            pendingRawFrames.removeAll()
            finishSync()

        case .commandResponse, .event, .unknown:
            break
        }
    }

    private func handleStandardHR(_ data: Data) {
        // La mesure HR standard n'est qu'un secours : on l'ignore si le flux propriétaire est actif.
        if let last = lastProprietarySampleAt, Date().timeIntervalSince(last) < 3 { return }
        let nowUnix = Int64(Date().timeIntervalSince1970)
        guard let sample = Whoop4Decoder.decodeStandardHRMeasurement(data, timestamp: nowUnix) else { return }
        ingestRealtime(sample)
    }

    // MARK: - Realtime

    private func ingestRealtime(_ sample: BleSensorSample) {
        let now = Int64(Date().timeIntervalSince1970)
        if Whoop4LiveClock.isWrong(strap: sample.timestamp, now: now), !clockWarned {
            clockWarned = true
            log("L'heure du bracelet est fausse — heure de l'iPhone utilisée")
        }
        let sample = sample.at(Whoop4LiveClock.timestamp(strap: sample.timestamp, now: now))
        status.liveHeartRate = sample.heartRate
        status.liveRrMs = sample.rrIntervalsMs.last
        status.onWrist = sample.skinContact
        status.lastSampleAt = Date()

        pendingRealtime.append(sample)
        if pendingRealtime.count >= Const.realtimeFlushBatch {
            flushRealtime()
        }
        onRealtimeSample?(sample)
        // Live measures wake the app even in the background: they set the pace of the regular reading.
        syncMemoryIfDue()
    }

    private func flushRealtime() {
        guard !pendingRealtime.isEmpty else { return }
        do {
            _ = try NoopSQLiteStore.shared.upsertSamples(pendingRealtime)
            pendingRealtime.removeAll(keepingCapacity: true)
            status.totalStoredSamples = NoopSQLiteStore.shared.totalSampleCount()
        } catch {
            // On conserve le tampon (plafonné) et on réessaiera au prochain lot.
            if pendingRealtime.count > Const.realtimeBufferCap {
                pendingRealtime.removeFirst(pendingRealtime.count - Const.realtimeBufferCap)
            }
            log("Écriture SQLite temps réel échouée")
        }
    }

    // MARK: - History (durable commit-then-ACK)

    private func commitHistoryChunk(trimCursor: UInt32, makeAck: (UInt8) -> Data) {
        let chunk = pendingHistoryChunk
        let frames = pendingRawFrames
        let skipped = reassemblers[UUIDs.data]?.skippedBytes ?? 0
        let isDamaged = skipped > skippedBeforeBatch
        skippedBeforeBatch = skipped
        if batchGuard.shouldHold(damaged: isDamaged, cursor: trimCursor) {
            askForBatchAgain()
            return
        }
        do {
            // The raw journal first: once acknowledged, the strap erases its own copy.
            try journal.sync(.strap)
            try NoopSQLiteStore.shared.commitHistoryBatch(samples: chunk, rawFrames: frames, trimCursor: trimCursor)
        } catch {
            // PAS d'ACK : le bracelet conserve ces données et les renverra.
            log("Écriture SQLite échouée — ACK retenu (\(frames.count) enreg.)")
            return
        }

        // Commit durable réussi → on peut acquitter.
        write(makeAck(nextSeq()))
        pendingHistoryChunk.removeAll(keepingCapacity: true)
        pendingRawFrames.removeAll(keepingCapacity: true)
        recordsInThisSync += frames.count
        status.historyRecordsSyncedThisSession += chunk.count
        status.totalStoredSamples = NoopSQLiteStore.shared.totalSampleCount()
        status.lastHistorySyncAt = Date()
        log("Lot historique enregistré : \(chunk.count) enreg.")
        onHistoryChunkCommitted?(chunk.count)
        if historySyncActive { armHistoryWatchdog() }
    }

    /// Without an acknowledgement the strap keeps the batch and sends it again.
    private func askForBatchAgain() {
        log("Lot abîmé — redemandé au bracelet")
        journal.note("batch-held")
        historyWatchdogTask?.cancel()
        historySyncActive = false
        pendingHistoryChunk.removeAll()
        pendingRawFrames.removeAll()
        settleTask?.cancel()
        settleTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Const.batchRetrySeconds))
            guard !Task.isCancelled, let self, self.peripheral?.state == .connected else { return }
            self.triggerHistorySync()
        }
    }

    // MARK: - Full signal and details

    /// Turns the heavy signal on or off, as wanted now. Left alone while the memory is being read: the
    /// strap needs the whole link for it.
    func updateFullSignal() {
        guard peripheral?.state == .connected, cmdCharacteristic != nil, handshakeStep == .done,
              status.state == .connected else { return }
        if wantsFullSignal() {
            let isFlowing = lastFullSignalAt.map { Date().timeIntervalSince($0) < Const.fullSignalSilence } ?? false
            guard !fullSignalAsked || !isFlowing else { return }
            fullSignalAsked = true
            write(Whoop4Command.startRawR10R11(seq: nextSeq()))
            log("Signal complet demandé")
        } else if fullSignalAsked {
            fullSignalAsked = false
            write(Whoop4Command.stopRawR10R11(seq: nextSeq()))
            log("Signal complet arrêté")
        }
    }

    /// Versions, stored range, position and battery: only reads, once an hour. The answers go to the journal.
    private func askForDetails() {
        guard peripheral?.state == .connected, handshakeStep == .done else { return }
        if !hasReadStandardServices {
            hasReadStandardServices = true
            for service in peripheral?.services ?? []
            where [UUIDs.deviceInformation, UUIDs.batteryService].contains(service.uuid) {
                peripheral?.discoverCharacteristics(nil, for: service)
            }
        }
        guard detailsAskedAt.map({ abs(Date().timeIntervalSince($0)) > Const.detailsInterval }) ?? true else { return }
        detailsAskedAt = Date()
        for command in Whoop4Command.readOnlyCommands {
            if let frame = Whoop4Command.readOnly(command, seq: nextSeq()) { write(frame) }
        }
        write(Whoop4Command.getBatteryLevel(seq: nextSeq()))
    }

    private func armHistoryWatchdog() {
        historyWatchdogTask?.cancel()
        historyWatchdogTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Const.historyWatchdogSeconds))
            guard !Task.isCancelled, let self else { return }
            self.historyWatchdogFired()
        }
    }

    private func historyWatchdogFired() {
        guard historySyncActive else { return }
        historySyncActive = false
        flushRealtime()
        if !pendingRawFrames.isEmpty {
            // Kept: a late end of batch would acknowledge them, so they must still be there to save.
            log("Synchro inactive — \(pendingRawFrames.count) enreg. en attente")
        }
        finishSync()
    }

    private func finishSync() {
        syncSchedule.finished(records: recordsInThisSync)
        status.lastHistorySyncAt = status.lastHistorySyncAt ?? Date()
        log("Synchro de la mémoire terminée")
        setState(peripheral?.state == .connected ? .connected : .disconnected)
        if peripheral?.state == .connected, handshakeStep == .done {
            write(Whoop4Command.getBatteryLevel(seq: nextSeq()))
        }
        askForDetails()
        updateFullSignal()
        if lastPruneAt.map({ Date().timeIntervalSince($0) > 86_400 }) ?? true {
            lastPruneAt = Date()
            Task.detached(priority: .utility) { try? NoopSQLiteStore.shared.pruneRawHistory() }
        }
    }

    // MARK: - Logging

    private func log(_ message: String) {
        var logs = status.recentLogs
        logs.append("\(logFormatter.string(from: Date())) · \(message)")
        if logs.count > Const.maxLogLines {
            logs.removeFirst(logs.count - Const.maxLogLines)
        }
        status.recentLogs = logs
    }
}

// MARK: - CBCentralManagerDelegate

extension Whoop4BLEManager: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        MainActor.assumeIsolated {
            switch state {
            case .poweredOn:
                log("Bluetooth activé")
                if status.state == .bluetoothUnavailable { setState(.disconnected) }
                if wantsScan { beginScan() }
                attemptReconnectToPaired()
            case .poweredOff:
                teardownSession(reason: "Bluetooth désactivé")
                // The planned try was cancelled with the session: turning Bluetooth on tries again.
                reconnectHeld = false
                isScanning = false
                setState(.bluetoothUnavailable)
            case .unauthorized:
                teardownSession(reason: "Accès Bluetooth refusé — autorisez l'application dans Réglages iOS")
                isScanning = false
                setState(.bluetoothUnavailable)
            case .unsupported:
                teardownSession(reason: "Bluetooth non supporté")
                setState(.bluetoothUnavailable)
            case .resetting, .unknown:
                break
            @unknown default:
                break
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        nonisolated(unsafe) let restored = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        MainActor.assumeIsolated {
            guard let target = restored.first(where: { $0.identifier == pairedUUID }) ?? restored.first else {
                log("Restauration iOS : aucun bracelet")
                return
            }
            log("Restauration iOS : reprise du bracelet")
            peripheral = target
            target.delegate = self
            discoveredPeripherals[target.identifier] = target
            status.peripheralId = target.identifier
            status.peripheralName = target.name ?? "WHOOP 4.0"
            if pairedUUID == nil { pairedUUID = target.identifier }

            switch target.state {
            case .connected:
                startRawSession("restored", target)
                setState(.handshaking)
                // Redécouvre les services puis ré-abonne les notifications.
                target.discoverServices(UUIDs.discovered)
            case .connecting:
                setState(.connecting)
            default:
                break
            }
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        nonisolated(unsafe) let discoveredPeripheral = peripheral
        nonisolated(unsafe) let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]
        let localName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let rssiValue = RSSI.intValue
        MainActor.assumeIsolated {
            guard isLikelyWhoop(name: discoveredPeripheral.name ?? localName, advertisedServices: services, peripheral: discoveredPeripheral) else {
                return
            }
            registerDiscovered(discoveredPeripheral, rssi: rssiValue, localName: localName)

            // Reprise automatique du bracelet appairé.
            if autoReconnect, !reconnectHeld, discoveredPeripheral.identifier == pairedUUID,
               self.peripheral?.state != .connected, self.peripheral?.state != .connecting {
                if !wantsScan { endScan() }
                beginConnect(discoveredPeripheral)
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        nonisolated(unsafe) let connectedPeripheral = peripheral
        MainActor.assumeIsolated {
            reconnectTask?.cancel()
            reconnectAttempt = 0
            self.peripheral = connectedPeripheral
            connectedPeripheral.delegate = self
            pairedUUID = connectedPeripheral.identifier
            cmdCharacteristic = nil
            pendingNotifyUUIDs.removeAll()
            reassemblers.removeAll()
            handshakeStep = .done
            refusedNotify.removeAll()
            clockWarned = false
            startRawSession("connected", connectedPeripheral)
            status.historyRecordsSyncedThisSession = 0
            status.peripheralId = connectedPeripheral.identifier
            status.peripheralName = connectedPeripheral.name ?? status.peripheralName
            setState(.handshaking)
            log("Connecté — découverte des services")
            connectedPeripheral.discoverServices(UUIDs.discovered)
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: Error?
    ) {
        let refused = Self.isPairingRefusal(error)
        MainActor.assumeIsolated {
            if refused {
                pairingWasRefused()
                return
            }
            log("Connexion échouée : \(error?.localizedDescription ?? "inconnue")")
            setState(.disconnected)
            scheduleReconnectCheck()
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        nonisolated(unsafe) let disconnectedPeripheral = peripheral
        let errorDescription = error?.localizedDescription
        let refused = Self.isPairingRefusal(error)
        MainActor.assumeIsolated {
            // Already let go after a refusal: the next try is planned.
            guard !reconnectHeld else { return }
            if refused {
                pairingWasRefused()
                return
            }
            let reason = errorDescription.map { "Déconnecté : \($0)" } ?? "Déconnecté"
            teardownSession(reason: reason)
            setState(.disconnected)
            guard autoReconnect, pairedUUID != nil else { return }
            // Demande de connexion persistante iOS + reprise avec backoff.
            if disconnectedPeripheral.identifier == pairedUUID {
                reconnectAttempt = 0
                beginConnect(disconnectedPeripheral)
            } else {
                scheduleReconnectCheck()
            }
        }
    }
}

// MARK: - CBPeripheralDelegate

extension Whoop4BLEManager: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        nonisolated(unsafe) let targetPeripheral = peripheral
        let errorDescription = error?.localizedDescription
        MainActor.assumeIsolated {
            if let errorDescription {
                log("Découverte des services échouée : \(errorDescription)")
                return
            }
            for service in targetPeripheral.services ?? [] {
                if service.uuid == UUIDs.service {
                    targetPeripheral.discoverCharacteristics(nil, for: service)
                } else if service.uuid == UUIDs.standardHRService {
                    targetPeripheral.discoverCharacteristics([UUIDs.standardHRMeasurement], for: service)
                }
            }
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        nonisolated(unsafe) let targetPeripheral = peripheral
        nonisolated(unsafe) let targetService = service
        let errorDescription = error?.localizedDescription
        MainActor.assumeIsolated {
            if let errorDescription {
                log("Découverte des caractéristiques échouée : \(errorDescription)")
                return
            }
            let characteristics = targetService.characteristics ?? []

            if targetService.uuid == UUIDs.standardHRService {
                if let hr = characteristics.first(where: { $0.uuid == UUIDs.standardHRMeasurement }) {
                    targetPeripheral.setNotifyValue(true, for: hr)
                }
                return
            }
            if [UUIDs.deviceInformation, UUIDs.batteryService].contains(targetService.uuid) {
                for characteristic in characteristics {
                    if characteristic.properties.contains(.read) { targetPeripheral.readValue(for: characteristic) }
                }
                return
            }
            guard targetService.uuid == UUIDs.service else { return }

            cmdCharacteristic = characteristics.first(where: { $0.uuid == UUIDs.cmdWrite })
            guard cmdCharacteristic != nil else {
                log("Caractéristique de commande 0002 introuvable")
                return
            }
            pendingNotifyUUIDs = Set(UUIDs.notifying.filter { id in characteristics.contains(where: { $0.uuid == id }) })
            if pendingNotifyUUIDs.isEmpty {
                log("Aucune caractéristique de notification trouvée")
                return
            }
            for characteristic in characteristics where pendingNotifyUUIDs.contains(characteristic.uuid) {
                targetPeripheral.setNotifyValue(true, for: characteristic)
            }
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        nonisolated(unsafe) let charUUID = characteristic.uuid
        nonisolated(unsafe) let target = characteristic
        let errorDescription = error?.localizedDescription
        let refused = Self.isPairingRefusal(error)
        MainActor.assumeIsolated {
            // Normal before pairing: asked again once the strap has accepted the first write.
            if refused { refusedNotify.append(target) }
            if let errorDescription {
                log("Notifications \(charUUID.uuidString.prefix(8)) : \(errorDescription)")
            }
            guard pendingNotifyUUIDs.remove(charUUID) != nil else { return }
            beginHandshakeIfReady()
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard error == nil, let data = characteristic.value else { return }
        nonisolated(unsafe) let charUUID = characteristic.uuid
        MainActor.assumeIsolated {
            handleNotification(characteristic: charUUID, data: data)
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didWriteValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        nonisolated(unsafe) let charUUID = characteristic.uuid
        nonisolated(unsafe) let target = peripheral
        let errorDescription = error?.localizedDescription
        let refused = Self.isPairingRefusal(error)
        MainActor.assumeIsolated {
            if refused {
                pairingWasRefused()
                return
            }
            if errorDescription == nil, handshakeStep == .battery {
                clearPairingRefusal()
                for characteristic in refusedNotify { target.setNotifyValue(true, for: characteristic) }
                refusedNotify.removeAll()
            }
            if let errorDescription {
                log("Écriture refusée : \(errorDescription)")
            }
            // Écriture confirmée (ou échec toléré) : étape suivante du handshake.
            if handshakeStep != .done, charUUID == UUIDs.cmdWrite {
                advanceHandshake()
            }
        }
    }
}
