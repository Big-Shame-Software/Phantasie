# Architecture

The app is built from `Phantasie.xcodeproj` (generated from `project.yml`); `Package.swift` builds the same sources for the command-line tool and `swift test`. The shader and fonts are bundled as plain resources in both. The label (citation, rule, cover art, QR code) is rasterized once into one texture, so all of it follows the same On or Fade opacity.

1. `AudioAnalyzer` decodes 2,048-frame PCM chunks, computes RMS using vDSP, and hashes the decoded mono analytical copy. Memory grows with the envelope timeline, not raw audio duration. Mono/stereo inputs only in this prototype.
2. `MetalFrameRenderer` compiles the bundled shader and renders directly into IOSurface-backed Core Video buffers. Shader parameters are derived from frame time, interpolated energy, and seed.
3. `VideoExporter` submits one completed GPU frame at a time to AVFoundation's pixel-buffer receiver with immediate submission and cancellable backpressure retries. Encoder backpressure bounds frame accumulation. A frame that is not accepted is retried every 2 ms, with cancellation checks and a 30-second no-acceptance deadline. The initial implementation uses standard Metal command queues, not Metal 4-specific command submission.
4. The source soundtrack is independently encoded using Apple's AAC M4A preset. It receives no analytical normalization or effects. A passthrough composition combines it with encoded H.264 without reencoding the video.
5. Intermediate files live in a unique folder beside the chosen destination. Validation checks track presence, duration, nominal frame rate, and dimensions before publishing by move. Existing destinations require explicit overwrite authorization. The GUI passes this only after the save dialog accepts an existing destination; replacement occurs after validation, using FileManager.replaceItemAt. Failed or cancelled work leaves the existing destination intact. CLI exports still reject existing destinations. Cancellation is propagated from the UI's task to the worker; intermediate files are removed on exit.

## Deliberate prototype limits

- Swift 5 language mode under Swift 6.4; strict concurrency migration remains before broader job parallelism.
- PCM hashing is stable for the same decoded representation. It does not promise invariance across lossy transcodes or sample rates.
- Output validation currently inspects track metadata. Full decode, every-frame timestamp checks, codec/audio configuration inspection, and color verification remain required for release.
- Source AAC encoding uses an Apple preset; exact bitrate/sample-rate enforcement is pending. Multichannel audio is rejected rather than silently downmixed.
- GPU completion is synchronous per frame. Profile before adding bounded in-flight command buffers.
- Rendering progress reserves the final 15% for soundtrack conversion, mux, and validation. No time-remaining estimate yet.
- The app's live preview (see Live preview below) is not compared for colour against the exported file, and its picture can drift from the sound by a frame or two. The visual is intentionally simple to establish the native pipeline first.

## Music response revision

The original M0 used loudness only for glow strength; it did not provide convincing musical response. The current renderer uses independent bass (<250 Hz), mids (250–2,500 Hz), treble (>2,500 Hz), positive spectral flux, stereo width, and an integrated energy-dependent motion clock. A Hann-windowed 2,048-point vDSP DFT analyzes channel power independently so antiphase stereo retains energy. Spectral bands share one whole-song reference; quiet bands are not independently amplified to full strength. Attack/release smoothing restrains jitter.

Music Understanding now analyzes all six supported result types before rendering. Beat positions drive localized traveling accents, and interpolated vocal activity drives a distinct central filament. Structure boundaries now guide the ArtDirector. Other native results are inspectable using `swift run phantasie understand INPUT`; key, pace, native loudness, and bass/drum/other activity are not yet mapped to artwork. If the native analysis fails, export retains DSP response and logs the failure through OSLog. Cancellation calls the session's cancel method.

The macOS 27.2 SDK declares only vocal, drum, bass, and other instrument groups. This is activity estimation, not stem separation or identification of individual piano/guitar parts. HPSS and Sound Analysis have not been added.

## Song credits

`MetadataReader` reads embedded metadata through AVFoundation, including prepared container variants. It does not parse filenames or use file creation dates as release years. `SongCredits` trims and collapses whitespace, requires a title for labeled exports, and omits empty optional lines.

The GUI reviews credits before the destination panel. Security-scoped source access remains active through metadata reading and export and is released on cancel or completion. Metadata-read failure allows manual entry. CLI overrides use the same credits model.

`TitleTexture` rasterizes Core Text once at the output resolution. The shader composites the premultiplied title texture after the Rec.709 transfer function. Labels use 5% title-safe insets, bundled Ostrich Sans, and a localized translucent dark panel. No soundtrack or duration changes are introduced.

### Persistent identification and cover attribution

The visible label stays fully opaque for every valid frame. A single optional `originallyBy` value adds `Originally by [name]` as the last label row, separate from the performing artist and song title. Blank/whitespace-only input omits the row. This field is manual and is not inferred from source composer/copyright metadata.

Only ordinary reviewed artist/title/album/year metadata is written into the MP4. The prior composer, lyricist, and C-line controls and cover-specific metadata export have been removed. CLI parity uses `--originally-by`.

## Encoder wait recovery

A stalled export was sampled with an idle UI and idle media-worker threads, no reported error, and an unfinished picture.mp4. This is consistent with a suspended asynchronous receiver append; the sample does not establish the underlying AVFoundation cause. Frame submission now uses the receiver's `appendImmediately` method with cancellable retries instead of an unbounded async append suspension. Every accepted frame preserves its original presentation timestamp. A 30-second per-frame refusal becomes an explicit error and cancels the writer. GPU/autoreleased frame objects are drained after each rendered frame. Progress displays rendered media time as well as a percentage.

## Confirmed replacement

The engine's `overwrite` flag defaults to false. The GUI records whether the accepted save-panel destination exists and passes that authorization into export. Rendering and validation occur in the same-volume staging folder before the final replacement. Source/destination identity is checked using resolved paths and file resource identifiers, including hard links, so overwrite cannot destroy the input recording. Cancellation is checked immediately before committing the completed video. Destination checks report their own stage instead of appearing as an audio-analysis error.

## ArtDirector and visual-score version 1

`ArtDirector.plan` runs once after audio and native analysis. Native section starts/ends are preferred, with native segments used when sections are absent. Nonfinite, duplicate, out-of-range, and very short intervals are removed. The resulting intervals cover the recording without gaps. If native boundaries are unavailable, sustained spectral/energy novelty across adjacent four-second windows proposes changes; constant recordings are not split by an arbitrary timer.

Each section is sampled at 32 relative positions. Its fingerprint contains mean bass/mid/treble proportions, width, overall energy, and a normalized energy contour. A weighted distance threshold assigns an existing motif or a new motif. This is timbral/dynamic recurrence, not melodic recognition. Different musical phrases can still be grouped together, and altered repeats can fail to match. The similarity threshold needs evaluation on more recordings.

Seeded motif parameters control framing scale, rotation, ribbon spacing, curvature, related palette shifts, focal position, and fine detail. Repeated motif groups reuse their composition template while time and immediate audio features keep the animation evolving. Direction is a pure function of the completed score and frame time, so seeking/rendering in a different order produces the same intended state.

Transitions use smoothstep over a window centered on each boundary, capped at five seconds and kept short enough not to overlap neighboring transitions. A short opening establishes the composition without going black. The closing interval is the lesser of 12 seconds and 12% of the recording: ribbons contract/converge, detail decreases, and illumination remains at least 75% of its established level. Text is composited afterward and remains fully visible. No audio fades or extra video frames are introduced.

`phantasie direct INPUT` emits a Codable visual-score report for inspection. The report records algorithm version 1, boundary source, section times, motif groups, seeded parameters, and ending time. The GUI exposes no new creative controls.

## Orientation, shared label preview, and adaptive appearance

`VideoOrientation` defines 16:9 (3840 × 2160) and 9:16 (2160 × 3840) profiles plus proportional preview sizes. The selected orientation is stored with AppStorage and captured with the confirmed credits before export. Both 4K profiles use the same bitrate, timing, soundtrack, validation, and replacement behavior.

For portrait, the shader rotates its procedural coordinate field onto the long axis and normalizes by the shorter edge. Labels are composited afterward in output coordinates. Core Text sizing uses the shorter image edge; label positioning retains 5% frame insets.

`LabelArtwork.render` draws an RGBA bitmap and exposes its image and label bounds. `TitleTexture` uploads this same bitmap format to Metal. `LabelPreviewView` renders proportional preview images off the main actor after a 100 ms typing debounce, discards cancelled/stale results, and displays both the full frame and a cropped label detail. No song rendering is needed for the preview. Empty credits draw a completely transparent bitmap.

### Live preview

`SongPlan` (`SongPlan.swift`) holds the result of analysing a song: audio analysis, native analysis and the visual score. The preview and the export share it. `SongPlan.frame(at:labelTiming:hasLabel:)` is the single source of per-frame inputs, so both renderers get the same values for the same time. `VideoExporter.export(…, plan:)` takes an existing plan and skips analysis when given one.

`LivePreview` draws a plan with `MetalFrameRenderer.encode(into:commandBuffer:…)` at half the export's width and height (1920 × 1080, or 1080 × 1920 in portrait), with the label laid out for that size. At the same size and time it produces the same pixels as the export renderer; a unit test checks this, including mid-fade.

`LivePreviewView` is an `MTKView` with a fixed drawable size, so the layer scales the picture to the window. It is tagged Rec. 709, as the exported video is. On each display refresh it reads the audio player's current time and draws that frame. If the time hasn't changed, as when paused, it skips the redraw. The picture therefore follows the player's clock rather than a clock of its own.

`PreviewSession` (in `LivePreviewScreen.swift`) owns the preview: the temporary folder for the readable audio copy, the analysis, the player and the recording's security-scoped access. It keeps that access until the preview ends, or hands it on to the credits sheet (Edit Credits) or to the export. The temporary folder is removed when the preview closes or the app quits.

`VideoOrientation.profile(quality:)` still returns the 4K profile for `full` and, for `preview`, a 60 fps profile at the orientation's `previewWidth` × `previewHeight` (960 × 540 or 540 × 960). Only the CLI uses the preview profile, through `--preview`; the app has no quality choice.

`VideoExporter.averageBitRate(for:)` is 60 Mbps scaled by pixel count against 3840 × 2160, with a 4 Mbps minimum. The two 4K profiles stay at 60 Mbps; preview and smoke profiles get 4 Mbps. Previously the rate was 60 Mbps when the longest side was at least 3840, otherwise 4 Mbps.

The forced dark SwiftUI color scheme was removed. Native semantic colors and color-scheme-specific background/accent choices follow macOS appearance. This affects application chrome only, not output shaders or label contrast.
