import Foundation
import Metal
import OSLog

/// What the artwork needs from a recording, worked out once and shared by the live preview and the export.
public struct SongPlan: Sendable {
    public let analysis: AudioAnalysis
    public let score: MusicalScore?
    public let visualScore: VisualScore
    public var duration: Double { analysis.duration }

    /// Analyses a recording that AVAudioFile can read (see `AudioSourcePreparer`).
    public static func make(readableSource: URL, stage: @escaping @Sendable (String) -> Void = { _ in }) async throws -> SongPlan {
        stage("Analyzing recording")
        let analysis = try AudioAnalyzer.analyze(readableSource)
        stage("Understanding rhythm and instruments")
        let score: MusicalScore?
        do { score = try await MusicalScore.analyze(readableSource) }
        catch is CancellationError { throw CancellationError() }
        catch {
            score = nil
            Logger(subsystem: "io.github.big-shame-software.Phantasie", category: "Analysis").warning("Music Understanding unavailable; using spectral analysis: \(error.localizedDescription, privacy: .public)")
        }
        try Task.checkCancellation()
        stage("Composing visual score")
        let visualScore = try ArtDirector.plan(analysis: analysis, nativeBoundaries: score?.sectionBoundaries)
        return SongPlan(analysis: analysis, score: score, visualScore: visualScore)
    }

    /// The shader inputs for the frame at `time`. The export and the live preview both draw from this.
    func frame(at time: Double, labelTiming: LabelTiming.Mode, hasLabel: Bool) -> FrameInputs {
        let features = analysis.features(at: time)
        return FrameInputs(features: score?.applying(to: features, at: time) ?? features,
            labelOpacity: hasLabel ? LabelTiming.opacity(at: time, duration: analysis.duration, mode: labelTiming) : 0,
            direction: visualScore.direction(at: time))
    }
}

struct FrameInputs {
    let features: MusicalFeatures
    let labelOpacity: Float
    let direction: VisualDirection
}

/// Draws a song's artwork on demand for a given time, for playback in the app. No file is written.
public final class LivePreview {
    public let width: Int
    public let height: Int
    public var device: MTLDevice { renderer.device }
    private let renderer: MetalFrameRenderer
    private let plan: SongPlan
    private let labelTiming: LabelTiming.Mode
    private let hasLabel: Bool

    /// Draws at half the export's width and height (1920 × 1080 or 1080 × 1920); the label is laid out for that size as it is for export.
    public convenience init(plan: SongPlan, credits: SongCredits?, cover: CoverArt?, labelTiming: LabelTiming.Mode, orientation: VideoOrientation) throws {
        let profile = orientation.profile
        try self.init(plan: plan, credits: credits, cover: cover, labelTiming: labelTiming, width: profile.width / 2, height: profile.height / 2)
    }
    public init(plan: SongPlan, credits: SongCredits?, cover: CoverArt?, labelTiming: LabelTiming.Mode, width: Int, height: Int) throws {
        guard width > 0, height > 0 else { throw PhantasieError.message("Invalid preview size.") }
        renderer = try MetalFrameRenderer()
        self.plan = plan; self.labelTiming = labelTiming; self.width = width; self.height = height
        if let credits {
            try renderer.configureTitles(credits.cleaned, cover: cover, width: width, height: height)
        }
        hasLabel = credits != nil
    }
    public func makeCommandBuffer() -> MTLCommandBuffer? { renderer.queue.makeCommandBuffer() }
    /// Encodes the frame at `time` into a `width` × `height` BGRA texture that shaders can write. The caller commits.
    public func encode(time: Double, into texture: MTLTexture, commandBuffer: MTLCommandBuffer) throws {
        let time = time.isFinite ? min(max(0, time), plan.duration) : 0
        let frame = plan.frame(at: time, labelTiming: labelTiming, hasLabel: hasLabel)
        try renderer.encode(into: texture, commandBuffer: commandBuffer, time: time, features: frame.features, seed: plan.analysis.seed,
            labelOpacity: frame.labelOpacity, direction: frame.direction)
    }
}
