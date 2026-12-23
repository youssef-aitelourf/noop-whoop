import Foundation
import XCTest
@testable import NoopCore

final class CoachTelemetryAndOpenRouterTests: XCTestCase {

    // MARK: - 1. CoachTelemetryBuilder Core Sports-Science Calculations

    func testTelemetryBuilderANSLoadSleepAndPrettyJSONRoundTrip() throws {
        let fixedRef = Date(timeIntervalSince1970: 1_765_800_000)
        let generated = SyntheticWhoopGenerator.generate(scenario: .peakTraining, seed: 42, referenceDate: fixedRef)
        let snapshot = NoopAnalyticsEngine.buildSnapshot(
            dataset: generated.dataset,
            journal: generated.journal,
            scenario: .peakTraining
        )
        let selectedDate = snapshot.latestDay.date
        let memory = [
            CoachMemoryItem(id: "mem-1", category: .goal, content: "Semi-marathon sous 1h25 en mars", createdAt: fixedRef),
            CoachMemoryItem(id: "mem-2", category: .injury, content: "Légère tension tendon d'Achille gauche", createdAt: fixedRef),
        ]

        let ctx = CoachTelemetryBuilder.build(
            snapshot: snapshot,
            selectedDate: selectedDate,
            athleteMemory: memory
        )

        XCTAssertEqual(ctx.selectedDate, selectedDate)
        XCTAssertEqual(ctx.dataMode, .synthetic)
        XCTAssertEqual(ctx.athleteMemory, memory)

        // ANS (Plews & Buchheit ln(rMSSD))
        let hrvToday = try XCTUnwrap(snapshot.latestDay.recovery?.score?.hrvRmssdMilli)
        XCTAssertEqual(try XCTUnwrap(ctx.lnRmssdToday), log(hrvToday), accuracy: 1e-6)
        XCTAssertNotNil(ctx.lnRmssd7dAvg)
        XCTAssertNotNil(ctx.lnRmssd28dBaseline)
        XCTAssertNotNil(ctx.hrvZScore)
        let cv = try XCTUnwrap(ctx.hrvCV7dPct)
        XCTAssertGreaterThan(cv, 0.0)
        XCTAssertLessThan(cv, 30.0)
        XCTAssertNotNil(ctx.rhrZScore)

        // Training Load (Gabbett ACWR + Foster Monotony + Seiler 80/20)
        XCTAssertGreaterThan(try XCTUnwrap(ctx.acuteLoad7d), 0.0)
        XCTAssertGreaterThan(try XCTUnwrap(ctx.chronicLoad28d), 0.0)
        XCTAssertEqual(try XCTUnwrap(ctx.acwr), try XCTUnwrap(ctx.acuteLoad7d) / XCTUnwrap(ctx.chronicLoad28d), accuracy: 1e-6)
        XCTAssertGreaterThan(try XCTUnwrap(ctx.monotonyIndex7d), 0.0)
        XCTAssertGreaterThan(try XCTUnwrap(ctx.workoutsLast7dCount), 0)

        let zd = try XCTUnwrap(ctx.zoneDistribution7d)
        let totalZones = zd.z1Minutes + zd.z2Minutes + zd.z3Minutes + zd.z4Minutes + zd.z5Minutes
        XCTAssertGreaterThan(totalZones, 0)
        XCTAssertTrue((0.0...100.0).contains(zd.polarizedLowIntensityPct))

        // Sleep & Circadian Architecture
        XCTAssertGreaterThan(try XCTUnwrap(ctx.sleepDurationHours), 0.0)
        XCTAssertGreaterThan(try XCTUnwrap(ctx.swsDeepPct), 0.0)
        XCTAssertGreaterThan(try XCTUnwrap(ctx.remPct), 0.0)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(ctx.circadianMidpointDriftMin), 0.0)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(ctx.disturbancesPerHour), 0.0)

        // prettyJSON round-trip (ISO-8601 + sorted keys)
        let jsonStr = CoachTelemetryBuilder.prettyJSON(ctx)
        XCTAssertTrue(jsonStr.contains("\n"))
        XCTAssertTrue(jsonStr.contains("\"acwr\""))
        XCTAssertTrue(jsonStr.contains("\"hrvCV7dPct\""))

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(CoachTelemetryContext.self, from: Data(jsonStr.utf8))
        XCTAssertEqual(decoded, ctx)
    }

    func testExactFormulasCircadianMidnightWrapAndIllnessTriggers() throws {
        // Build a deterministic 8-day dataset:
        // Days 1..7 are stable baseline; Day 8 has elevated skinTemp (+0.6°C) + respRate (+1.8 rpm)
        // Also test midnight wrap on sleep midpoints:
        // Alternate sleep 20:45 -> 02:45 (midpoint 23:45 = 1425m) and 21:15 -> 03:15 (midpoint 00:15 = 15m)
        // Circular drift around 00:00 must be ~15 min (not ~705 min!).
        let dates = [
            "2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04",
            "2026-12-05", "2026-12-06", "2026-12-07", "2026-12-08",
        ]
        let prevDates = [
            "2026-11-30", "2026-12-01", "2026-12-02", "2026-12-03",
            "2026-12-04", "2026-12-05", "2026-12-06", "2026-12-07",
        ]

        var cycles: [WhoopCycle] = []
        var recoveries: [WhoopRecovery] = []
        var sleeps: [WhoopSleep] = []
        var workouts: [WhoopWorkout] = []

        for idx in 0..<dates.count {
            let cid = idx + 1
            let isSickDay = idx == dates.count - 1
            let isEven = idx % 2 == 0
            let sleepStart = isEven ? "\(prevDates[idx])T20:45:00Z" : "\(prevDates[idx])T21:15:00Z"
            let sleepEnd = isEven ? "\(dates[idx])T02:45:00Z" : "\(dates[idx])T03:15:00Z"

            let dailyStrain = isSickDay ? 6.0 : 12.0
            let hrv = isSickDay ? 42.0 : 80.0
            let rhr = isSickDay ? 62.0 : 50.0
            let skinTemp = isSickDay ? 34.0 : 33.4 // +0.6°C delta
            let respRate = isSickDay ? 16.3 : 14.5 // +1.8 rpm delta
            let spo2 = isSickDay ? 94.2 : 97.5     // < 95.0%

            cycles.append(
                WhoopCycle(
                    id: cid,
                    userId: 1,
                    createdAt: "\(dates[idx])T06:00:00Z",
                    updatedAt: "\(dates[idx])T22:00:00Z",
                    start: sleepStart,
                    end: "\(dates[idx])T22:00:00Z",
                    timezoneOffset: "+00:00",
                    scoreState: .scored,
                    score: WhoopCycleScore(strain: dailyStrain, kilojoules: 8000, averageHeartRate: 70, maxHeartRate: 175)
                )
            )

            recoveries.append(
                WhoopRecovery(
                    cycleId: cid,
                    sleepId: "sleep-\(cid)",
                    userId: 1,
                    createdAt: "\(dates[idx])T06:05:00Z",
                    updatedAt: "\(dates[idx])T06:05:00Z",
                    scoreState: .scored,
                    score: WhoopRecoveryScore(
                        userCalibrating: false,
                        recoveryScore: isSickDay ? 22.0 : 80.0,
                        restingHeartRate: rhr,
                        hrvRmssdMilli: hrv,
                        spo2Percentage: spo2,
                        skinTempCelsius: skinTemp
                    )
                )
            )

            sleeps.append(
                WhoopSleep(
                    id: "sleep-\(cid)",
                    cycleId: cid,
                    userId: 1,
                    createdAt: sleepEnd,
                    updatedAt: sleepEnd,
                    start: sleepStart,
                    end: sleepEnd,
                    timezoneOffset: "+00:00",
                    nap: false,
                    scoreState: .scored,
                    score: WhoopSleepScore(
                        stageSummary: WhoopSleepStageSummary(
                            totalInBedTimeMilli: 21_600_000,
                            totalAwakeTimeMilli: 1_600_000,
                            totalNoDataTimeMilli: 0,
                            totalLightSleepTimeMilli: 10_000_000,
                            totalSlowWaveSleepTimeMilli: 5_000_000,
                            totalRemSleepTimeMilli: 5_000_000,
                            sleepCycleCount: 4,
                            disturbanceCount: 4
                        ),
                        sleepNeeded: WhoopSleepNeeded(
                            baselineMilli: 27_000_000,
                            needFromSleepDebtMilli: 1_800_000,
                            needFromRecentStrainMilli: 0,
                            needFromRecentNapMilli: 0
                        ),
                        respiratoryRate: respRate,
                        sleepPerformancePercentage: 85.0,
                        sleepConsistencyPercentage: 90.0,
                        sleepEfficiencyPercentage: 92.6
                    )
                )
            )

            // 60-min workout with 48 min in Z1+Z2 (80%) and 12 min in Z4 (20%)
            workouts.append(
                WhoopWorkout(
                    id: "w-\(cid)",
                    userId: 1,
                    createdAt: "\(dates[idx])T18:00:00Z",
                    updatedAt: "\(dates[idx])T18:00:00Z",
                    start: "\(dates[idx])T17:00:00Z",
                    end: "\(dates[idx])T18:00:00Z",
                    timezoneOffset: "+00:00",
                    sportId: 0,
                    sportName: "Running",
                    scoreState: .scored,
                    score: WhoopWorkoutScore(
                        strain: dailyStrain,
                        averageHeartRate: 142,
                        maxHeartRate: 174,
                        kilojoules: 2100,
                        percentRecorded: 100,
                        zoneDurations: WhoopZoneDurations(
                            zoneZeroMilli: 0,
                            zoneOneMilli: 1_200_000, // 20m
                            zoneTwoMilli: 1_680_000, // 28m
                            zoneThreeMilli: 0,
                            zoneFourMilli: 720_000,  // 12m
                            zoneFiveMilli: 0
                        )
                    )
                )
            )
        }

        let dataset = WhoopDataset(
            source: .live,
            generatedAt: "2026-12-08T12:00:00Z",
            profile: WhoopProfile(userId: 1, email: "test@noop.dev", firstName: "Youssef", lastName: "Test"),
            bodyMeasurement: WhoopBodyMeasurement(heightMeter: 1.80, weightKilogram: 75.0, maxHeartRate: 192),
            cycles: cycles,
            recoveries: recoveries,
            sleeps: sleeps,
            workouts: workouts
        )
        let snapshot = NoopAnalyticsEngine.buildSnapshot(dataset: dataset, journal: [:], scenario: .balanced)

        // Day 7 (2026-12-07) should have .low illness risk and exact 80% polarized low intensity
        let healthyCtx = CoachTelemetryBuilder.build(snapshot: snapshot, selectedDate: "2026-12-07", athleteMemory: [])
        XCTAssertEqual(healthyCtx.illnessRiskLevel, .low)
        XCTAssertTrue(healthyCtx.illnessTriggers.isEmpty)
        XCTAssertEqual(try XCTUnwrap(healthyCtx.zoneDistribution7d).polarizedLowIntensityPct, 80.0, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(healthyCtx.swsDeepPct), 25.0, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(healthyCtx.remPct), 25.0, accuracy: 0.01)

        // Midnight wrap drift: 4 nights at 23:45 and 3 nights at 00:15 -> ~14.85 min (strictly < 20 min!)
        let drift = try XCTUnwrap(healthyCtx.circadianMidpointDriftMin)
        XCTAssertLessThan(drift, 20.0, "Midnight wrap must produce small circular SD (~15 min), not ~700 min")
        XCTAssertGreaterThan(drift, 10.0)

        // Constant strain 12.0 across 7 days -> mean 12.0, SD 0 -> monotony = 12.0 / 0.5 = 24.0
        XCTAssertEqual(try XCTUnwrap(healthyCtx.acuteLoad7d), 12.0, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(healthyCtx.chronicLoad28d), 12.0, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(healthyCtx.acwr), 1.0, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(healthyCtx.monotonyIndex7d), 24.0, accuracy: 0.01)

        // Day 8 (2026-12-08) has skinTemp +0.6°C, respRate +1.8 rpm, spo2 94.2%, RHR elevated, HRV dropped -> .elevated
        let sickCtx = CoachTelemetryBuilder.build(snapshot: snapshot, selectedDate: "2026-12-08", athleteMemory: [])
        XCTAssertEqual(sickCtx.illnessRiskLevel, .elevated)
        XCTAssertGreaterThanOrEqual(sickCtx.illnessTriggers.count, 3)
        XCTAssertTrue(sickCtx.illnessTriggers.contains(where: { $0.contains("Température cutanée") }))
        XCTAssertTrue(sickCtx.illnessTriggers.contains(where: { $0.contains("Fréquence respiratoire") }))
        XCTAssertTrue(sickCtx.illnessTriggers.contains(where: { $0.contains("SpO2") }))
        XCTAssertFalse(sickCtx.illnessTriggers.contains(where: { $0.contains("z =") || $0.contains("vs base") }))
        XCTAssertEqual(try XCTUnwrap(sickCtx.skinTempDeltaC), 0.6, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(sickCtx.respiratoryRateDeltaRpm), 1.8, accuracy: 0.01)
    }

    // MARK: - 2. OpenRouter Auto-Detection, Masked Keys & Mocked HTTP Transport

    func testOpenRouterKeyDetectionMaskingAndEnv() throws {
        XCTAssertEqual(
            NoopCoachService.detectProvider(apiKey: "sk-or-v1-abcdef1234567890", preferred: .auto),
            .openrouter
        )
        XCTAssertEqual(
            NoopCoachService.detectProvider(apiKey: "sk-or-abcdef9876", preferred: .auto),
            .openrouter
        )
        // Must remain distinct from standard OpenAI sk- keys
        XCTAssertEqual(
            NoopCoachService.detectProvider(apiKey: "sk-proj-abcdef1234", preferred: .auto),
            .openai
        )
        XCTAssertEqual(
            NoopCoachService.maskedKeyPreview("sk-or-v1-abcdef1234567890"),
            "sk-or-••••7890"
        )

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noop-or-env-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        try "OPENROUTER_API_KEY=\"sk-or-v1-envkey9999\"\n".write(
            to: tempDir.appendingPathComponent(".env"),
            atomically: true,
            encoding: .utf8
        )
        let envDict = NoopCoachService.loadDotEnvIfPresent(at: tempDir)
        XCTAssertEqual(envDict["OPENROUTER_API_KEY"], "sk-or-v1-envkey9999")
        XCTAssertEqual(
            NoopCoachService.resolveEnvironmentApiKey(at: tempDir, processEnvironment: [:]),
            "sk-or-v1-envkey9999"
        )
    }

    func testOpenRouterMockedHTTPRequestAndSystemPromptTelemetry() async throws {
        MockOpenRouterURLProtocol.reset()

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockOpenRouterURLProtocol.self]
        let mockSession = URLSession(configuration: config)
        let coach = NoopCoachService(session: mockSession)

        let fixedRef = Date(timeIntervalSince1970: 1_765_800_000)
        let gen = SyntheticWhoopGenerator.generate(scenario: .balanced, seed: 42, referenceDate: fixedRef)
        let snapshot = NoopAnalyticsEngine.buildSnapshot(dataset: gen.dataset, journal: gen.journal, scenario: .balanced)
        let date = snapshot.latestDay.date
        let memory = [
            CoachMemoryItem(id: "m-goal", category: .goal, content: "Objectif Padel tournoi régional", createdAt: fixedRef),
        ]

        // Verify system prompt includes ACWR, HRV CV, and athlete memory
        let sysPrompt = coach.buildSystemPrompt(snapshot: snapshot, selectedDate: date, athleteMemory: memory)
        XCTAssertTrue(sysPrompt.contains("ACWR"))
        XCTAssertTrue(sysPrompt.contains("HRV CV 7j"))
        XCTAssertTrue(sysPrompt.contains("Objectif Padel tournoi régional"))

        let reply = await coach.reply(
            userMessage: "Analyse mon ACWR et mon profil autonome aujourd'hui.",
            history: [],
            snapshot: snapshot,
            selectedDate: date,
            apiKey: "sk-or-v1-mocked-openrouter-key-4242",
            provider: .auto,
            customModel: nil,
            athleteMemory: memory
        )

        XCTAssertEqual(reply.providerUsed, AiProvider.openrouter.rawValue)
        XCTAssertEqual(reply.modelUsed, NoopCoachService.defaultOpenRouterModel)
        XCTAssertEqual(reply.content, "Réponse OpenRouter validée : ACWR optimal et VFC stable.")

        let captured = try XCTUnwrap(MockOpenRouterURLProtocol.lastCapturedRequest())
        XCTAssertEqual(captured.url, "https://openrouter.ai/api/v1/chat/completions")
        XCTAssertEqual(captured.method, "POST")
        XCTAssertEqual(captured.headers["Authorization"], "Bearer sk-or-v1-mocked-openrouter-key-4242")
        XCTAssertEqual(captured.headers["HTTP-Referer"], "https://github.com/youssef-aitelourf/noop-whoop")
        XCTAssertEqual(captured.headers["X-Title"], "Performance Coach")

        let bodyObj = try XCTUnwrap(
            JSONSerialization.jsonObject(with: captured.body) as? [String: Any]
        )
        XCTAssertEqual(bodyObj["model"] as? String, NoopCoachService.defaultOpenRouterModel)
        let messages = try XCTUnwrap(bodyObj["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.first?["role"] as? String, "system")
        let systemContent = try XCTUnwrap(messages.first?["content"] as? String)
        XCTAssertTrue(systemContent.contains("ACWR"))
        XCTAssertTrue(systemContent.contains("HRV CV 7j"))
        XCTAssertTrue(systemContent.contains("Objectif Padel tournoi régional"))
    }

    func testLocalCoachWarnsInPlainWordsAndKeepsTheInjury() async {
        let fixedRef = Date(timeIntervalSince1970: 1_765_800_000)
        let gen = SyntheticWhoopGenerator.generate(scenario: .overreaching, seed: 42, referenceDate: fixedRef)
        let snapshot = NoopAnalyticsEngine.buildSnapshot(dataset: gen.dataset, journal: gen.journal, scenario: .overreaching)
        let date = snapshot.latestDay.date
        let memory = [
            CoachMemoryItem(id: "m-1", category: .injury, content: "Genou droit sensible sur fractionné", createdAt: fixedRef),
        ]

        let coach = NoopCoachService()
        let reply = await coach.reply(
            userMessage: "Fais-moi un bilan complet de ma charge et de ma VFC.",
            history: [],
            snapshot: snapshot,
            selectedDate: date,
            apiKey: nil,
            provider: .auto,
            customModel: nil,
            athleteMemory: memory
        )

        XCTAssertEqual(reply.providerUsed, NoopCoachService.localProviderId)
        XCTAssertFalse(reply.content.contains("ACWR"))
        XCTAssertFalse(reply.content.contains("#"))

        let training = await coach.reply(
            userMessage: "Quelle séance aujourd'hui ?", history: [], snapshot: snapshot, selectedDate: date,
            apiKey: nil, athleteMemory: memory
        )
        if !NoopCoachService.isAtRisk(CoachTelemetryBuilder.build(snapshot: snapshot, selectedDate: date, athleteMemory: [])) {
            XCTAssertTrue(training.content.contains("Genou droit sensible sur fractionné"), training.content)
        }
    }
}

// MARK: - Thread-Safe Mock URLProtocol for OpenRouter Tests

private final class MockOpenRouterURLProtocol: URLProtocol, @unchecked Sendable {
    struct CapturedRequest: Sendable {
        let url: String
        let method: String
        let headers: [String: String]
        let body: Data
    }

    private final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var captured: CapturedRequest?

        func reset() {
            lock.lock()
            defer { lock.unlock() }
            captured = nil
        }

        func set(_ request: CapturedRequest) {
            lock.lock()
            defer { lock.unlock() }
            captured = request
        }

        func get() -> CapturedRequest? {
            lock.lock()
            defer { lock.unlock() }
            return captured
        }
    }

    private static let state = State()

    static func reset() {
        state.reset()
    }

    static func lastCapturedRequest() -> CapturedRequest? {
        state.get()
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }

        let bodyData: Data
        if let httpBody = request.httpBody {
            bodyData = httpBody
        } else if let stream = request.httpBodyStream {
            stream.open()
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let read = stream.read(&buffer, maxLength: buffer.count)
                if read > 0 {
                    data.append(buffer, count: read)
                } else {
                    break
                }
            }
            stream.close()
            bodyData = data
        } else {
            bodyData = Data()
        }

        Self.state.set(
            CapturedRequest(
                url: url.absoluteString,
                method: request.httpMethod ?? "GET",
                headers: request.allHTTPHeaderFields ?? [:],
                body: bodyData
            )
        )

        let payload = """
        {
          "id": "chatcmpl-mock-openrouter",
          "choices": [
            {
              "message": {
                "role": "assistant",
                "content": "Réponse OpenRouter validée : ACWR optimal et VFC stable."
              }
            }
          ]
        }
        """

        let response = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(payload.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
