# Verification — 2026-11-26

Xcode 27.2, Swift 6.4.2, macOS 27.2 SDK, Apple silicon. Run `swift test` outside any restrictive sandbox: a sandbox may report no Metal device.

44 tests pass with `swift test` and `xcodebuild test`.

## Covered by the automated tests

- Deterministic decoded-audio fingerprint, loudness response and frequency-band separation, including antiphase stereo.
- Cancellation leaves no completed output; encoder backpressure recovers, and a stall becomes an error.
- Existing destinations are refused unless replacement is confirmed; a failed or cancelled export keeps the old file; the source recording cannot be overwritten by path or hard link.
- A DASH/fragmented MP4 with an AAC extension is prepared without changing the source.
- Embedded credits round-trip, title requirement, citation punctuation, label layout, On and Fade timing, cover art, QR decoding from the label bitmap, remembered artists.
- Art direction: motif recall, continuous transitions, interval coverage, ending behavior.
- Landscape and portrait 4K60 exports of a one-second fixture decode all sixty frames at exact presentation times.

## Checked by hand on this build

- A 4K export with cover art, citation, rule and QR code: the code decoded from frames at 2 and 9 seconds and was gone near the end with Fade on.
- Portrait 4K exports with the full-width bar, with and without cover and QR code: frames inspected, and the code decoded.
- Opening a file on a cold start, and the credits sheet layout.
- The "one recording at a time" alert window appears for a second file; its text was not seen.

## Checked by hand on earlier builds

- A full-length 4K60 export of a recording of about 156 seconds, and a development-resolution export of one of about 266 seconds, both passed output validation.
- Native Music Understanding returned all six result types for a synthesized 12-second 120 BPM recording (estimate 120.14 BPM, 24 beats). This shows the API works, not that it is accurate on real music.
- Rendered section stills, label images and a decoded portrait frame were inspected.

## Not yet verified

- Long-recording memory behavior and sustained performance.
- Perceptual audiovisual sync, visual color conversion and artistic quality over complete recordings.
- The input-format and codec matrix, and exact AAC settings.
- Real vocal detection accuracy and the motif similarity threshold.
- Interface: field entry, dark mode, remembered-artist menus, dropping a cover, the quit-during-export prompt, and dropping a file while the window is closed.
- Scanning the QR code with a phone.
