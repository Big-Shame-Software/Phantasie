import Foundation
import AVFoundation
import CoreVideo
import OSLog

public struct ExportProfile: Sendable {
    public let width: Int
    public let height: Int
    public let fps: Int
    public static let youtube = ExportProfile(width: 3840, height: 2160, fps: 60)
    public static let portrait = ExportProfile(width: 2160, height: 3840, fps: 60)
    public static let smoke = ExportProfile(width: 640, height: 360, fps: 60)
    public init(width: Int, height: Int, fps: Int) { self.width = width; self.height = height; self.fps = fps }
}
public struct ExportProgress: Sendable {
    public let fraction: Double
    public let stage: String
}

public enum VideoExporter {
    public static func export(source: URL, destination: URL, profile: ExportProfile = .youtube, credits: SongCredits? = nil, cover: CoverArt? = nil,
        labelTiming: LabelTiming.Mode = .on, overwrite: Bool = false, progress: @escaping @Sendable (ExportProgress) -> Void = { _ in }) async throws {
        progress(.init(fraction: 0, stage: "Checking destination"))
        let sourcePath = source.resolvingSymlinksInPath().standardizedFileURL
        let outputPath = destination.resolvingSymlinksInPath().standardizedFileURL
        let sourceID = try? source.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier as? NSObject
        let destinationID = try? destination.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier as? NSObject
        guard sourcePath != outputPath, !(sourceID != nil && destinationID != nil && sourceID!.isEqual(destinationID!)) else {
            throw PhantasieError.message("Choose a different output file so the original recording stays unchanged.")
        }
        guard overwrite || !FileManager.default.fileExists(atPath: destination.path) else {
            throw PhantasieError.message("An output file already exists. Choose another filename.")
        }
        guard profile.width > 0, profile.height > 0, profile.fps > 0 else { throw PhantasieError.message("Invalid export dimensions.") }
        let folder = destination.deletingLastPathComponent().appendingPathComponent(".phantasie-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        progress(.init(fraction: 0, stage: "Opening recording"))
        let readableSource = try await AudioSourcePreparer.prepare(source, in: folder)
        progress(.init(fraction: 0, stage: "Analyzing recording"))
        let analysis = try AudioAnalyzer.analyze(readableSource)
        progress(.init(fraction: 0, stage: "Understanding rhythm and instruments"))
        let score: MusicalScore?
        do { score = try await MusicalScore.analyze(readableSource) }
        catch is CancellationError { throw CancellationError() }
        catch {
            score = nil
            Logger(subsystem: "io.github.big-shame-software.Phantasie", category: "Analysis").warning("Music Understanding unavailable; using spectral analysis: \(error.localizedDescription, privacy: .public)")
        }
        try Task.checkCancellation()
        progress(.init(fraction: 0, stage: "Composing visual score"))
        let visualScore = try ArtDirector.plan(analysis: analysis, nativeBoundaries: score?.sectionBoundaries)
        let silentURL = folder.appendingPathComponent("picture.mp4")
        let renderer = try MetalFrameRenderer()
        if let credits {
            guard credits.isValid else { throw PhantasieError.message("Enter a song title before exporting.") }
            _ = try QRLink.payload(from: credits.link)
            try renderer.configureTitles(credits.cleaned, cover: cover, width: profile.width, height: profile.height)
        }
        let writer = try AVAssetWriter(outputURL: silentURL, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: profile.width, AVVideoHeightKey: profile.height,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: max(profile.width, profile.height) >= 3840 ? 60_000_000 : 4_000_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel, AVVideoExpectedSourceFrameRateKey: profile.fps,
                AVVideoMaxKeyFrameIntervalKey: profile.fps * 2]])
        var attributes = CVPixelBufferCreationAttributes(pixelFormatType: .init(rawValue: kCVPixelFormatType_32BGRA),
            size: .init(width: profile.width, height: profile.height), compatibility: [.metalTexture])
        attributes.backing = .ioSurface
        let receiver = writer.inputPixelBufferReceiver(for: input, pixelBufferAttributes: attributes)
        try writer.start()
        writer.startSession(atSourceTime: .zero)
        do {
            let count = Int(ceil(analysis.duration * Double(profile.fps)))
            for index in 0..<count {
                try Task.checkCancellation()
                guard let pool = receiver.pixelBufferPool else { throw PhantasieError.message("Missing video buffer pool.") }
                let buffer = try pool.makeMutablePixelBuffer()
                let time = Double(index) / Double(profile.fps)
                try autoreleasepool {
                    try buffer.withUnsafeBuffer { raw in
                        let features = analysis.features(at: time)
                        try renderer.render(into: raw, time: time, features: score?.applying(to: features, at: time) ?? features, seed: analysis.seed, labelOpacity: credits == nil ? 0 : LabelTiming.opacity(at: time, duration: analysis.duration, mode: labelTiming), direction: visualScore.direction(at: time))
                    }
                }
                let frame = CVReadOnlyPixelBuffer(buffer)
                let presentationTime = CMTime(value: Int64(index), timescale: Int32(profile.fps))
                // The async receiver can remain suspended without an error on long exports.
                // Immediate submission lets us retain backpressure while checking cancellation and stalls.
                try await EncoderBackpressure.submit(frameIndex: index) {
                    guard writer.status == .writing else {
                        throw writer.error ?? PhantasieError.message("Video writer stopped at frame \(index) (status \(writer.status.rawValue)).")
                    }
                    return try receiver.appendImmediately(frame, with: presentationTime)
                }
                if index % 15 == 0 {
                    let seconds = index / profile.fps
                    let duration = Int(ceil(analysis.duration))
                    progress(.init(fraction: Double(index + 1) / Double(count) * 0.85,
                        stage: String(format: "Rendering video · %d:%02d / %d:%02d", seconds / 60, seconds % 60, duration / 60, duration % 60)))
                }
            }
            writer.endSession(atSourceTime: CMTime(seconds: analysis.duration, preferredTimescale: 48000))
            receiver.finish()
            await writer.finishWriting()
            guard writer.status == .completed else { throw writer.error ?? PhantasieError.message("Video encoding did not finish.") }
        } catch { writer.cancelWriting(); throw error }
        try Task.checkCancellation()
        progress(.init(fraction: 0.86, stage: "Adding soundtrack"))
        let composition = AVMutableComposition()
        let videoAsset = AVURLAsset(url: silentURL)
        let soundtrackURL = folder.appendingPathComponent("soundtrack.m4a")
        guard let audioEncoder = AVAssetExportSession(asset: AVURLAsset(url: readableSource), presetName: AVAssetExportPresetAppleM4A) else {
            throw PhantasieError.message("Could not create the AAC soundtrack encoder.")
        }
        do { try await audioEncoder.export(to: soundtrackURL, as: .m4a) }
        catch is CancellationError { throw CancellationError() }
        catch { throw AudioFailure.describe(error, operation: "Encoding AAC soundtrack", source: source) }
        try Task.checkCancellation()
        let audioAsset = AVURLAsset(url: soundtrackURL)
        guard let video = try await videoAsset.loadTracks(withMediaType: .video).first,
              let audio = try await audioAsset.loadTracks(withMediaType: .audio).first,
              let videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let audioTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw PhantasieError.message("Could not load the video or soundtrack.")
        }
        let audioRange = try await audio.load(.timeRange)
        let range = CMTimeRange(start: .zero, duration: CMTimeMinimum(audioRange.duration, CMTime(seconds: analysis.duration, preferredTimescale: 48000)))
        try videoTrack.insertTimeRange(range, of: video, at: .zero)
        try audioTrack.insertTimeRange(CMTimeRange(start: audioRange.start, duration: range.duration), of: audio, at: .zero)
        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
            throw PhantasieError.message("Could not create the soundtrack export.")
        }
        let result = folder.appendingPathComponent("finished.mp4")
        // Export only the reviewed credits; do not inherit unreviewed source metadata.
        session.metadata = credits?.exportMetadata ?? []
        session.shouldOptimizeForNetworkUse = true
        try await session.export(to: result, as: .mp4)
        try Task.checkCancellation()
        progress(.init(fraction: 0.97, stage: "Validating output"))
        _ = try await ExportValidator.validate(result, profile: profile, expectedDuration: analysis.duration)
        try Task.checkCancellation()
        if overwrite && FileManager.default.fileExists(atPath: destination.path) {
            // Commit only a completed, validated video. Failed/cancelled work leaves the previous file intact.
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: result)
        } else {
            try FileManager.default.moveItem(at: result, to: destination)
        }
        progress(.init(fraction: 1, stage: "Music video created"))
    }
}

public struct ValidationReport: Codable, Sendable {
    public let width: Int
    public let height: Int
    public let frameRate: Float
    public let duration: Double
    public let audioTracks: Int
}
public enum ExportValidator {
    public static func validate(_ url: URL, profile: ExportProfile? = nil, expectedDuration: Double? = nil) async throws -> ValidationReport {
        let asset = AVURLAsset(url: url)
        guard let video = try await asset.loadTracks(withMediaType: .video).first else { throw PhantasieError.message("Output has no video track.") }
        let size = try await video.load(.naturalSize)
        let fps = try await video.load(.nominalFrameRate)
        let duration = try await asset.load(.duration).seconds
        let audio = try await asset.loadTracks(withMediaType: .audio)
        guard !audio.isEmpty, duration.isFinite, duration > 0 else { throw PhantasieError.message("Output has no valid soundtrack or duration.") }
        if let profile {
            guard Int(size.width) == profile.width, Int(size.height) == profile.height, abs(fps - Float(profile.fps)) < 0.01 else {
                throw PhantasieError.message("Output dimensions or frame rate do not match the export profile.")
            }
        }
        if let expectedDuration, abs(duration - expectedDuration) > 1.0 / 60 + 0.005 { throw PhantasieError.message("Output duration does not match the recording.") }
        return ValidationReport(width: Int(size.width), height: Int(size.height), frameRate: fps, duration: duration, audioTracks: audio.count)
    }
}

/// Retry the same frame until the encoder accepts it; never drop or duplicate a frame.
enum EncoderBackpressure {
    static func submit(frameIndex: Int, timeout: Duration = .seconds(30), attempt: () throws -> Bool) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while true {
            try Task.checkCancellation()
            if try attempt() { return }
            guard clock.now < deadline else {
                throw PhantasieError.message("The video encoder stopped accepting frames for 30 seconds at frame \(frameIndex). No completed video was saved. Try exporting again.")
            }
            try await Task.sleep(for: .milliseconds(2))
        }
    }
}
