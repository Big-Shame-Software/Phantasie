import SwiftUI
import AVFoundation
import MetalKit
import PhantasieCore

/// One recording previewed live: analysed once, then drawn on demand in step with its audio.
/// It owns the recording's security-scoped access until `end(releasingAccess:)`.
@MainActor @Observable final class PreviewSession {
    enum Phase { case preparing(String), ready, failed(String) }
    let request: ConfirmedExport
    private(set) var phase: Phase = .preparing("Opening recording")
    private(set) var plan: SongPlan?
    private(set) var live: LivePreview?
    private(set) var duration: Double = 0
    private(set) var isPlaying = false
    /// Playback position for the scrub bar; the picture reads the player's clock directly.
    var position: Double = 0
    var isScrubbing = false
    @ObservationIgnored let player = AVPlayer()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var statusObserver: NSKeyValueObservation?
    @ObservationIgnored private var itemObserver: NSKeyValueObservation?
    @ObservationIgnored private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("phantasie-preview-\(UUID().uuidString)")

    init(request: ConfirmedExport) {
        self.request = request
        task = Task { await prepare() }
    }

    private func prepare() async {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let source = request.source, folder = folder
            let readable = try await AudioSourcePreparer.prepare(source, in: folder)
            let work = Task.detached {
                try await SongPlan.make(readableSource: readable) { stage in Task { @MainActor [weak self] in self?.showStage(stage) } }
            }
            let plan = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
            try Task.checkCancellation()
            live = try LivePreview(plan: plan, credits: request.credits, cover: request.cover, labelTiming: request.timing, orientation: request.orientation)
            self.plan = plan
            duration = plan.duration
            let item = AVPlayerItem(url: readable)
            itemObserver = item.observe(\.status, options: [.new]) { [weak self] item, _ in
                guard item.status == .failed else { return }
                let message = item.error?.localizedDescription ?? "The audio could not be played."
                Task { @MainActor in self?.phase = .failed(message) }
            }
            player.replaceCurrentItem(with: item)
            timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 20), queue: .main) { [weak self] time in
                MainActor.assumeIsolated {
                    guard let self, !self.isScrubbing, time.seconds.isFinite else { return }
                    self.position = min(self.duration, time.seconds)
                }
            }
            statusObserver = player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] player, _ in
                let playing = player.timeControlStatus != .paused
                Task { @MainActor in self?.isPlaying = playing }
            }
            phase = .ready
        } catch is CancellationError {
        } catch {
            if !Task.isCancelled { phase = .failed(error.localizedDescription) }
        }
    }
    private func showStage(_ stage: String) { if case .preparing = phase { phase = .preparing(stage) } }

    func togglePlayback() {
        guard case .ready = phase else { return }
        if isPlaying { player.pause(); return }
        if position >= duration - 0.05 { seek(to: 0) }
        player.play()
    }
    func pause() { player.pause() }
    /// Loose seeks while the scrub bar is dragged keep it responsive on long files; the exact seek follows when it is let go.
    func seek(to seconds: Double) {
        position = min(max(0, seconds), duration)
        let tolerance = isScrubbing ? CMTime(seconds: 0.1, preferredTimescale: 600) : .zero
        player.seek(to: CMTime(seconds: position, preferredTimescale: 600), toleranceBefore: tolerance, toleranceAfter: tolerance)
    }
    /// Stops playback and analysis and deletes the temporary folder. Pass false when the access moves on to an export or the credits sheet.
    func end(releasingAccess: Bool) {
        task?.cancel(); task = nil
        player.pause()
        if let timeObserver { player.removeTimeObserver(timeObserver); self.timeObserver = nil }
        statusObserver?.invalidate(); statusObserver = nil
        itemObserver?.invalidate(); itemObserver = nil
        player.replaceCurrentItem(with: nil)
        live = nil
        try? FileManager.default.removeItem(at: folder)
        if releasingAccess && request.accessed { request.source.stopAccessingSecurityScopedResource() }
    }
}

/// The preview screen in the main window: picture, transport and the next steps.
struct LivePreviewScreen: View {
    @Bindable var session: PreviewSession
    let onEditCredits: () -> Void
    let onExport: () -> Void
    let onClose: () -> Void

    var body: some View {
        switch session.phase {
        case .preparing(let stage):
            Text(stage).font(.title2)
            ProgressView().controlSize(.small)
            Text("The song is analysed once; the export reuses it.").font(.caption).foregroundStyle(.secondary)
            Button("Cancel") { onClose() }
        case .failed(let message):
            Label("This recording could not be previewed.", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            Text(message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled).frame(maxWidth: 480)
            HStack {
                Button("Edit Credits") { onEditCredits() }
                Button("Close") { onClose() }
            }
        case .ready:
            if let live = session.live {
                LivePreviewView(live: live, player: session.player)
                    .aspectRatio(CGFloat(session.request.orientation.aspectRatio), contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .layoutPriority(1)
                    .accessibilityLabel("Live preview of the video")
            }
            transport
            HStack {
                Button("Edit Credits") { onEditCredits() }
                Button("Close") { onClose() }
                Spacer().frame(width: 24)
                Button("Export…") { onExport() }.buttonStyle(.borderedProminent)
            }
        }
    }

    private var transport: some View {
        HStack(spacing: 12) {
            Button { session.togglePlayback() } label: {
                Image(systemName: session.isPlaying ? "pause.fill" : "play.fill").frame(width: 16)
            }
            .keyboardShortcut(.space, modifiers: [])
            .accessibilityLabel(session.isPlaying ? "Pause" : "Play")
            Text(clock(session.position)).monospacedDigit().foregroundStyle(.secondary)
            Slider(value: Binding(get: { session.position }, set: { session.seek(to: $0) }), in: 0...max(session.duration, 0.01)) { editing in
                session.isScrubbing = editing
                if !editing { session.seek(to: session.position) }
            }
            .accessibilityLabel("Playback position")
            Text(clock(session.duration)).monospacedDigit().foregroundStyle(.secondary)
        }
        .frame(maxWidth: 720)
    }
    private func clock(_ seconds: Double) -> String {
        let whole = Int(max(0, seconds.isFinite ? seconds : 0))
        return whole >= 3600 ? String(format: "%d:%02d:%02d", whole / 3600, whole / 60 % 60, whole % 60) : String(format: "%d:%02d", whole / 60, whole % 60)
    }
}

/// Metal view that draws the frame for the player's current time on every display refresh.
/// It draws at the preview's fixed size and the layer scales it to the view, so the label sits exactly where it will in the export.
struct LivePreviewView: NSViewRepresentable {
    let live: LivePreview
    let player: AVPlayer

    func makeCoordinator() -> Coordinator { Coordinator(live: live, player: player) }
    func makeNSView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: live.device)
        view.colorPixelFormat = .bgra8Unorm
        // The shader writes the frame directly into the drawable.
        view.framebufferOnly = false
        view.autoResizeDrawable = false
        view.drawableSize = CGSize(width: live.width, height: live.height)
        view.preferredFramesPerSecond = 60
        // The shader encodes Rec. 709, as the exported video is tagged.
        view.colorspace = CGColorSpace(name: CGColorSpace.itur_709)
        view.delegate = context.coordinator
        return view
    }
    func updateNSView(_ view: MTKView, context: Context) {
        context.coordinator.live = live
        context.coordinator.player = player
        if view.drawableSize != CGSize(width: live.width, height: live.height) { view.drawableSize = CGSize(width: live.width, height: live.height) }
    }
    static func dismantleNSView(_ view: MTKView, coordinator: Coordinator) {
        view.isPaused = true
        view.delegate = nil
    }

    final class Coordinator: NSObject, MTKViewDelegate {
        var live: LivePreview
        var player: AVPlayer
        private var drawnTime: Double?
        init(live: LivePreview, player: AVPlayer) { self.live = live; self.player = player }
        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { drawnTime = nil }
        func draw(in view: MTKView) {
            let time = player.currentTime().seconds
            let now = time.isFinite ? time : 0
            // A paused, unmoved player keeps the last frame instead of redrawing it 60 times a second.
            if now == drawnTime { return }
            guard let drawable = view.currentDrawable, let command = live.makeCommandBuffer() else { return }
            do { try live.encode(time: now, into: drawable.texture, commandBuffer: command) } catch { return }
            command.present(drawable)
            command.commit()
            drawnTime = now
        }
    }
}
