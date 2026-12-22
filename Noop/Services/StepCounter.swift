import Foundation

enum StepCounter {
    static var isAvailable: Bool { false }
    static var isAuthorized: Bool { false }
    static var isDenied: Bool { false }

    static func lastWeek() async throws -> [String: Int] { [:] }
}
