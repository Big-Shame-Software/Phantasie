import XCTest
import AppKit
import AVFoundation
import CoreImage
import ImageIO
import UniformTypeIdentifiers
@testable import PhantasieCore

final class LabelExtrasTests: XCTestCase {
    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
    /// A plain test picture: a colour gradient with a bright square, written as PNG.
    private func writePNG(width: Int, height: Int, to url: URL, type: UTType = .png) throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.9, green: 0.4, blue: 0.1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0.1, green: 0.5, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: width / 4, y: height / 4, width: width / 2, height: height / 2))
        let image = try XCTUnwrap(context.makeImage())
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }
    private func decodedQRMessages(in artwork: LabelArtwork, bounds: CGRect?) throws -> [String] {
        let rect = try XCTUnwrap(bounds)
        let crop = try XCTUnwrap(artwork.image.cropping(to: rect.integral))
        let detector = try XCTUnwrap(CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
        let features = detector.features(in: CIImage(cgImage: crop)).compactMap { $0 as? CIQRCodeFeature }
        return features.compactMap(\.messageString)
    }

    // MARK: Label timing

    func testLabelTimingOnStaysVisibleAndFadeFollowsTheSchedule() {
        XCTAssertEqual(LabelTiming.opacity(at: 60, duration: 120, mode: .on), 1)
        XCTAssertEqual(LabelTiming.opacity(at: 0, duration: 120, mode: .fade), 1)
        XCTAssertEqual(LabelTiming.opacity(at: 7.99, duration: 120, mode: .fade), 1)
        XCTAssertEqual(LabelTiming.opacity(at: 9, duration: 120, mode: .fade), 0.5, accuracy: 0.0001)
        XCTAssertEqual(LabelTiming.opacity(at: 10, duration: 120, mode: .fade), 0)
        XCTAssertEqual(LabelTiming.opacity(at: 119, duration: 120, mode: .fade), 0)
        XCTAssertEqual(LabelTiming.opacity(at: 120, duration: 120, mode: .fade), 0)
        // A 5 s recording scales both times by one half: visible to 4 s, gone at 5 s.
        XCTAssertEqual(LabelTiming.opacity(at: 3.9, duration: 5, mode: .fade), 1)
        XCTAssertEqual(LabelTiming.opacity(at: 4.5, duration: 5, mode: .fade), 0.5, accuracy: 0.0001)
        XCTAssertEqual(LabelTiming.opacity(at: 5, duration: 5, mode: .fade), 0)
        XCTAssertEqual(LabelTiming.opacity(at: -1, duration: 5, mode: .fade), 0)
        XCTAssertEqual(LabelTiming.Mode(rawValue: "fade"), .fade)
    }

    // MARK: Links

    func testLinkNormalizationAndRejection() throws {
        XCTAssertNil(try QRLink.payload(from: "   "))
        XCTAssertEqual(try QRLink.payload(from: "  example.com/chroma  "), "https://example.com/chroma")
        XCTAssertEqual(try QRLink.payload(from: "https://example.com/a?b=1"), "https://example.com/a?b=1")
        XCTAssertEqual(try QRLink.payload(from: "HTTP://Example.com"), "HTTP://Example.com")
        XCTAssertEqual(try QRLink.payload(from: "example.co.uk:8080/x"), "https://example.co.uk:8080/x")
        for bad in ["ftp://example.com", "javascript:alert(1)", "mailto:a@example.com", "not a link", "example", "https://", "http://exa mple.com", "https://" + String(repeating: "a", count: 300)] {
            XCTAssertThrowsError(try QRLink.payload(from: bad), bad)
        }
        XCTAssertNil(SongCredits(title: "T", link: "  ").qrPayload)
        XCTAssertNil(SongCredits(title: "T", link: "ftp://example.com").qrPayload)
        XCTAssertEqual(SongCredits(title: "T", link: "example.com").qrPayload, "https://example.com")
    }

    // MARK: Cover art

    func testCoverArtIsDownscaledAndNonImagesAreRejected() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let big = folder.appendingPathComponent("big.png")
        try writePNG(width: 3000, height: 2000, to: big)
        let cover = try CoverArt(url: big)
        XCTAssertEqual(max(cover.image.width, cover.image.height), CoverArt.maxPixelSize)
        XCTAssertLessThanOrEqual(cover.image.width, CoverArt.maxPixelSize)
        let text = folder.appendingPathComponent("notes.jpg")
        try Data("not an image".utf8).write(to: text)
        XCTAssertThrowsError(try CoverArt(url: text)) { error in
            XCTAssertEqual(error.localizedDescription, "This file is not a readable image. Choose a JPEG or PNG.")
        }
        XCTAssertThrowsError(try CoverArt(data: Data([0, 1, 2, 3])))
    }

    func testEmbeddedArtworkIsReadWithoutChangingTheRecording() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("tone.wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
        // AVAudioFile finalizes the WAV header when it is released, so write inside its own scope.
        do {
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
        }
        let picture = folder.appendingPathComponent("art.jpg")
        try writePNG(width: 600, height: 600, to: picture, type: .jpeg)
        let artwork = try Data(contentsOf: picture)
        let plain = folder.appendingPathComponent("plain.m4a")
        let aac = try XCTUnwrap(AVAssetExportSession(asset: AVURLAsset(url: url), presetName: AVAssetExportPresetAppleM4A))
        try await aac.export(to: plain, as: .m4a)
        let tagged = folder.appendingPathComponent("tagged.m4a")
        let encoder = try XCTUnwrap(AVAssetExportSession(asset: AVURLAsset(url: plain), presetName: AVAssetExportPresetPassthrough))
        let item = AVMutableMetadataItem()
        item.identifier = .commonIdentifierArtwork
        item.value = artwork as NSData
        item.extendedLanguageTag = "und"
        encoder.metadata = [item]
        try await encoder.export(to: tagged, as: .m4a)
        let before = try Data(contentsOf: tagged)
        let cover = try await MetadataReader.readCover(tagged)
        XCTAssertNotNil(cover, "Embedded artwork should pre-fill the cover")
        XCTAssertEqual(try Data(contentsOf: tagged), before, "Reading artwork must not change the recording")
        let untagged = try await MetadataReader.readCover(url)
        XCTAssertNil(untagged)
    }

    // MARK: Layout

    func testQRCodeDecodesToTheExactLinkInLandscapeAndPortrait() throws {
        let link = "https://example.com/chroma-tone?track=12&ref=label"
        for (width, height) in [(1920, 1080), (1080, 1920)] {
            let credits = SongCredits(artist: "Beyonce", title: "Formation", album: "Lemonade", recordLabel: "Parkwood Entertainment", year: "2015", link: link)
            let artwork = try LabelArtwork.render(credits: credits, width: width, height: height)
            let qr = try XCTUnwrap(artwork.qrBounds)
            XCTAssertEqual(try decodedQRMessages(in: artwork, bounds: qr), [link], "\(width)x\(height)")
        }
    }

    func testQRCodeDecodesAtPreviewSize() throws {
        let link = "https://example.com/chroma-tone?track=12&ref=label"
        for (width, height) in [(960, 540), (540, 960)] {
            let credits = SongCredits(artist: "Beyonce", title: "Formation", album: "Lemonade", recordLabel: "Parkwood Entertainment", year: "2015", link: link)
            let artwork = try LabelArtwork.render(credits: credits, width: width, height: height)
            let qr = try XCTUnwrap(artwork.qrBounds)
            XCTAssertEqual(try decodedQRMessages(in: artwork, bounds: qr), [link], "\(width)x\(height)")
        }
    }

    func testQRCodeDecodesWithCoverPresent() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let picture = folder.appendingPathComponent("cover.png")
        try writePNG(width: 800, height: 500, to: picture)
        let cover = try CoverArt(url: picture)
        let credits = SongCredits(artist: "Beyonce", title: "Formation", album: "Lemonade", year: "2015", originallyBy: "Someone Else", link: "example.com/cover")
        for (width, height) in [(1920, 1080), (1080, 1920)] {
            let artwork = try LabelArtwork.render(credits: credits, cover: cover, width: width, height: height)
            XCTAssertEqual(try decodedQRMessages(in: artwork, bounds: artwork.qrBounds), ["https://example.com/cover"], "\(width)x\(height)")
        }
    }

    func testQRCodeIsLowerRightWithinSafeAreaAndAboutSixteenPercent() throws {
        for (width, height) in [(1920, 1080), (1080, 1920)] {
            let artwork = try LabelArtwork.render(credits: SongCredits(title: "Song", link: "example.com"), width: width, height: height)
            let qr = try XCTUnwrap(artwork.qrBounds)
            let w = CGFloat(width), h = CGFloat(height)
            XCTAssertLessThanOrEqual(qr.maxX, w * 0.95 + 0.5)
            XCTAssertGreaterThanOrEqual(qr.maxY, h * 0.95 - 0.5, "Bottom edge sits on the bottom inset")
            XCTAssertEqual(qr.width, qr.height, accuracy: 0.01)
            XCTAssertGreaterThan(qr.width / min(w, h), 0.12)
            XCTAssertLessThan(qr.width / min(w, h), 0.19)
            XCTAssertEqual(qr.width.truncatingRemainder(dividingBy: 1), 0, accuracy: 0.001, "Integer module scaling")
        }
    }

    func testCitationAndQRDoNotOverlapInEitherOrientation() throws {
        let long = String(repeating: "Extraordinarily long words keep going ", count: 12)
        let credits = SongCredits(artist: "Beyonce", title: long, album: "Lemonade", recordLabel: "Parkwood Entertainment", year: "2015", originallyBy: "Someone Else", link: "example.com/long")
        for (width, height) in [(1920, 1080), (1080, 1920)] {
            let artwork = try LabelArtwork.render(credits: credits, width: width, height: height)
            let text = try XCTUnwrap(artwork.textBounds)
            let qr = try XCTUnwrap(artwork.qrBounds)
            XCTAssertFalse(text.intersects(qr), "\(width)x\(height)")
            XCTAssertLessThan(text.maxX, qr.minX, "\(width)x\(height) citation stays left of the code")
            XCTAssertTrue(artwork.labelBounds.contains(qr))
            XCTAssertEqual(artwork.citationLineCount, 3)
        }
    }

    func testPortraitLabelIsOneBarAcrossTheBottomWithAnyMixOfExtras() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let picture = folder.appendingPathComponent("cover.png")
        try writePNG(width: 600, height: 600, to: picture)
        let image = try CoverArt(url: picture)
        for cover in [nil, image] {
            for link in ["", "example.com"] {
                let credits = SongCredits(artist: "Beyonce", title: "Formation", link: link)
                let artwork = try LabelArtwork.render(credits: credits, cover: cover, width: 1080, height: 1920)
                let name = "cover \(cover != nil), link '\(link)'"
                XCTAssertEqual(artwork.labelBounds.minX, 0, accuracy: 0.5, name)
                XCTAssertEqual(artwork.labelBounds.width, 1080, accuracy: 0.5, name)
                let text = try XCTUnwrap(artwork.textBounds)
                for side in [artwork.coverBounds, artwork.qrBounds].compactMap({ $0 }) {
                    XCTAssertTrue(artwork.labelBounds.contains(side), name)
                    XCTAssertFalse(text.intersects(side), name)
                    XCTAssertEqual(text.midY, side.midY, accuracy: 30, "\(name): text is centred in the row")
                }
            }
        }
        let wide = try LabelArtwork.render(credits: SongCredits(title: "Formation"), width: 1920, height: 1080)
        XCTAssertLessThan(wide.labelBounds.width, 960, "Landscape still hugs its text")
    }

    func testCoverSitsLeftOfTheCitationAtAReadableSize() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let picture = folder.appendingPathComponent("cover.png")
        try writePNG(width: 1200, height: 700, to: picture)
        let cover = try CoverArt(url: picture)
        let credits = SongCredits(artist: "Beyonce", title: "Formation", album: "Lemonade", recordLabel: "Parkwood Entertainment", year: "2015", originallyBy: "Someone Else")
        for (width, height) in [(1920, 1080), (1080, 1920)] {
            let artwork = try LabelArtwork.render(credits: credits, cover: cover, width: width, height: height)
            let art = try XCTUnwrap(artwork.coverBounds)
            let text = try XCTUnwrap(artwork.textBounds)
            XCTAssertEqual(art.width, art.height, accuracy: 0.01, "Square cover")
            XCTAssertLessThan(art.maxX, text.minX, "Cover is to the left of the citation")
            XCTAssertEqual(art.minX, CGFloat(width) * 0.05, accuracy: 0.5, "Cover starts on the left safe inset")
            XCTAssertEqual(art.maxY, CGFloat(height) * 0.95, accuracy: 1.5, "Cover bottom sits on the safe inset")
            XCTAssertGreaterThanOrEqual(art.height, CGFloat(min(width, height)) * 0.16 - 0.5, "Cover is large enough to read as album art")
            XCTAssertGreaterThanOrEqual(text.minY, art.minY - 1.5, "Text stays within the cover's height")
            XCTAssertLessThanOrEqual(text.maxY, art.maxY + 1.5)
            XCTAssertLessThanOrEqual(text.maxX, CGFloat(width) * (height > width ? 0.95 : 0.85) + 0.5)
            XCTAssertTrue(artwork.labelBounds.contains(art))
        }
        let plain = try LabelArtwork.render(credits: credits, width: 1920, height: 1080)
        XCTAssertNil(plain.coverBounds)
        XCTAssertNil(plain.qrBounds)
    }
}
