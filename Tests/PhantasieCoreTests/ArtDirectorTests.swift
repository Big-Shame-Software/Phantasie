import XCTest
import AppKit
import AVFoundation
@testable import PhantasieCore

final class ArtDirectorTests: XCTestCase {
    func analysis(constant: Bool = false) -> AudioAnalysis {
        let frames = (0..<480).map { i -> MusicalFeatures in
            let time = Double(i) * 0.1
            let contrasting = !constant && time >= 16 && time < 32
            let energy: Float = contrasting ? 0.85 : 0.3
            return MusicalFeatures(energy: energy, bass: contrasting ? 0.8 : 0.1, mids: contrasting ? 0.15 : 0.6,
                treble: contrasting ? 0.05 : 0.25, onset: contrasting ? 0.7 : 0.1, width: contrasting ? 0.8 : 0.2,
                motion: Float(time * 0.4))
        }
        return AudioAnalysis(duration: 48, sampleRate: 48000, channels: 2, seed: 42,
            envelope: frames.map(\.energy), features: frames, hopDuration: 0.1)
    }
    func testRepeatingPassageRecallsMotifAndDifferentPassageChangesComposition() throws {
        let input = analysis()
        let score = try ArtDirector.plan(analysis: input, nativeBoundaries: [0, 16, 32, 48])
        XCTAssertEqual(score.boundarySource, "Music Understanding")
        XCTAssertEqual(score.sections.count, 3)
        XCTAssertEqual(score.sections.map(\.motif), [0, 1, 0])
        XCTAssertEqual(score.sections[0].composition, score.sections[2].composition)
        XCTAssertNotEqual(score.sections[0].composition, score.sections[1].composition)
        XCTAssertEqual(score, try ArtDirector.plan(analysis: input, nativeBoundaries: [0, 16, 32, 48]))
        XCTAssertEqual(score.direction(at: 10).curvature, score.direction(at: 38).curvature)
    }
    func testBoundaryTransitionsAreContinuousAndEndingSettles() throws {
        let score = try ArtDirector.plan(analysis: analysis(), nativeBoundaries: [0, 16, 32, 48])
        for boundary in [16.0, 32.0] {
            let before = score.direction(at: boundary - 0.001), after = score.direction(at: boundary + 0.001)
            XCTAssertLessThan(abs(before.rotation - after.rotation), 0.002)
            XCTAssertLessThan(abs(before.curvature - after.curvature), 0.002)
            XCTAssertLessThan(abs(before.hue - after.hue), 0.002)
            XCTAssertNotEqual(score.direction(at: boundary), score.sections[Int(boundary / 16)].composition)
        }
        XCTAssertEqual(score.direction(at: 40).closure, 0)
        XCTAssertGreaterThan(score.direction(at: 47).closure, score.direction(at: 45).closure)
        XCTAssertEqual(score.direction(at: 48).closure, 1)
        XCTAssertGreaterThanOrEqual(score.direction(at: 48).emergence, 0.55)
        XCTAssertLessThan(score.direction(at: 48).detail, score.direction(at: 40).detail)
        XCTAssertEqual(score.direction(at: -1), score.direction(at: 0))
        XCTAssertEqual(score.direction(at: .nan), score.direction(at: 0))
    }
    func testFallbackUsesMusicalChangesAndConstantMusicDoesNotInventSections() throws {
        let score = try ArtDirector.plan(analysis: analysis())
        XCTAssertEqual(score.boundarySource, "Spectral novelty")
        XCTAssertGreaterThan(score.sections.count, 1)
        let constant = try ArtDirector.plan(analysis: analysis(constant: true))
        XCTAssertEqual(constant.sections.count, 1)
        let malformed = try ArtDirector.plan(analysis: analysis(), nativeBoundaries: [.nan, -1, 0, 0.1, 16, 16, 32, 47.99, 48, .infinity])
        XCTAssertEqual(malformed.sections.map(\.start), [0, 16, 32])
        XCTAssertEqual(malformed.sections.last?.end, 48)
    }
    func testShortTrackHasFiniteOpeningAndEnding() throws {
        let input = AudioAnalysis(duration: 0.05, sampleRate: 48000, channels: 1, seed: 0, envelope: [0.2],
            features: [MusicalFeatures(energy: 0.2, mids: 0.2)], hopDuration: 0.05)
        let score = try ArtDirector.plan(analysis: input)
        for time in [0.0, 0.01, 0.025, 0.049, 0.05] {
            let state = score.direction(at: time)
            XCTAssertTrue(state.scale.isFinite && state.closure.isFinite && state.emergence.isFinite)
        }
    }
    func testDirectedFramesRemainVisibleAndRecallComposition() throws {
        let score = try ArtDirector.plan(analysis: analysis(), nativeBoundaries: [0, 16, 32, 48])
        let renderer = try MetalFrameRenderer()
        // Hold fine-grained audio and motion constant to isolate the director's effect on the actual image.
        let features = MusicalFeatures(energy: 0.3, bass: 0.1, mids: 0.3, treble: 0.05, motion: 2)
        func render(_ state: VisualDirection) throws -> Data {
            var raw: CVPixelBuffer?
            XCTAssertEqual(CVPixelBufferCreate(nil, 640, 360, kCVPixelFormatType_32BGRA,
                [kCVPixelBufferMetalCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &raw), kCVReturnSuccess)
            let buffer = try XCTUnwrap(raw)
            try renderer.render(into: buffer, time: 10, features: features, seed: 42, direction: state)
            CVPixelBufferLockBaseAddress(buffer, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
            return Data(bytes: CVPixelBufferGetBaseAddress(buffer)!, count: CVPixelBufferGetBytesPerRow(buffer) * 360)
        }
        let a = try render(score.direction(at: 10)), b = try render(score.direction(at: 24)), reprise = try render(score.direction(at: 38))
        XCTAssertEqual(a, reprise)
        XCTAssertNotEqual(a, b)
        let before = try render(score.direction(at: 16 - 1.0 / 60)), after = try render(score.direction(at: 16 + 1.0 / 60))
        let delta = zip(before, after).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
        XCTAssertLessThan(Double(delta) / Double(before.count), 1, "Transitions must not introduce a frame-wide flash")
        let end = try render(score.direction(at: 48))
        let luminance = stride(from: 0, to: end.count, by: 4).reduce(0.0) { result, i in
            result + 0.0722 * Double(end[i]) + 0.7152 * Double(end[i + 1]) + 0.2126 * Double(end[i + 2])
        } / Double(end.count / 4)
        XCTAssertGreaterThan(luminance, 15, "The ending must remain visible")
        for (name, bytes) in [("a", a), ("b", b), ("ending", end)] {
            let image = CGImage(width: 640, height: 360, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bytes.count / 360,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue).union(.byteOrder32Little),
                provider: CGDataProvider(data: bytes as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("phantasie-directed-\(name).png"))
        }
    }
}
