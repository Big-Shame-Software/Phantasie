import Foundation
import AVFoundation
import MusicUnderstanding

public struct MusicalFeatures: Codable, Sendable {
    public var energy: Float = 0
    public var bass: Float = 0
    public var mids: Float = 0
    public var treble: Float = 0
    public var onset: Float = 0
    public var width: Float = 0
    public var motion: Float = 0
    public var beat: Float = 0
    public var vocal: Float = 0
}

public struct MusicalScore: Sendable {
    public let result: MusicUnderstandingSession.SessionResult
    public static func analyze(_ url: URL) async throws -> MusicalScore {
        let session = try await MusicUnderstandingSession(asset: AVURLAsset(url: url))
        return try await withTaskCancellationHandler {
            let result = try await session.analyze()
            try Task.checkCancellation()
            return MusicalScore(result: result)
        } onCancel: { Task { await session.cancel() } }
    }
    public var sectionBoundaries: [Double]? {
        guard let structure = result.structure else { return nil }
        let ranges = structure.sections.isEmpty ? structure.segments : structure.sections
        let boundaries = ranges.flatMap { [$0.start.seconds, $0.end.seconds] }.filter { $0.isFinite }
        return boundaries.isEmpty ? nil : boundaries
    }
    public func applying(to input: MusicalFeatures, at time: Double) -> MusicalFeatures {
        var output = input
        if let beats = result.rhythm?.beats {
            // Binary search avoids scanning an entire song's beat list for each frame.
            var low = 0, high = beats.count
            while low < high {
                let middle = (low + high) / 2
                if beats[middle].seconds <= time { low = middle + 1 } else { high = middle }
            }
            if low > 0 { output.beat = Float(exp(-max(0, time - beats[low - 1].seconds) / 0.16)) }
        }
        if let activity = result.instrumentActivity?.activity[.vocal], !activity.isEmpty {
            var low = 0, high = activity.count
            while low < high {
                let middle = (low + high) / 2
                if activity[middle].time.seconds <= time { low = middle + 1 } else { high = middle }
            }
            let index = max(0, low - 1)
            let current = activity[index]
            if time >= current.time.seconds {
                let next = activity[min(index + 1, activity.count - 1)]
                let span = next.time.seconds - current.time.seconds
                let fraction = span > 0 ? Float(min(1, max(0, (time - current.time.seconds) / span))) : 0
                output.vocal = min(1, max(0, current.value + (next.value - current.value) * fraction))
            }
        }
        return output
    }
}
