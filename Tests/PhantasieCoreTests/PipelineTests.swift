import XCTest
import AppKit
import AVFoundation
import Metal
import CoreVideo
@testable import PhantasieCore

final class PipelineTests: XCTestCase {
    func fixture(in folder: URL) throws -> URL {
        let url = folder.appendingPathComponent("tone.wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 48000)!
        buffer.frameLength = 48000
        for channel in 0..<2 {
            for i in 0..<48000 {
                let amplitude = i < 24000 ? 0.05 : 0.4
                buffer.floatChannelData![channel][i] = Float(sin(Double(i) * 2 * .pi * 440 / 48000) * amplitude)
            }
        }
        try file.write(from: buffer)
        return url
    }
    func testAnalysisIsDeterministicAndTracksDynamics() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = try fixture(in: folder)
        let first = try AudioAnalyzer.analyze(source)
        let second = try AudioAnalyzer.analyze(source)
        XCTAssertEqual(first.seed, second.seed)
        XCTAssertEqual(first.duration, 1, accuracy: 0.0001)
        XCTAssertLessThan(first.energy(at: 0.2), first.energy(at: 0.8))
    }
    func testPreviewProfilesAreQuarterWidthAndHeight() {
        let landscape = VideoOrientation.landscape.profile(quality: .preview)
        XCTAssertEqual([landscape.width, landscape.height, landscape.fps], [960, 540, 60])
        let portrait = VideoOrientation.portrait.profile(quality: .preview)
        XCTAssertEqual([portrait.width, portrait.height, portrait.fps], [540, 960, 60])
        let fullLandscape = VideoOrientation.landscape.profile(quality: .full)
        XCTAssertEqual([fullLandscape.width, fullLandscape.height, fullLandscape.fps], [3840, 2160, 60])
        let fullPortrait = VideoOrientation.portrait.profile(quality: .full)
        XCTAssertEqual([fullPortrait.width, fullPortrait.height, fullPortrait.fps], [2160, 3840, 60])
    }
    func testBitRateScalesWithPixelsAndKeepsFloor() {
        XCTAssertEqual(VideoExporter.averageBitRate(for: .youtube), 60_000_000)
        XCTAssertEqual(VideoExporter.averageBitRate(for: .portrait), 60_000_000)
        XCTAssertEqual(VideoExporter.averageBitRate(for: .smoke), 4_000_000)
        XCTAssertEqual(VideoExporter.averageBitRate(for: VideoOrientation.landscape.profile(quality: .preview)), 4_000_000)
        XCTAssertEqual(VideoExporter.averageBitRate(for: VideoOrientation.portrait.profile(quality: .preview)), 4_000_000)
    }
    func testPreviewExport() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = try fixture(in: folder)
        let output = folder.appendingPathComponent("preview.mp4")
        let profile = VideoOrientation.landscape.profile(quality: .preview)
        try await VideoExporter.export(source: source, destination: output, profile: profile, credits: SongCredits(artist: "Test Artist", title: "Test Song"))
        let report = try await ExportValidator.validate(output, profile: profile, expectedDuration: 1)
        XCTAssertEqual(report.width, 960)
        XCTAssertEqual(report.height, 540)
        XCTAssertEqual(report.audioTracks, 1)
    }
    func testLivePreviewDrawsTheSamePixelsAsTheExport() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let plan = try await SongPlan.make(readableSource: try fixture(in: folder))
        let credits = SongCredits(artist: "Test Artist", title: "Test Song", link: "example.com/x")
        let (width, height) = (960, 540)
        let preview = try LivePreview(plan: plan, credits: credits, cover: nil, labelTiming: .fade, width: width, height: height)
        let exporter = try MetalFrameRenderer()
        try exporter.configureTitles(credits.cleaned, width: width, height: height)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderWrite, .shaderRead]
        descriptor.storageMode = .shared
        let texture = try XCTUnwrap(preview.device.makeTexture(descriptor: descriptor))
        var buffer: CVPixelBuffer?
        let attributes: [CFString: Any] = [kCVPixelBufferMetalCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [:]]
        XCTAssertEqual(CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, attributes as CFDictionary, &buffer), kCVReturnSuccess)
        let pixels = try XCTUnwrap(buffer)
        // Label on, mid-fade and gone (the 1-second fixture fades between 0.8 and 1 s).
        for time in [0.25, 0.9, 0.999] {
            let command = try XCTUnwrap(preview.makeCommandBuffer())
            try preview.encode(time: time, into: texture, commandBuffer: command)
            command.commit(); command.waitUntilCompleted()
            var live = [UInt8](repeating: 0, count: width * height * 4)
            texture.getBytes(&live, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            try exporter.render(into: pixels, time: time, frame: plan.frame(at: time, labelTiming: .fade, hasLabel: true), seed: plan.analysis.seed)
            CVPixelBufferLockBaseAddress(pixels, .readOnly)
            let rowBytes = CVPixelBufferGetBytesPerRow(pixels)
            let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(pixels)).assumingMemoryBound(to: UInt8.self)
            var exported = [UInt8](repeating: 0, count: width * height * 4)
            for row in 0..<height { for column in 0..<(width * 4) { exported[row * width * 4 + column] = base[row * rowBytes + column] } }
            CVPixelBufferUnlockBaseAddress(pixels, .readOnly)
            XCTAssertEqual(zip(live, exported).filter { $0 != $1 }.count, 0, "bytes that differ in the frame at \(time) s")
            XCTAssertGreaterThan(live.reduce(0) { $0 + Int($1) }, width * height, "frame at \(time) s is not blank")
        }
    }
    func testFrameInputsFollowLabelTiming() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let plan = try await SongPlan.make(readableSource: try fixture(in: folder))
        XCTAssertEqual(plan.frame(at: 0.5, labelTiming: .on, hasLabel: true).labelOpacity, 1)
        XCTAssertEqual(plan.frame(at: 0.5, labelTiming: .on, hasLabel: false).labelOpacity, 0)
        XCTAssertEqual(plan.frame(at: 0.9, labelTiming: .fade, hasLabel: true).labelOpacity, 0.5, accuracy: 0.001)
    }
    func testExportReusesAPreviewPlan() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = try fixture(in: folder)
        let plan = try await SongPlan.make(readableSource: source)
        let output = folder.appendingPathComponent("planned.mp4")
        let stages = Stages()
        try await VideoExporter.export(source: source, destination: output, profile: .smoke, credits: SongCredits(title: "Planned"), plan: plan) { stages.add($0.stage) }
        _ = try await ExportValidator.validate(output, profile: .smoke, expectedDuration: 1)
        XCTAssertFalse(stages.all.contains("Analyzing recording"), "a supplied plan must not be recomputed")
    }
    func testNativeExport() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = try fixture(in: folder)
        let output = folder.appendingPathComponent("output.mp4")
        try await VideoExporter.export(source: source, destination: output, profile: .smoke, credits: SongCredits(artist: "Test Artist", title: "Test Song", originallyBy: "Original Artist"))
        let report = try await ExportValidator.validate(output, profile: .smoke, expectedDuration: 1)
        XCTAssertEqual(report.audioTracks, 1)
        let exportedCredits = try await MetadataReader.read(output)
        XCTAssertEqual(exportedCredits, SongCredits(artist: "Test Artist", title: "Test Song", originallyBy: ""))
        // Protect an existing file even if the user picks the same destination again.
        do { try await VideoExporter.export(source: source, destination: output, profile: .smoke); XCTFail("Overwrote output") }
        catch { XCTAssertTrue(FileManager.default.fileExists(atPath: output.path)) }
    }
    func testConfirmedOverwriteReplacesOnlyAfterSuccessfulExport() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = try fixture(in: folder)
        let output = folder.appendingPathComponent("existing.mp4")
        let previous = Data("previous video".utf8)
        try previous.write(to: output)
        do {
            try await VideoExporter.export(source: source, destination: output, profile: .smoke)
            XCTFail("Overwrite must require authorization")
        } catch { XCTAssertEqual(try Data(contentsOf: output), previous) }
        do {
            try await VideoExporter.export(source: source, destination: output, profile: .smoke, credits: SongCredits(), overwrite: true)
            XCTFail("An invalid export must fail")
        } catch { XCTAssertEqual(try Data(contentsOf: output), previous) }
        let cancelled = Task { try await VideoExporter.export(source: source, destination: output, profile: .smoke, overwrite: true) }
        cancelled.cancel()
        do { try await cancelled.value; XCTFail("Cancellation must fail") } catch is CancellationError {}
        XCTAssertEqual(try Data(contentsOf: output), previous)
        try await VideoExporter.export(source: source, destination: output, profile: .smoke, credits: SongCredits(title: "Replacement"), overwrite: true)
        _ = try await ExportValidator.validate(output, profile: .smoke, expectedDuration: 1)
        XCTAssertNotEqual(try Data(contentsOf: output), previous)
    }
    func testOverwriteCannotReplaceSourceRecording() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = try fixture(in: folder)
        let previous = try Data(contentsOf: source)
        let alias = folder.appendingPathComponent("alias.mp4")
        try FileManager.default.linkItem(at: source, to: alias)
        for destination in [source, alias] {
            do { try await VideoExporter.export(source: source, destination: destination, profile: .smoke, overwrite: true); XCTFail("Must protect the source") }
            catch { XCTAssertTrue(error.localizedDescription.contains("original recording")) }
        }
        XCTAssertEqual(try Data(contentsOf: source), previous)
    }
    func test4KExportDecodesEveryFrame() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = try fixture(in: folder)
        let output = folder.appendingPathComponent("4k.mp4")
        try await VideoExporter.export(source: source, destination: output)
        let report = try await ExportValidator.validate(output, profile: .youtube, expectedDuration: 1)
        XCTAssertEqual(report.width, 3840)
        let asset = AVURLAsset(url: output)
        let track = try await asset.loadTracks(withMediaType: .video).first!
        let reader = try AVAssetReader(asset: asset)
        let decoded = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        let provider = reader.outputProvider(for: decoded)
        try reader.start()
        var frames = 0
        while let sample = try await provider.next() {
            XCTAssertEqual(sample.presentationTimeStamp.seconds, Double(frames) / 60, accuracy: 0.00001)
            frames += 1
        }
        XCTAssertEqual(reader.status, .completed)
        XCTAssertEqual(frames, 60)
    }
    func testPortrait4KExportDecodesEveryFrame() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = try fixture(in: folder), output = folder.appendingPathComponent("portrait.mp4")
        try await VideoExporter.export(source: source, destination: output, profile: .portrait,
            credits: SongCredits(artist: "Portrait Performer", title: "A portrait song", originallyBy: "Original Artist"))
        _ = try await ExportValidator.validate(output, profile: .portrait, expectedDuration: 1)
        let asset = AVURLAsset(url: output)
        let track = try await asset.loadTracks(withMediaType: .video).first!
        let reader = try AVAssetReader(asset: asset)
        let decoded = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        let provider = reader.outputProvider(for: decoded)
        try reader.start()
        var frames = 0
        while let sample = try await provider.next() {
            XCTAssertEqual(sample.presentationTimeStamp.seconds, Double(frames) / 60, accuracy: 0.00001)
            try sample.withUnsafeSampleBuffer { buffer in
                if let image = CMSampleBufferGetImageBuffer(buffer) {
                    XCTAssertEqual(CVPixelBufferGetWidth(image), 2160)
                    XCTAssertEqual(CVPixelBufferGetHeight(image), 3840)
                    if frames == 0 {
                        CVPixelBufferLockBaseAddress(image, .readOnly)
                        defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
                        let stride = CVPixelBufferGetBytesPerRow(image)
                        let bytes = Data(bytes: CVPixelBufferGetBaseAddress(image)!, count: stride * 3840)
                        let cgImage = CGImage(width: 2160, height: 3840, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: stride,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue).union(.byteOrder32Little),
                            provider: CGDataProvider(data: bytes as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
                        try NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:])!.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("phantasie-portrait-decoded.png"))
                    }
                } else { XCTFail("Missing decoded portrait frame") }
            }
            frames += 1
        }
        XCTAssertEqual(reader.status, .completed)
        XCTAssertEqual(frames, 60)
    }
    func testLabelPreviewSharesExportLayoutInBothOrientations() throws {
        let credits = SongCredits(artist: "Artist", title: "A long title that must remain within the frame even when it exceeds the available width", album: "Album", year: "2026", originallyBy: "Original Artist")
        for orientation in VideoOrientation.allCases {
            let preview = try LabelArtwork.render(credits: credits, width: orientation.previewWidth, height: orientation.previewHeight)
            let export = try LabelArtwork.render(credits: credits, width: orientation.profile.width, height: orientation.profile.height)
            let factor = CGFloat(orientation.profile.width) / CGFloat(orientation.previewWidth)
            XCTAssertEqual(preview.labelBounds.minX * factor, export.labelBounds.minX, accuracy: 1)
            XCTAssertEqual(preview.labelBounds.minY * factor, export.labelBounds.minY, accuracy: 1)
            XCTAssertEqual(preview.labelBounds.height * factor, export.labelBounds.height, accuracy: 1)
            XCTAssertGreaterThanOrEqual(export.labelBounds.minX, 0)
            XCTAssertLessThanOrEqual(export.labelBounds.maxX, CGFloat(orientation.profile.width))
            XCTAssertLessThan(export.labelBounds.maxY, CGFloat(orientation.profile.height))
            let detail = try XCTUnwrap(preview.image.cropping(to: preview.labelBounds.integral))
            try NSBitmapImageRep(cgImage: detail).representation(using: .png, properties: [:])!.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("phantasie-label-detail-\(orientation.rawValue).png"))
            let bitmap = NSBitmapImageRep(cgImage: preview.image)
            try bitmap.representation(using: .png, properties: [:])!.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("phantasie-label-\(orientation.rawValue).png"))
        }
        let blank = try LabelArtwork.render(credits: SongCredits(), width: 640, height: 360)
        XCTAssertEqual(blank.labelBounds, .zero)
        XCTAssertTrue(blank.pixels.allSatisfy { $0 == 0 })
    }
    func testFrequencyBandsDistinguishEqualLevelTones() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func tone(_ hz: Double) throws -> AudioAnalysis {
            let url = folder.appendingPathComponent("tone-\(hz).wav")
            let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
            var file: AVAudioFile? = try AVAudioFile(forWriting: url, settings: format.settings)
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 48000)!
            buffer.frameLength = 48000
            for i in 0..<48000 {
                let value = Float(sin(Double(i) * 2 * .pi * hz / 48000) * 0.3)
                buffer.floatChannelData![0][i] = value
                buffer.floatChannelData![1][i] = -value // Antiphase stereo still has full spectral energy.
            }
            try file!.write(from: buffer)
            file = nil // Finalize the WAV header before reading it.
            return try AudioAnalyzer.analyze(url)
        }
        let low = try tone(100).features(at: 0.4)
        let high = try tone(6000).features(at: 0.4)
        XCTAssertGreaterThan(low.bass, low.treble * 10)
        XCTAssertGreaterThan(high.treble, high.bass * 10)
        XCTAssertGreaterThan(low.energy, 0.9)
        XCTAssertGreaterThan(low.width, 0.9)
    }
    func testAudioFeaturesChangeRenderedGeometry() throws {
        let renderer = try MetalFrameRenderer()
        func pixels(_ features: MusicalFeatures) throws -> [UInt8] {
            var buffer: CVPixelBuffer?
            let status = CVPixelBufferCreate(nil, 160, 90, kCVPixelFormatType_32BGRA,
                [kCVPixelBufferMetalCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
            XCTAssertEqual(status, kCVReturnSuccess)
            let image = try XCTUnwrap(buffer)
            try renderer.render(into: image, time: 1, features: features, seed: 42)
            CVPixelBufferLockBaseAddress(image, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
            return Array(UnsafeBufferPointer(start: CVPixelBufferGetBaseAddress(image)!.assumingMemoryBound(to: UInt8.self), count: CVPixelBufferGetBytesPerRow(image) * 90))
        }
        let quiet = try pixels(MusicalFeatures(energy: 0.08, bass: 0.02, mids: 0.05, treble: 0.01, motion: 1))
        let silence = try pixels(MusicalFeatures(motion: 1))
        func visibleFraction(_ bytes: [UInt8]) -> Double {
            var visible = 0
            for index in stride(from: 0, to: bytes.count, by: 4) {
                let luminance = 0.0722 * Double(bytes[index]) + 0.7152 * Double(bytes[index + 1]) + 0.2126 * Double(bytes[index + 2])
                if luminance > 40 { visible += 1 }
            }
            return Double(visible) / Double(bytes.count / 4)
        }
        XCTAssertGreaterThan(visibleFraction(quiet), 0.15, "Quiet music should retain a readable composition")
        XCTAssertLessThan(visibleFraction(silence), 0.01, "Silence should remain restrained")
        let bass = try pixels(MusicalFeatures(energy: 0.8, bass: 1, motion: 1))
        let treble = try pixels(MusicalFeatures(energy: 0.8, treble: 1, motion: 1))
        let difference = zip(bass, treble).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
        XCTAssertGreaterThan(Double(difference) / Double(bass.count), 3)
        XCTAssertEqual(bass, try pixels(MusicalFeatures(energy: 0.8, bass: 1, motion: 1)))
    }
    func testMislabeledMP4AudioIsPreparedWithoutChangingSource() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let wav = try fixture(in: folder)
        let mislabeled = folder.appendingPathComponent("recording.aac")
        let encoder = try XCTUnwrap(AVAssetExportSession(asset: AVURLAsset(url: wav), presetName: AVAssetExportPresetAppleM4A))
        let m4a = folder.appendingPathComponent("original.m4a")
        try await encoder.export(to: m4a, as: .m4a)
        try FileManager.default.copyItem(at: m4a, to: mislabeled)
        let original = try Data(contentsOf: mislabeled)
        let prepared = try await AudioSourcePreparer.prepare(mislabeled, in: folder)
        let analysis = try AudioAnalyzer.analyze(prepared)
        XCTAssertEqual(analysis.duration, 1, accuracy: 0.05)
        XCTAssertEqual(original, try Data(contentsOf: mislabeled))
    }
    func testCreditsRequireTitleAndLabelsRespectTiming() {
        XCTAssertFalse(SongCredits(title: "  ").isValid)
        let credits = SongCredits(artist: "  Artist  ", title: " My\n Song ", year: "2026").cleaned
        XCTAssertEqual(credits.lines, ["Artist. \u{201C}My Song.\u{201D} 2026."])
        XCTAssertEqual(LabelTiming.opacity(at: 0, duration: 120), 1)
        XCTAssertEqual(LabelTiming.opacity(at: 3, duration: 120), 1)
        XCTAssertEqual(LabelTiming.opacity(at: 30, duration: 120), 1)
        XCTAssertEqual(LabelTiming.opacity(at: 115, duration: 120), 1)
        XCTAssertEqual(LabelTiming.opacity(at: 120, duration: 120), 0)
        XCTAssertEqual(LabelTiming.opacity(at: 0.5, duration: 1), 1)
        XCTAssertEqual(LabelTiming.opacity(at: 0.99, duration: 1), 1)
        XCTAssertEqual(LabelTiming.opacity(at: -1, duration: 120), 0)
        XCTAssertEqual(LabelTiming.opacity(at: .nan, duration: 120), 0)
        let cover = SongCredits(artist: "Cover Performer", title: "Song", originallyBy: "  Original\n Artist ")
        XCTAssertEqual(cover.lines, ["Cover Performer. \u{201C}Song.\u{201D}", "Originally by Original Artist"])
        XCTAssertEqual(cover.artist, "Cover Performer")
        XCTAssertEqual(SongCredits(title: "Original song", originallyBy: "   ").lines, ["\u{201C}Original song.\u{201D}"])
        XCTAssertFalse(cover.exportMetadata.contains { $0.identifier == .iTunesMetadataCopyright || $0.identifier == .iTunesMetadataComposer || $0.identifier == .iTunesMetadataUserComment })
    }
    func testLabelTextureIsVisibleAndFitsFrame() throws {
        let renderer = try MetalFrameRenderer()
        try renderer.configureTitles(SongCredits(artist: "Piano Session", title: "La cathédrale engloutie", album: "Préludes, Book I", year: "1910", originallyBy: "Claude Debussy"), width: 1280, height: 720)
        var buffer: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(nil, 1280, 720, kCVPixelFormatType_32BGRA,
            [kCVPixelBufferMetalCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer), kCVReturnSuccess)
        let image = try XCTUnwrap(buffer)
        try renderer.render(into: image, time: 4, features: MusicalFeatures(energy: 0.4, mids: 0.3, motion: 1), seed: 42, labelOpacity: 1)
        CVPixelBufferLockBaseAddress(image, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
        let stride = CVPixelBufferGetBytesPerRow(image)
        let data = Data(bytes: CVPixelBufferGetBaseAddress(image)!, count: stride * 720)
        let provider = CGDataProvider(data: data as CFData)!
        let cgImage = CGImage(width: 1280, height: 720, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: stride,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue).union(.byteOrder32Little),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        let bitmap = NSBitmapImageRep(cgImage: cgImage)
        try bitmap.representation(using: .png, properties: [:])!.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("phantasie-label-preview.png"))
        var whitePixels = 0
        data.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            for y in 560..<700 { for x in 55..<800 {
                let p = y * stride + x * 4
                if bytes[p] > 230 && bytes[p + 1] > 230 && bytes[p + 2] > 230 { whitePixels += 1 }
            } }
        }
        XCTAssertGreaterThan(whitePixels, 500)
    }
    func testEmbeddedCreditsRoundTrip() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = try fixture(in: folder)
        let untagged = try await MetadataReader.read(source)
        XCTAssertEqual(untagged, SongCredits(), "Do not invent credits from filenames")
        let output = folder.appendingPathComponent("tagged.m4a")
        let encoder = try XCTUnwrap(AVAssetExportSession(asset: AVURLAsset(url: source), presetName: AVAssetExportPresetAppleM4A))
        func item(_ identifier: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
            let result = AVMutableMetadataItem(); result.identifier = identifier; result.value = value as NSString
            return result
        }
        encoder.metadata = [item(.commonIdentifierTitle, "La cathédrale engloutie"), item(.commonIdentifierArtist, "Claude Debussy"),
            item(.commonIdentifierAlbumName, "Préludes, Book I"), item(.iTunesMetadataReleaseDate, "1910-01-01"), item(.commonIdentifierPublisher, "Éditions Test")]
        try await encoder.export(to: output, as: .m4a)
        let read = try await MetadataReader.read(output)
        XCTAssertEqual(read, SongCredits(artist: "Claude Debussy", title: "La cathédrale engloutie", album: "Préludes, Book I", recordLabel: "Éditions Test", year: "1910"))
    }
    func testCitationFollowsCitationFormat() {
        let full = SongCredits(artist: "Beyonce", title: "Formation", album: "Lemonade", recordLabel: "Parkwood Entertainment", year: "2015")
        XCTAssertEqual(full.citation, "Beyonce. \u{201C}Formation.\u{201D} Lemonade. Parkwood Entertainment, 2015.")
        XCTAssertEqual(SongCredits(title: "Formation", album: "Lemonade", recordLabel: "Parkwood Entertainment", year: "2015").citation,
            "\u{201C}Formation.\u{201D} Lemonade. Parkwood Entertainment, 2015.")
        XCTAssertEqual(SongCredits(artist: "Beyonce", title: "Formation", recordLabel: "Parkwood Entertainment", year: "2015").citation,
            "Beyonce. \u{201C}Formation.\u{201D} Parkwood Entertainment, 2015.")
        XCTAssertEqual(SongCredits(artist: "Beyonce", title: "Formation", album: "Lemonade").citation, "Beyonce. \u{201C}Formation.\u{201D} Lemonade.")
        XCTAssertEqual(SongCredits(artist: "Beyonce", title: "Formation", recordLabel: "Parkwood Entertainment").citation,
            "Beyonce. \u{201C}Formation.\u{201D} Parkwood Entertainment.")
        XCTAssertEqual(SongCredits(artist: "Beyonce", title: "Formation", year: "2015").citation, "Beyonce. \u{201C}Formation.\u{201D} 2015.")
        XCTAssertEqual(SongCredits(title: "Formation").citation, "\u{201C}Formation.\u{201D}")
    }
    func testCitationNeverDoublesPunctuation() {
        XCTAssertEqual(SongCredits(artist: "Fun.", title: "Why?").citation, "Fun. \u{201C}Why?\u{201D}")
        XCTAssertEqual(SongCredits(artist: "Fun.", title: "Done.", album: "Wow!", recordLabel: "Ent.", year: "2020").citation,
            "Fun. \u{201C}Done.\u{201D} Wow! Ent., 2020.")
        XCTAssertEqual(SongCredits(title: "Really?", recordLabel: "Ent.").citation, "\u{201C}Really?\u{201D} Ent.")
        XCTAssertFalse(SongCredits(artist: "A.", title: "B.", album: "C.", recordLabel: "D.", year: "E.").citation.contains(".."))
    }
    func testCitationWhitespaceIsCleaned() {
        XCTAssertEqual(SongCredits(artist: "  Beyonce ", title: " Form\nation ", recordLabel: "  Parkwood \t Entertainment ", year: " 2015 ").citation,
            "Beyonce. \u{201C}Form ation.\u{201D} Parkwood Entertainment, 2015.")
    }
    func testBundledOstrichSansFontsLoad() throws {
        for face in LabelFont.Face.allCases {
            let font = try LabelFont.font(face, size: 40)
            XCTAssertEqual(CTFontCopyPostScriptName(font) as String, face.rawValue)
            XCTAssertEqual(CTFontCopyFamilyName(font) as String, "Ostrich Sans")
        }
        let heavy = try LabelFont.font(.heavy, size: 40)
        XCTAssertEqual(CTFontCopyPostScriptName(heavy) as String, "OstrichSans-Heavy")
        XCTAssertEqual(try LabelFont.capHeightRatio(), 0.674, accuracy: 0.005)
        for name in ["OstrichSans-Heavy.otf", "OstrichSans-Medium.otf", "OstrichSans-OFL.txt"] {
            let resource = (name as NSString).deletingPathExtension
            let ext = (name as NSString).pathExtension
            XCTAssertNotNil(PhantasieResources.bundle.url(forResource: resource, withExtension: ext), "\(name) must ship as a flat resource")
        }
    }
    func testOriginallyByRuleAppearsOnlyWhenSet() throws {
        let withOriginal = try LabelArtwork.render(credits: SongCredits(artist: "Cover Performer", title: "Song", originallyBy: "Original Artist"), width: 1920, height: 1080)
        let withoutOriginal = try LabelArtwork.render(credits: SongCredits(artist: "Original Performer", title: "Song"), width: 1920, height: 1080)
        let rule = try XCTUnwrap(withOriginal.ruleBounds)
        XCTAssertNil(withoutOriginal.ruleBounds)
        XCTAssertTrue(withOriginal.labelBounds.contains(rule), "The rule must sit inside the panel")
        let fontSize = 1080 * 0.027 * LabelFont.previousCapHeightRatio / CGFloat(try LabelFont.capHeightRatio())
        XCTAssertEqual(rule.width, withOriginal.labelBounds.width - fontSize * 1.4, accuracy: 0.5, "The rule spans the text block")
        XCTAssertLessThan(rule.height, 3)
        let ruleRow = Int(rule.midY)
        let ruleColumn = Int(rule.midX)
        func luminance(_ artwork: LabelArtwork, _ x: Int, _ y: Int) -> Int {
            let p = (y * 1920 + x) * 4
            return Int(artwork.pixels[p]) + Int(artwork.pixels[p + 1]) + Int(artwork.pixels[p + 2])
        }
        let belowRule = Int(rule.midY) + Int(rule.height) + 2
        XCTAssertGreaterThan(luminance(withOriginal, ruleColumn, ruleRow), luminance(withOriginal, ruleColumn, belowRule) + 60)
    }
    func testLongCitationWrapsToThreeLinesInsideSafeArea() throws {
        let long = String(repeating: "Extraordinarily long words keep going ", count: 12)
        let credits = SongCredits(artist: long, title: long, album: long, recordLabel: long, year: "2026", originallyBy: long)
        for (width, height) in [(1920, 1080), (1080, 1920)] {
            let artwork = try LabelArtwork.render(credits: credits, width: width, height: height)
            XCTAssertEqual(artwork.citationLineCount, 3)
            let bounds = artwork.labelBounds
            let w = CGFloat(width), h = CGFloat(height)
            let fontSize = min(w, h) * 0.027 * LabelFont.previousCapHeightRatio / CGFloat(try LabelFont.capHeightRatio())
            // Text sits on the 5% title-safe insets. Wide frames wrap the panel around it; tall frames run it edge to edge.
            let portrait = height > width
            let text = try XCTUnwrap(artwork.textBounds)
            XCTAssertEqual(text.minX, w * 0.05, accuracy: 2)
            XCTAssertLessThanOrEqual(text.maxX, w * (portrait ? 0.95 : 0.85) + 0.5)
            if portrait {
                XCTAssertEqual(bounds.minX, 0, accuracy: 0.5)
                XCTAssertEqual(bounds.width, w, accuracy: 0.5)
            } else {
                XCTAssertEqual(bounds.minX + fontSize * 0.7, w * 0.05, accuracy: 0.5)
                XCTAssertLessThanOrEqual(bounds.width, w * 0.8 + fontSize * 1.4 + 0.5)
            }
            XCTAssertEqual(h - bounds.maxY + fontSize * 0.5, h * 0.05, accuracy: 0.5)
            XCTAssertGreaterThanOrEqual(bounds.minY + fontSize * 0.5, h * 0.05 - 0.5)
            let rule = try XCTUnwrap(artwork.ruleBounds)
            XCTAssertLessThanOrEqual(rule.width, w * (portrait ? 0.9 : 0.8) + 0.5)
        }
        let short = try LabelArtwork.render(credits: SongCredits(artist: "Beyonce", title: "Formation", album: "Lemonade", recordLabel: "Parkwood Entertainment", year: "2015"), width: 1920, height: 1080)
        XCTAssertEqual(short.citationLineCount, 1)
    }
    func testEncoderBackpressureRecoversAndStopsOnStall() async throws {
        var attempts = 0
        try await EncoderBackpressure.submit(frameIndex: 1) {
            attempts += 1
            return attempts == 3
        }
        XCTAssertEqual(attempts, 3)
        do {
            try await EncoderBackpressure.submit(frameIndex: 17, timeout: .milliseconds(20)) { false }
            XCTFail("Must report a stalled encoder")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("frame 17"))
        }
        let task = Task { try await EncoderBackpressure.submit(frameIndex: 2) { false } }
        try await Task.sleep(for: .milliseconds(10))
        task.cancel()
        do { try await task.value; XCTFail("Must cancel while waiting for encoder") }
        catch is CancellationError {} catch { XCTFail("\(error)") }
    }
    func testUnreadableAudioIncludesFileAndErrorCode() throws {
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("missing-\(UUID().uuidString).flac")
        XCTAssertThrowsError(try AudioAnalyzer.analyze(source)) { error in
            XCTAssertTrue(error.localizedDescription.contains(source.lastPathComponent))
            XCTAssertTrue(error.localizedDescription.contains("Opening audio"))
            XCTAssertTrue(error.localizedDescription.contains("code"))
        }
    }
    func testCancelledExportDoesNotPublish() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = try fixture(in: folder)
        let output = folder.appendingPathComponent("cancelled.mp4")
        let task = Task { try await VideoExporter.export(source: source, destination: output, profile: .smoke) }
        task.cancel()
        do { try await task.value; XCTFail("Ignored cancellation") } catch is CancellationError {} catch { XCTFail("\(error)") }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }
}

/// Collects progress stages from the exporter's background callbacks.
private final class Stages: @unchecked Sendable {
    private let lock = NSLock()
    private var stages: [String] = []
    func add(_ stage: String) { lock.lock(); stages.append(stage); lock.unlock() }
    var all: [String] { lock.lock(); defer { lock.unlock() }; return stages }
}
