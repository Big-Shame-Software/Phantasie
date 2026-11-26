import Foundation

/// Artist names the user has confirmed, most recent first, kept in UserDefaults.
public struct ArtistMemory {
    public static let limit = 50
    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = "rememberedArtists") {
        self.defaults = defaults; self.key = key
    }

    public var names: [String] { defaults.stringArray(forKey: key) ?? [] }

    /// Trims and collapses whitespace like SongCredits.cleaned. The newest spelling replaces older case-insensitive matches.
    public func remember(_ name: String) {
        let clean = name.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        guard !clean.isEmpty else { return }
        var updated = names.filter { $0.compare(clean, options: .caseInsensitive) != .orderedSame }
        updated.insert(clean, at: 0)
        defaults.set(Array(updated.prefix(Self.limit)), forKey: key)
    }

    public func clear() { defaults.removeObject(forKey: key) }
}
