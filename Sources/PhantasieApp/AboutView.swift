import SwiftUI

struct AboutCommand: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About Phantasie") { openWindow(id: "about") }
        }
    }
}

/// Branded About window (styleguide §9).
struct AboutView: View {
    @Environment(\.colorScheme) private var colorScheme

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "development"
        let build = info?["CFBundleVersion"] as? String ?? "0"
        return "Version \(short) (\(build))"
    }

    /// Copied into the app by Scripts/build-app.sh; absent under `swift run`.
    private var publisherMark: NSImage? {
        Bundle.main.url(forResource: "big-shame-logo", withExtension: "png").flatMap(NSImage.init(contentsOf:))
    }

    var body: some View {
        VStack(spacing: 0) {
            BSSRainbowStripe()
            VStack(spacing: 14) {
                PixelTape(size: 112)
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: "sparkle")
                            .font(.title)
                            .foregroundStyle(BSSBrand.hotMagenta)
                            .offset(x: 26, y: -16)
                            .accessibilityHidden(true)
                    }
                    .padding(.top, 8)
                VStack(spacing: 4) {
                    Text("Phantasie").font(.title.weight(.semibold))
                    Text(version).font(.callout).foregroundStyle(.secondary)
                }
                Text("One song in, one light show out. We just hold the lamp.")
                    .multilineTextAlignment(.center)
                Text("Filed under: Music and Audio Production")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let publisherMark {
                    Image(nsImage: publisherMark)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 200)
                        .accessibilityLabel("Big Shame Software")
                }
                VStack(spacing: 2) {
                    Text("N©! Big Shame Software 2026")
                    Text("a Big Shame Software app · public domain")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 24)
        }
        .frame(width: 360)
        .foregroundStyle(colorScheme == .dark ? BSSBrand.cream : BSSBrand.plumInk)
        .background(BSSBrand.surface(colorScheme, category: .media))
    }
}
