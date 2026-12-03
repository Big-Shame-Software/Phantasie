import Foundation

public enum VideoOrientation: String, CaseIterable, Codable, Sendable, Identifiable {
    case landscape, portrait
    public var id: String { rawValue }
    public var title: String { self == .landscape ? "Landscape · 16:9" : "Portrait · 9:16" }
    public var aspectRatio: Double { self == .landscape ? 16.0 / 9 : 9.0 / 16 }
    public var profile: ExportProfile { self == .landscape ? .youtube : .portrait }
    public var previewWidth: Int { self == .landscape ? 960 : 540 }
    public var previewHeight: Int { self == .landscape ? 540 : 960 }
    public func profile(quality: ExportQuality) -> ExportProfile {
        quality == .full ? profile : ExportProfile(width: previewWidth, height: previewHeight, fps: 60)
    }
}

public enum ExportQuality: String, CaseIterable, Codable, Sendable, Identifiable {
    case full, preview
    public var id: String { rawValue }
    public var title: String { self == .full ? "Full · 4K" : "Preview · 540p" }
}
