import SwiftUI
import PhantasieCore

struct LabelPreviewView: View {
    let credits: SongCredits
    let orientation: VideoOrientation
    var cover: CoverArt?
    @State private var artwork: LabelArtwork?
    @State private var error: String?
    private struct Request: Hashable {
        let credits: SongCredits
        let orientation: VideoOrientation
        let cover: CoverArt?
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Label preview").font(.headline)
            ZStack {
                LinearGradient(colors: [Color(red: 0.035, green: 0.04, blue: 0.08), Color(red: 0.1, green: 0.13, blue: 0.22)], startPoint: .topLeading, endPoint: .bottomTrailing)
                if let artwork { Image(decorative: artwork.image, scale: 1).resizable().interpolation(.high) }
            }
            .aspectRatio(orientation.aspectRatio, contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: 240)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .accessibilityLabel("\(orientation.title) frame. \(credits.lines.joined(separator: " "))\(cover == nil ? "" : " Album cover included.")\(credits.qrPayload == nil ? "" : " QR code included.")")
            Text("\(orientation.profile.width) × \(orientation.profile.height) · 60 fps")
                .font(.caption).foregroundStyle(.secondary)
            if let artwork, let detail = artwork.image.cropping(to: artwork.labelBounds.integral), !credits.lines.isEmpty {
                Text("Label detail").font(.caption).foregroundStyle(.secondary)
                Image(decorative: detail, scale: 1).resizable().interpolation(.high).scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 150, alignment: .leading)
                    .background(Color(red: 0.06, green: 0.075, blue: 0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            if let error { Label(error, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.red) }
            Text("Typography and placement match export. The preview shows the label fully visible; Label timing applies in the video.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .task(id: Request(credits: credits.cleaned, orientation: orientation, cover: cover)) {
            do {
                try await Task.sleep(for: .milliseconds(100))
                let request = Request(credits: credits.cleaned, orientation: orientation, cover: cover)
                let result = try await Task.detached {
                    try LabelArtwork.render(credits: request.credits, cover: request.cover, width: request.orientation.previewWidth, height: request.orientation.previewHeight)
                }.value
                try Task.checkCancellation()
                artwork = result; error = nil
            } catch is CancellationError {} catch { self.error = error.localizedDescription }
        }
    }
}
