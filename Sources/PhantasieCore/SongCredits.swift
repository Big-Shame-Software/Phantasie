import Foundation
import AVFoundation

public struct SongCredits: Codable, Sendable, Hashable {
    public var artist: String
    public var title: String
    public var album: String
    public var recordLabel: String
    public var year: String
    public var originallyBy: String
    /// Web link encoded as a QR code on the label. Empty means no code. Never written into the exported file.
    public var link: String
    public init(artist: String = "", title: String = "", album: String = "", recordLabel: String = "", year: String = "", originallyBy: String = "", link: String = "") {
        self.artist = artist; self.title = title; self.album = album; self.recordLabel = recordLabel; self.year = year; self.originallyBy = originallyBy; self.link = link
    }
    public var cleaned: SongCredits {
        func clean(_ text: String) -> String { text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ") }
        return SongCredits(artist: clean(artist), title: clean(title), album: clean(album), recordLabel: clean(recordLabel), year: clean(year), originallyBy: clean(originallyBy), link: clean(link))
    }
    /// The URL to encode, or nil when there is no usable link (empty, or invalid: see QRLink).
    public var qrPayload: String? { (try? QRLink.payload(from: link)) ?? nil }
    public var isValid: Bool { !cleaned.title.isEmpty }
    public var originalAttribution: String {
        let name = cleaned.originallyBy
        return name.isEmpty ? "" : "Originally by \(name)"
    }
    /// Citation for the label: Artist. “Title.” Album. Record label, Year.
    /// Each part gets a period unless it already ends in . ! or ?; missing parts are omitted.
    public var citation: String { citationRuns.map(\.text).joined() }
    /// The same citation split into runs, so the title can be set in the heavier weight.
    var citationRuns: [(text: String, isTitle: Bool)] {
        let c = cleaned
        func sentence(_ text: String) -> String {
            guard let last = text.last, !".!?".contains(last) else { return text }
            return text + "."
        }
        var parts: [(text: String, isTitle: Bool)] = []
        if !c.artist.isEmpty { parts.append((sentence(c.artist), false)) }
        if !c.title.isEmpty { parts.append(("\u{201C}" + sentence(c.title) + "\u{201D}", true)) }
        if !c.album.isEmpty { parts.append((sentence(c.album), false)) }
        let publication = [c.recordLabel, c.year].filter { !$0.isEmpty }.joined(separator: ", ")
        if !publication.isEmpty { parts.append((sentence(publication), false)) }
        var runs: [(text: String, isTitle: Bool)] = []
        for (index, part) in parts.enumerated() {
            if index > 0 { runs.append((" ", false)) }
            runs.append(part)
        }
        return runs
    }
    public var lines: [String] { let c = cleaned; return [c.citation, c.originalAttribution].filter { !$0.isEmpty } }
    // The cover attribution is visual only; export ordinary song metadata without extra cover tags.
    public var exportMetadata: [AVMetadataItem] {
        let c = cleaned
        let values: [(AVMetadataIdentifier, String)] = [(.commonIdentifierTitle, c.title), (.iTunesMetadataArtist, c.artist),
            (.commonIdentifierAlbumName, c.album), (.iTunesMetadataReleaseDate, c.year)]
        return values.filter { !$0.1.isEmpty }.map { identifier, value in
            let item = AVMutableMetadataItem()
            item.identifier = identifier; item.value = value as NSString
            item.extendedLanguageTag = "und"
            return item
        }
    }

}

public enum MetadataReader {
    public static func read(_ source: URL) async throws -> SongCredits {
        try await withPreparedAsset(source) { asset in
            let metadata = try await asset.load(.metadata)
            let common = try await asset.load(.commonMetadata)
            func value(_ ids: [AVMetadataIdentifier]) async throws -> String {
                for id in ids {
                    for item in AVMetadataItem.metadataItems(from: common + metadata, filteredByIdentifier: id) {
                        if let string = try await item.load(.stringValue), !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return string }
                    }
                }
                return ""
            }
            let title = try await value([.commonIdentifierTitle, .id3MetadataTitleDescription, .quickTimeMetadataTitle])
            let artist = try await value([.commonIdentifierArtist, .iTunesMetadataArtist, .quickTimeMetadataArtist])
            let album = try await value([.commonIdentifierAlbumName, .iTunesMetadataAlbum, .id3MetadataAlbumTitle])
            let publisher = try await value([.commonIdentifierPublisher, .iTunesMetadataPublisher, .id3MetadataPublisher])
            let date = try await value([.iTunesMetadataReleaseDate, .id3MetadataYear, .quickTimeMetadataYear])
            // Read a release year only; file creation dates are not release credits.
            let year = date.range(of: #"^\d{4}(?:$|[-/])"#, options: .regularExpression).map { _ in String(date.prefix(4)) } ?? ""
            return SongCredits(artist: artist, title: title, album: album, recordLabel: publisher, year: year).cleaned
        }
    }
    /// Embedded album art, downscaled on load. Nil when the file has no readable artwork. The audio file is never changed.
    public static func readCover(_ source: URL) async throws -> CoverArt? {
        try await withPreparedAsset(source) { asset in
            let metadata = try await asset.load(.metadata)
            let common = try await asset.load(.commonMetadata)
            for item in AVMetadataItem.metadataItems(from: common + metadata, filteredByIdentifier: .commonIdentifierArtwork) {
                if let data = try await item.load(.dataValue), let cover = try? CoverArt(data: data) { return cover }
            }
            return nil
        }
    }
    private static func withPreparedAsset<T>(_ source: URL, _ body: (AVURLAsset) async throws -> T) async throws -> T {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("phantasie-metadata-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let readable = try await AudioSourcePreparer.prepare(source, in: directory)
        return try await body(AVURLAsset(url: readable))
    }
}

public enum LabelTiming {
    /// On keeps the label for the whole video. Fade shows it for 8 s, fades it out over the next 2 s, then leaves it off.
    /// Recordings under 10 s scale both times by duration / 10.
    public enum Mode: String, CaseIterable, Identifiable, Sendable {
        case on, fade
        public var id: String { rawValue }
        public var title: String { self == .on ? "On" : "Fade" }
    }
    public static func opacity(at time: Double, duration: Double, mode: Mode = .on) -> Float {
        guard duration.isFinite, time.isFinite, duration > 0, time >= 0, time < duration else { return 0 }
        guard mode == .fade else { return 1 }
        let scale = min(1, duration / 10)
        let fadeStart = 8 * scale, fadeEnd = 10 * scale
        if time < fadeStart { return 1 }
        if time >= fadeEnd { return 0 }
        return Float(1 - (time - fadeStart) / (fadeEnd - fadeStart))
    }
}
