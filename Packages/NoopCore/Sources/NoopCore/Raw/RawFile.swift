import Foundation

/// A closed raw file, ready to be sent. Its name says everything the server needs to know.
public struct RawFile: Equatable, Sendable {
    public let url: URL
    public let lane: RawLane
    public let startedMs: Int64
    public let endedMs: Int64
    public let records: Int
    public let sha256: String
    public let size: Int

    static let pathExtension = "nraw"

    static func name(lane: RawLane, startedMs: Int64, endedMs: Int64, records: Int, sha256: String) -> String {
        "\(lane.rawValue)-\(startedMs)-\(endedMs)-\(records)-\(sha256).\(pathExtension)"
    }

    init?(url: URL) {
        guard url.pathExtension == Self.pathExtension else { return nil }
        let parts = url.deletingPathExtension().lastPathComponent.split(separator: "-")
        guard parts.count == 5, let lane = RawLane(rawValue: String(parts[0])),
              let started = Int64(parts[1]), let ended = Int64(parts[2]), let records = Int(parts[3]),
              parts[4].count == 64
        else { return nil }
        self.url = url
        self.lane = lane
        startedMs = started
        endedMs = ended
        self.records = records
        sha256 = String(parts[4])
        size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }
}
