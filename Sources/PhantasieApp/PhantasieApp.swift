import SwiftUI
import UniformTypeIdentifiers
import PhantasieCore

@main struct PhantasieApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // A single window: one recording is exported at a time.
        Window("Phantasie", id: "main") {
            ContentView(model: delegate.model).frame(minWidth: 620, minHeight: 460)
        }
        .commands { AboutCommand() }

        Window("About Phantasie", id: "about") { AboutView() }
            .windowResizability(.contentSize)
            .windowStyle(.hiddenTitleBar)
            .restorationBehavior(.disabled)
    }
}

/// Export state lives outside the window, so closing the window cannot orphan a running export.
@MainActor @Observable final class ExportModel {
    var progress: Double = 0
    var stage = ""
    var task: Task<Void, Never>?
    var output: URL?
    /// The live preview on screen, if any. It holds the recording's access until it ends.
    var preview: PreviewSession?
    var error: String?
    /// Files handed over by Finder or the Dock, waiting for ContentView to review them.
    var incoming: [URL] = []
    /// Reopens the main window if the user closed it; set by ContentView.
    var openMainWindow: (() -> Void)?
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = ExportModel()

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { model.task == nil }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard !urls.isEmpty else { return }
        model.incoming.append(contentsOf: urls)
        model.openMainWindow?()
        NSApp.activate()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // A preview holds no unsaved work; end it so its temporary folder is removed.
        model.preview?.end(releasingAccess: true); model.preview = nil
        guard let task = model.task else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Stop the export and quit?"
        alert.informativeText = "The unfinished video will be discarded."
        alert.addButton(withTitle: "Keep Exporting")
        alert.addButton(withTitle: "Stop and Quit")
        guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        // Wait for cancellation so the temporary export folder is removed before exit.
        task.cancel()
        Task {
            await task.value
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

struct ContentView: View {
    @Bindable var model: ExportModel
    @Environment(\.openWindow) private var openWindow
    @AppStorage("videoOrientation") private var orientation: VideoOrientation = .landscape
    @AppStorage("labelTiming") private var labelTiming: LabelTiming.Mode = .on
    @State private var pendingExport: ConfirmedExport?
    @State private var pendingPreview: ConfirmedExport?
    @State private var cover: CoverArt?
    @State private var coverError: String?
    @State private var choosingCover = false
    @State private var coverTargeted = false
    @State private var pendingSource: URL?
    @State private var pendingAccess = false
    @State private var credits = SongCredits()
    @State private var loadingMetadata = false
    @State private var metadataNotice: String?
    @State private var showingCredits = false
    @State private var importing = false
    @State private var showingError = false
    @State private var targeted = false
    @State private var artistMemory = ArtistMemory()
    @State private var rememberedArtists: [String] = []
    @State private var choosingDestination = false
    var body: some View {
        VStack(spacing: 24) {
            HStack { Text("PHANTASIE").font(.system(.caption, design: .rounded).weight(.bold)).tracking(4); Spacer(); Text("LIVING LIGHT").font(.caption2).foregroundStyle(.secondary) }
            Spacer()
            if model.task == nil, model.preview != nil {
                EmptyView()
            } else if model.output != nil {
                Image(systemName: "checkmark.circle").font(.system(size: 64, weight: .ultraLight)).accessibilityHidden(true)
            } else {
                PixelTape(size: 128)
            }
            if model.task != nil {
                Text(model.stage).font(.title2)
                ProgressView(value: model.progress).frame(maxWidth: 380)
                Text("\(Int(model.progress * 100))%").monospacedDigit().foregroundStyle(.secondary)
                Button("Cancel") { model.task?.cancel() }
            } else if let preview = model.preview {
                LivePreviewScreen(session: preview, onEditCredits: editCredits, onExport: exportFromPreview, onClose: closePreview)
            } else if let output = model.output {
                Text("Music video created").font(.title)
                Text(output.lastPathComponent).foregroundStyle(.secondary)
                HStack {
                    Button("Play Video") { NSWorkspace.shared.open(output) }
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([output]) }
                }
                Button("Choose Another Song") { importing = true }
            } else {
                Text("Drop a song here").font(.system(size: 34, weight: .light))
                Text("It comes back as a video of moving light.").foregroundStyle(.secondary)
                Button("Choose Audio File") { importing = true }.buttonStyle(.borderedProminent)
            }
            if model.error != nil {
                Label("This recording could not be exported.", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                Button("Show Error Details") { showingError = true }
            }
            Spacer()
            Text("4K · 60 fps · \(orientation == .landscape ? "16:9" : "9:16") · Entirely on your Mac").font(.caption).foregroundStyle(.secondary)
        }
        .padding(36).frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(targeted ? Color.accentColor : .clear, lineWidth: 2).padding(12))
        .sheet(isPresented: $showingCredits, onDismiss: {
            releasePendingSource()
            // The next recording starts with no cover; a confirmed cover was already captured with the export.
            cover = nil; coverError = nil
            if let request = pendingPreview {
                pendingPreview = nil
                model.error = nil; model.output = nil
                model.preview = PreviewSession(request: request)
            }
            if let request = pendingExport {
                pendingExport = nil
                if let choice = chooseDestination(for: request) {
                    startExport(request, to: choice.destination, overwrite: choice.overwrite, plan: nil)
                } else if request.accessed { request.source.stopAccessingSecurityScopedResource() }
            }
        }) {
            VStack(alignment: .leading, spacing: 18) {
                Text("Song identification").font(.title2)
                Text(pendingSource?.lastPathComponent ?? "").foregroundStyle(.secondary).lineLimit(1)
                if loadingMetadata { ProgressView("Reading embedded credits…") }
                else {
                    Text("Review the embedded credits or enter missing details. Only the title is required.").foregroundStyle(.secondary)
                    if let metadataNotice { Label(metadataNotice, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange) }
                    Picker("Video format", selection: $orientation) {
                        ForEach(VideoOrientation.allCases) { format in Text(format.title).tag(format) }
                    }.pickerStyle(.segmented)
                    HStack(alignment: .top, spacing: 24) {
                        creditsForm.frame(width: 355)
                        Divider()
                        // Scrolls on its own so the sheet keeps the same height as the form on a 900 pt screen.
                        ScrollView {
                            LabelPreviewView(credits: credits, orientation: orientation, cover: cover).frame(width: 320)
                        }.frame(width: 340, height: 480)
                    }
                }
                HStack {
                    Button("Cancel") { showingCredits = false }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("Preview") { confirmCredits(preview: true) }
                        .disabled(loadingMetadata || !credits.isValid || linkProblem != nil)
                    Button("Continue to Export…") { confirmCredits(preview: false) }
                        .keyboardShortcut(.defaultAction).disabled(loadingMetadata || !credits.isValid || linkProblem != nil)
                }
            }.padding(24).frame(width: 800).interactiveDismissDisabled(loadingMetadata)
                .onAppear { rememberedArtists = artistMemory.names }
        }
        .sheet(isPresented: $showingError) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Export error").font(.title2)
                ScrollView { Text(model.error ?? "").textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                HStack {
                    Button("Copy Error") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(model.error ?? "", forType: .string)
                    }
                    Spacer()
                    Button("Done") { showingError = false }.keyboardShortcut(.defaultAction)
                }
            }.padding(24).frame(width: 560, height: 320)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
            switch result { case .success(let url): begin(url); case .failure(let failure): model.error = failure.localizedDescription }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard model.task == nil, pendingSource == nil, let url = urls.first else { return false }; begin(url); return true
        } isTargeted: { targeted = $0 }
        .onChange(of: model.incoming) { _, _ in openIncoming() }
        .onAppear { model.openMainWindow = { openWindow(id: "main") }; openIncoming() }
        // Closing the window must not leave the preview playing with nothing on screen.
        .onDisappear { model.preview?.pause() }
    }
    private var linkProblem: String? {
        do { _ = try QRLink.payload(from: credits.link); return nil } catch { return error.localizedDescription }
    }
    private var creditsForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            Form {
                HStack {
                    TextField("Artist", text: $credits.artist)
                    rememberedArtistsMenu { credits.artist = $0 }
                }
                TextField("Song title", text: $credits.title)
                TextField("Album", text: $credits.album)
                TextField("Record label", text: $credits.recordLabel)
                TextField("Year", text: $credits.year)
                HStack {
                    TextField("Originally by", text: $credits.originallyBy)
                    rememberedArtistsMenu { credits.originallyBy = $0 }
                }
                TextField("QR code link", text: $credits.link)
            }
            .textFieldStyle(.roundedBorder)
            if let linkProblem { Label(linkProblem, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.red) }
            Text("For a cover song, enter the original artist in Originally by. A link adds a scannable QR code, lower right.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            Text("Album cover").font(.headline)
            coverWell
            Divider()
            Picker("Label", selection: $labelTiming) {
                ForEach(LabelTiming.Mode.allCases) { mode in Text(mode.title).tag(mode) }
            }.pickerStyle(.segmented)
            Text(labelTiming == .on ? "The label stays visible for the whole video."
                : "Visible for 8 seconds, then fades out over 2. The cover and QR code fade with it.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
    private var coverWell: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(.quaternary)
                if let cover {
                    Image(decorative: cover.image, scale: 1).resizable().scaledToFill()
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    Image(systemName: "photo").font(.title).foregroundStyle(.secondary)
                }
            }
            .frame(width: 88, height: 88)
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(coverTargeted ? Color.accentColor : .clear, lineWidth: 2))
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first else { return false }
                loadCover(url)
                return true
            } isTargeted: { coverTargeted = $0 }
            .accessibilityLabel(cover == nil ? "Album cover: none" : "Album cover")
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Button("Choose Image…") { choosingCover = true }
                    Button("Remove") { cover = nil; coverError = nil }.disabled(cover == nil)
                }
                Text("Drop a JPEG or PNG on the square. Your audio file is unchanged.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let coverError { Label(coverError, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.red) }
            }
        }
        .fileImporter(isPresented: $choosingCover, allowedContentTypes: [.image]) { result in
            switch result {
            case .success(let url): loadCover(url)
            case .failure: coverError = "This file is not a readable image. Choose a JPEG or PNG."
            }
        }
    }
    /// A dropped or chosen image replaces the cover; an unreadable file leaves the current cover in place.
    private func loadCover(_ url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do { cover = try CoverArt(url: url); coverError = nil }
        catch { coverError = error.localizedDescription }
    }
    @ViewBuilder private func rememberedArtistsMenu(fill: @escaping (String) -> Void) -> some View {
        if !rememberedArtists.isEmpty {
            Menu {
                ForEach(rememberedArtists, id: \.self) { name in Button(name) { fill(name) } }
                Divider()
                Button("Forget All Artists", role: .destructive) { artistMemory.clear(); rememberedArtists = [] }
            } label: {
                Image(systemName: "person.crop.circle")
            }
            .menuStyle(.borderlessButton).fixedSize()
            .accessibilityLabel("Remembered artists")
        }
    }
    /// Takes files delivered by Finder or the Dock. Only one recording runs at a time, so a busy app gets an alert instead.
    private func openIncoming() {
        let urls = model.incoming
        guard let first = urls.first else { return }
        model.incoming = []
        let busy = model.task != nil || pendingSource != nil || pendingExport != nil || choosingDestination
        if busy {
            Task { _ = notice("Finish or cancel the current recording first.", buttons: ["OK"]) }
        } else if urls.count > 1 {
            Task {
                let detail = "Using \(first.lastPathComponent). The other files were not opened."
                if notice(detail, buttons: ["Continue", "Cancel"]) == .alertFirstButtonReturn { begin(first) }
            }
        } else {
            begin(first)
        }
    }
    /// An AppKit alert: a SwiftUI alert cannot appear while a review or error sheet is up.
    private func notice(_ detail: String, buttons: [String]) -> NSApplication.ModalResponse {
        let alert = NSAlert()
        alert.messageText = "Phantasie takes one recording at a time."
        alert.informativeText = detail
        buttons.forEach { alert.addButton(withTitle: $0) }
        return alert.runModal()
    }
    private func begin(_ source: URL) {
        guard model.task == nil, pendingSource == nil else { return }
        // A new recording replaces the one being previewed.
        closePreview()
        model.error = nil
        pendingAccess = source.startAccessingSecurityScopedResource()
        pendingSource = source
        credits = SongCredits(); metadataNotice = nil; cover = nil; coverError = nil; loadingMetadata = true; showingCredits = true
        Task {
            do {
                let embedded = try await Task.detached { try await MetadataReader.read(source) }.value
                // A cancelled review must not fill in the next recording's form.
                guard pendingSource == source else { return }
                credits = embedded
                cover = try? await Task.detached { try await MetadataReader.readCover(source) }.value
            } catch {
                guard pendingSource == source else { return }
                metadataNotice = "Embedded credits could not be read. Enter the song details below."
            }
            loadingMetadata = false
        }
    }
    private func releasePendingSource() {
        if pendingAccess, let pendingSource { pendingSource.stopAccessingSecurityScopedResource() }
        pendingSource = nil; pendingAccess = false
    }
    private func confirmCredits(preview: Bool) {
        guard let source = pendingSource, credits.isValid, linkProblem == nil else { return }
        let accessed = pendingAccess
        let confirmed = credits.cleaned
        artistMemory.remember(confirmed.originallyBy)
        artistMemory.remember(confirmed.artist)
        let request = ConfirmedExport(source: source, accessed: accessed, credits: confirmed, orientation: orientation, timing: labelTiming, cover: cover)
        if preview { pendingPreview = request } else { pendingExport = request }
        // The request now owns the recording's access; the sheet's dismissal must not release it.
        pendingSource = nil; pendingAccess = false; showingCredits = false
    }
    /// Back to the credits sheet with the previewed choices; the recording's access moves back to the sheet.
    private func editCredits() {
        guard let preview = model.preview else { return }
        let request = preview.request
        preview.end(releasingAccess: false); model.preview = nil
        pendingSource = request.source; pendingAccess = request.accessed
        credits = request.credits; cover = request.cover; coverError = nil; metadataNotice = nil; loadingMetadata = false
        orientation = request.orientation; labelTiming = request.timing
        showingCredits = true
    }
    /// Exports the previewed recording, reusing its analysis. Cancelling the save panel keeps the preview.
    private func exportFromPreview() {
        guard let preview = model.preview, let plan = preview.plan else { return }
        preview.pause()
        guard let choice = chooseDestination(for: preview.request) else { return }
        preview.end(releasingAccess: false); model.preview = nil
        startExport(preview.request, to: choice.destination, overwrite: choice.overwrite, plan: plan)
    }
    private func closePreview() {
        model.preview?.end(releasingAccess: true); model.preview = nil
    }
    private func chooseDestination(for request: ConfirmedExport) -> (destination: URL, overwrite: Bool)? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        let name = [request.credits.artist, request.credits.title].filter { !$0.isEmpty }.joined(separator: " - ")
        panel.nameFieldStringValue = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-") + ".mp4"
        panel.directoryURL = request.source.deletingLastPathComponent()
        // Files opened from the Dock while the panel is up must not start a second review.
        choosingDestination = true
        let response = panel.runModal()
        choosingDestination = false
        guard response == .OK, let destination = panel.url else { return nil }
        // NSSavePanel's OK result includes the user's Replace confirmation for an existing file.
        return (destination, FileManager.default.fileExists(atPath: destination.path))
    }
    private func startExport(_ request: ConfirmedExport, to destination: URL, overwrite overwriteApproved: Bool, plan: SongPlan?) {
        let source = request.source, accessed = request.accessed, credits = request.credits, orientation = request.orientation
        let timing = request.timing, cover = request.cover
        model.error = nil; model.output = nil; model.progress = 0; model.stage = "Checking destination"
        let model = model
        model.task = Task {
            defer { if accessed { source.stopAccessingSecurityScopedResource() }; model.task = nil }
            do {
                let work = Task.detached {
                    try await VideoExporter.export(source: source, destination: destination, profile: orientation.profile, credits: credits, cover: cover,
                        labelTiming: timing, overwrite: overwriteApproved, plan: plan) { update in
                        Task { @MainActor in model.progress = update.fraction; model.stage = update.stage }
                    }
                }
                try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                model.output = destination
            } catch is CancellationError { model.stage = "Cancelled" }
            catch {
                model.error = "Stage: \(model.stage)\n" + error.localizedDescription
                showingError = true
            }
        }
    }
}

/// A reviewed recording ready to export, with the choices made in the credits sheet.
struct ConfirmedExport {
    let source: URL
    let accessed: Bool
    let credits: SongCredits
    let orientation: VideoOrientation
    let timing: LabelTiming.Mode
    let cover: CoverArt?
}
