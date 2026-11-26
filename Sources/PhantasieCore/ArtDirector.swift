import Foundation

public struct VisualDirection: Codable, Sendable, Equatable {
    public var scale: Float = 1
    public var rotation: Float = 0
    public var spread: Float = 1
    public var curvature: Float = 1
    public var hue: Float = 0
    public var centerX: Float = 0
    public var centerY: Float = 0
    public var closure: Float = 0
    public var emergence: Float = 1
    public var detail: Float = 1
    public static let neutral = VisualDirection()

    static func blend(_ a: Self, _ b: Self, fraction: Float) -> Self {
        let f = min(1, max(0, fraction))
        func mix(_ x: Float, _ y: Float) -> Float { x + (y - x) * f }
        return Self(scale: mix(a.scale, b.scale), rotation: mix(a.rotation, b.rotation), spread: mix(a.spread, b.spread),
            curvature: mix(a.curvature, b.curvature), hue: mix(a.hue, b.hue), centerX: mix(a.centerX, b.centerX), centerY: mix(a.centerY, b.centerY),
            closure: mix(a.closure, b.closure), emergence: mix(a.emergence, b.emergence), detail: mix(a.detail, b.detail))
    }
}

public struct DirectedSection: Codable, Sendable, Equatable {
    public let start: Double
    public let end: Double
    public let motif: Int
    public let composition: VisualDirection
}

public struct VisualScore: Codable, Sendable, Equatable {
    public let version: Int
    public let duration: Double
    public let boundarySource: String
    public let sections: [DirectedSection]
    public let endingStart: Double

    public func direction(at requestedTime: Double) -> VisualDirection {
        guard !sections.isEmpty, duration > 0 else { return .neutral }
        let time = requestedTime.isFinite ? min(duration, max(0, requestedTime)) : 0
        var low = 0, high = sections.count
        while low < high {
            let middle = (low + high) / 2
            if sections[middle].start <= time { low = middle + 1 } else { high = middle }
        }
        let index = max(0, low - 1)
        var direction = sections[index].composition
        // Center each transition on its musical boundary, with disjoint windows.
        for next in [index, index + 1] where next > 0 && next < sections.count {
            let previous = sections[next - 1], current = sections[next]
            let halfWindow = min(2.5, min(previous.end - previous.start, current.end - current.start) * 0.22)
            let boundary = current.start
            if halfWindow > 0, time >= boundary - halfWindow, time <= boundary + halfWindow {
                let fraction = Float((time - boundary + halfWindow) / (2 * halfWindow))
                direction = .blend(previous.composition, current.composition, fraction: smooth(fraction))
                break
            }
        }
        // Keep quiet artwork readable. Resolve geometry and accents rather than fading the song or labels.
        direction.emergence = 0.55 + 0.45 * smooth(Float(time / min(3, duration * 0.08)))
        direction.closure = smooth(Float((time - endingStart) / max(0.001, duration - endingStart)))
        direction.detail *= 1 - direction.closure * 0.75
        return direction
    }
}

private func smooth(_ input: Float) -> Float {
    let t = min(1, max(0, input))
    return t * t * (3 - 2 * t)
}

public enum ArtDirector {
    public static func plan(analysis: AudioAnalysis, nativeBoundaries: [Double]? = nil) throws -> VisualScore {
        guard analysis.duration.isFinite, analysis.duration > 0, analysis.hopDuration > 0 else {
            throw PhantasieError.message("Cannot direct an empty audio timeline.")
        }
        let duration = analysis.duration
        let native = nativeBoundaries?.filter { $0.isFinite && $0 >= 0 && $0 <= duration }
        let useNative = !(native?.isEmpty ?? true)
        let proposed = useNative ? native! : noveltyBoundaries(analysis)
        // Ignore duplicate, tiny, or out-of-range intervals; preserve a complete non-overlapping timeline.
        let minimumSpan = min(6, duration / 3)
        var boundaries: [Double] = [0]
        for boundary in proposed.sorted() where boundary > 0 && boundary < duration {
            if boundary - boundaries.last! >= minimumSpan, duration - boundary >= minimumSpan { boundaries.append(boundary) }
        }
        boundaries.append(duration)
        var representatives: [[Float]] = []
        var compositions: [VisualDirection] = []
        var sections: [DirectedSection] = []
        for i in 0..<boundaries.count - 1 {
            try Task.checkCancellation()
            let start = boundaries[i], end = boundaries[i + 1]
            let signature = fingerprint(analysis, start: start, end: end)
            let match = representatives.enumerated().map { ($0.offset, distance(signature, $0.element)) }.min { $0.1 < $1.1 }
            let motif: Int
            if let match, match.1 < 0.13 {
                motif = match.0
            } else {
                motif = representatives.count
                representatives.append(signature)
                compositions.append(composition(signature: signature, seed: analysis.seed, motif: motif))
            }
            sections.append(DirectedSection(start: start, end: end, motif: motif, composition: compositions[motif]))
        }
        return VisualScore(version: 1, duration: duration, boundarySource: useNative ? "Music Understanding" : "Spectral novelty",
            sections: sections, endingStart: duration - min(12, duration * 0.12))
    }

    private static func fingerprint(_ analysis: AudioAnalysis, start: Double, end: Double) -> [Float] {
        // Relative-time sampling lets a longer repeat resemble its shorter earlier passage.
        var bands = SIMD4<Float>(repeating: 0)
        var contour: [Float] = []
        for i in 0..<32 {
            let f = analysis.features(at: start + (end - start) * (Double(i) + 0.5) / 32)
            let sum = max(0.00001, f.bass + f.mids + f.treble)
            bands += SIMD4<Float>(f.bass / sum, f.mids / sum, f.treble / sum, f.width)
            contour.append(f.energy)
        }
        bands /= 32
        let mean = contour.reduce(0, +) / 32
        // Preserve overall dynamics as well as normalized phrase shape.
        return [bands.x, bands.y, bands.z, bands.w, mean] + contour.map { min(2, $0 / max(0.05, mean)) * 0.5 }
    }
    private static func distance(_ a: [Float], _ b: [Float]) -> Float {
        let timbre = zip(a.prefix(5), b.prefix(5)).reduce(Float(0)) { $0 + abs($1.0 - $1.1) } / 5
        let contour = zip(a.dropFirst(5), b.dropFirst(5)).reduce(Float(0)) { $0 + abs($1.0 - $1.1) } / 32
        return timbre * 0.75 + contour * 0.25
    }
    private static func composition(signature: [Float], seed: UInt32, motif: Int) -> VisualDirection {
        var state = UInt64(seed) ^ (UInt64(motif) &* 0x9E3779B97F4A7C15)
        func random() -> Float {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Float((state >> 40) & 0xFFFFFF) / Float(0xFFFFFF)
        }
        return VisualDirection(scale: 0.88 + signature[4] * 0.3, rotation: (random() - 0.5) * 0.85,
            spread: 0.65 + signature[3] * 0.65 + random() * 0.3, curvature: 0.7 + signature[2] * 0.5 + random() * 0.6,
            hue: (random() - 0.5) * 1.3, centerX: (random() - 0.5) * 0.2, centerY: (random() - 0.5) * 0.14,
            detail: 0.65 + signature[2] * 0.7)
    }
    private static func noveltyBoundaries(_ analysis: AudioAnalysis) -> [Double] {
        guard analysis.duration > 12 else { return [] }
        var boundaries: [Double] = [], last = 0.0
        var time = 6.0
        while time < analysis.duration - 6 {
            let before = fingerprint(analysis, start: time - 4, end: time)
            let after = fingerprint(analysis, start: time, end: time + 4)
            if time - last >= 8, distance(before, after) > 0.2 { boundaries.append(time); last = time; time += 6 }
            else { time += 1 }
        }
        return boundaries
    }
}
