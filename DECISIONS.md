# Decisions

Decisions that matter later, newest last. Entries are never rewritten; a changed decision gets a new entry.

## D-0001 — Preview export at 960 × 540
Date: 2026-12-02
Status: Implemented
Approval: User-approved
Made by: user (size), lead (reusing the label preview size)

**Decision** The preview quality exports 960 × 540 (landscape) or 540 × 960 (portrait), H.264 at 60 fps, with the AAC soundtrack. It reuses `previewWidth` and `previewHeight`, the size the label preview in the credits sheet is drawn at.
**Why** A much faster check of the artwork, soundtrack and label layout than a 4K export.
**Alternatives** 1920 × 1080, a quarter of the 4K pixels (recommended by the lead, not chosen). 30 fps (not considered necessary).
**Consequences** One measurement, a 30-second generated test tone on an M4 Pro Mac mini with a CLI release build: preview 13.3 s, full 32.7 s, about 2.5 times faster. Audio analysis and the soundtrack encode take the same time at either quality, so short songs gain less. Output file 15 MB against 167 MB. In a side-by-side frame the preview's QR code is about 20% smaller than the 4K frame's scaled down, likely because QR modules snap to whole pixels.
**Verified** Unit tests pass (48 of 48 at the time): preview profile sizes, a 1-second preview export validated at 960 × 540, and a QR decode in software at 960 × 540 and 540 × 960. The timings above are a single run. The preview QR code has not been scanned with a phone.

## D-0002 — Quality choice is not remembered between songs
Date: 2026-12-02
Status: Superseded by D-0005
Approval: User-approved (works, 2026-12-02)
Made by: lead

**Decision** The Quality picker is not stored. Every new song starts at Full · 4K.
**Why** So a final export can't silently come out at 540p.
**Alternatives** AppStorage, as orientation and label timing use.
**Consequences** Anyone who always wants previews picks Preview each time.
**Verified** The code compiles and was reviewed. The owner checked the preview export in the app on 2026-12-02 and it works.

## D-0003 — Video bitrate proportional to pixel count with a 4 Mbps floor
Date: 2026-12-02
Status: Implemented
Approval: User-approved (works, 2026-12-02)
Made by: lead; implemented by implementation-engineer (Haiku)

**Decision** `VideoExporter.averageBitRate(for:)` returns 60 Mbps scaled by pixel count against 3840 × 2160, with a 4 Mbps minimum.
**Why** The old rule gave 4 Mbps to anything under 3840 on its longest side, which doesn't scale to other sizes.
**Alternatives** The old rule: 60 Mbps if the longest side is at least 3840, otherwise 4 Mbps.
**Consequences** No current profile changes rate: 4K stays at 60 Mbps in both orientations, and smoke and preview profiles get 4 Mbps. A future 1080p profile would get 15 Mbps.
**Verified** A unit test covers the rule (48 of 48 tests pass). The 1-second preview export was validated. Output at the new rates was not otherwise inspected. The owner checked the preview export in the app on 2026-12-02 and it works.

## D-0004 — Preview suggests " (Preview)" in the file name and says "Preview video created"
Date: 2026-12-02
Status: Superseded by D-0005
Approval: User-approved (works, 2026-12-02)
Made by: lead

**Decision** A preview's suggested file name ends in " (Preview).mp4", and the finished window says "Preview video created".
**Why** So a preview is not mistaken for the final video.
**Alternatives** None recorded.
**Consequences** The name is only a suggestion; the user can change it in the save panel.
**Verified** The code compiles and was reviewed. The owner checked the preview export in the app on 2026-12-02 and it works.

## D-0005 — Live preview in the app replaces the app's preview export
Date: 2026-12-02
Status: Implemented
Approval: User-approved (the owner asked for a better preview experience and chose live preview over render-then-play; works, 2026-12-02)
Made by: user (choice), lead (design)

**Decision** The credits sheet has a **Preview** button beside **Continue to Export…**. It shows the artwork in the main window, drawn live as the song plays, with the label, cover, QR code and On or Fade timing. No file is written. The Quality picker is removed from the app. The 540p export remains only in the CLI, as `--preview`.
**Why** Having to export a video in order to preview it made no sense to the owner.
**Alternatives** Render a 540p temporary file and play it when done (a wait for the whole song, and no scrubbing while it renders). The previous Quality picker with a save step and an in-app player (rejected by the owner).
**Consequences** The Quality picker, the " (Preview)" file naming and the saved-preview player screen are gone, which is why D-0002 and D-0004 are superseded. D-0001's 960 × 540 size now applies to the CLI only. D-0003 (bitrate) is unchanged. Known limits: the picture follows the audio player's clock read at each display refresh, so it can trail the sound by a frame or two, and with Bluetooth headphones it can run ahead of what you hear. Colour on screen hasn't been compared with the exported file played in QuickTime. Closing the window pauses the preview, and opening another song replaces it.
**Verified** The owner used the live preview in the app and confirmed it works on 2026-12-02. Not separately checked on screen: portrait, the Edit Credits round trip, Export from the preview, and 43-minute songs. 51 unit tests pass. GPU time per preview frame on an M4 Pro Mac mini: median 0.32 ms, maximum about 1.7 ms (one measurement, 300 frames).

## D-0006 — Analysis shared between preview and export (SongPlan)
Date: 2026-12-02
Status: Implemented
Approval: User-approved (works, 2026-12-02)
Made by: lead

**Decision** `SongPlan` holds the analysis of a song (audio analysis, native analysis, visual score). The preview and the export both use it, and `SongPlan.frame` is the single source of per-frame inputs. `VideoExporter.export(…, plan:)` takes an existing plan.
**Why** The preview and the export draw the same pixels, and an export started from the preview doesn't analyse the song again.
**Alternatives** None recorded.
**Consequences** The preview holds the analysis in memory for as long as it is open.
**Verified** A unit test compares preview and export pixels at the same size and time, including mid-fade. Another checks that an export given an existing plan doesn't analyse again and passes validation. A third checks label opacity per frame.

## D-0007 — Preview draws at half the export size and the window scales it
Date: 2026-12-02
Status: Implemented
Approval: User-approved (works, 2026-12-02)
Made by: lead

**Decision** `LivePreview` draws at 1920 × 1080 (1080 × 1920 in portrait), half the export's width and height, with the label laid out for that size. The Metal view's layer scales the picture to the window.
**Why** The label is laid out in the same proportions as in the export, and the cost per frame is fixed whatever the window or full-screen size.
**Alternatives** Draw at the view's size. The label would be laid out again on every resize, and a 5K full-screen window would cost more than a 4K export frame.
**Consequences** The picture is scaled in the view, so it is not a pixel-exact view of the export at any window size other than 1920 × 1080.
**Verified** GPU time per frame is median 0.32 ms, maximum about 1.7 ms (one measurement, 300 frames, M4 Pro Mac mini). The owner checked the preview in the app and it works.
