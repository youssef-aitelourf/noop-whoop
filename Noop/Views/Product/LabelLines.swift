import CoreGraphics
import Foundation
import ImageIO
import Vision

/// Rebuilds the rows of a table from the pieces of text Vision finds.
enum LabelLines {
    private struct Piece {
        let text: String
        let center: CGPoint
        let height: CGFloat

        /// Position along the rows, and across them, once the tilt is removed.
        func along(_ tilt: CGFloat) -> CGFloat { center.x * cos(tilt) + center.y * sin(tilt) }
        func across(_ tilt: CGFloat) -> CGFloat { center.y * cos(tilt) - center.x * sin(tilt) }
    }

    static func read(_ image: CGImage, orientation: CGImagePropertyOrientation) throws -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["fr-FR", "en-US"]
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image, orientation: orientation).perform([request])

        let isSideways = [.left, .leftMirrored, .right, .rightMirrored].contains(orientation)
        let width = CGFloat(isSideways ? image.height : image.width)
        let height = CGFloat(isSideways ? image.width : image.height)
        return rows(request.results ?? [], width: width, height: height)
    }

    /// Top to bottom, then left to right. Columns are separated by a tab.
    private static func rows(
        _ observations: [VNRecognizedTextObservation], width: CGFloat, height: CGFloat
    ) -> [String] {
        func pixels(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * width, y: point.y * height) }

        let pieces = observations.compactMap { observation -> Piece? in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            let top = pixels(observation.topLeft), bottom = pixels(observation.bottomLeft)
            let far = pixels(observation.bottomRight)
            return Piece(
                text: text,
                center: CGPoint(x: (top.x + far.x) / 2, y: (top.y + far.y) / 2),
                height: hypot(top.x - bottom.x, top.y - bottom.y)
            )
        }
        guard !pieces.isEmpty else { return [] }
        let usual = pieces.map(\.height).sorted()[pieces.count / 2]

        // The longest pieces give a first idea of the slope of the text.
        let slopes = observations
            .map { observation -> (angle: CGFloat, length: CGFloat) in
                let left = pixels(observation.topLeft), right = pixels(observation.topRight)
                return (atan2(right.y - left.y, right.x - left.x), hypot(right.x - left.x, right.y - left.y))
            }
            .sorted { $0.length > $1.length }
        let longest = slopes.prefix(max(1, slopes.count / 2)).map(\.angle).sorted()
        let rough = longest.isEmpty ? 0 : longest[longest.count / 2]
        let tilt = sharpest(around: rough, pieces: pieces, height: usual)

        var rows: [[Piece]] = []
        // Vision counts from the bottom: the highest y comes first.
        for piece in pieces.sorted(by: { $0.across(tilt) > $1.across(tilt) }) {
            if let row = rows.last,
               abs(row.map { $0.across(tilt) }.reduce(0, +) / CGFloat(row.count) - piece.across(tilt)) < usual * 0.6 {
                rows[rows.count - 1].append(piece)
            } else {
                rows.append([piece])
            }
        }
        return rows.map { row in row.sorted { $0.along(tilt) < $1.along(tilt) }.map(\.text).joined(separator: "\t") }
    }

    /// The slope, within 2 degrees of the first idea, at which the pieces line up best.
    /// Looking further could pair a name with the figures of the next row.
    private static func sharpest(around rough: CGFloat, pieces: [Piece], height: CGFloat) -> CGFloat {
        func score(_ tilt: CGFloat) -> CGFloat {
            let rows = pieces.map { $0.across(tilt) }
            var score: CGFloat = 0
            for (index, row) in rows.enumerated() {
                for other in rows[(index + 1)...] {
                    let gap = (row - other) / (height * 0.3)
                    score += exp(-gap * gap)
                }
            }
            return score
        }
        let step = CGFloat.pi / 900
        let tilts = (-10...10).map { rough + CGFloat($0) * step }
        return tilts.max { score($0) < score($1) } ?? rough
    }
}
