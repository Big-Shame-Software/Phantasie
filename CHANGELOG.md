# Changelog

All notable changes to Phantasie are documented here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and Phantasie uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.2.0] - 2026-12-03

You can now watch the video before you make it, which in hindsight should have come before the part where you wait for it.

### Added
- A live preview. A **Preview** button on the credits sheet shows the artwork in the main window, drawn as the song plays, with the label, cover, QR code and On or Fade timing. It has play/pause, a scrub bar, **Edit Credits**, **Close** and **Export…**. No file is written.
- `phantasie render --preview`, a 960 × 540 export (540 × 960 with `--portrait`).

### Changed
- An export started from the preview reuses its analysis instead of analysing the song again.
- Video bitrate now scales with pixel count, with a 4 Mbps minimum. 4K exports are unchanged at 60 Mbps.

### Known issues
- The live preview's picture can trail the sound by a frame or two, and with Bluetooth headphones it can run ahead of what you hear.
- Colour in the live preview hasn't been compared with the exported file played in QuickTime.
- The live preview hasn't been tried with very long recordings.
- One recording at a time. No batch export or Shortcuts support.
- The QR code has not been scanned from a screen with a phone.
- AAC bitrate and sample rate can't be chosen.

## [0.1.0] - 2026-11-26

The first version we're willing to show anyone. It's early, and the list of known issues is there so you don't have to discover them yourself.

### Added
- 4K60 music-video export from one mono or stereo audio file, in landscape or portrait, with an AAC soundtrack.
- Ribbon artwork driven by loudness, frequency bands, stereo width, beats, vocal activity and song sections.
- A citation-style credit label in Ostrich Sans, with an editable review form, preview, and an optional "Originally by" line under a rule.
- In portrait videos, a full-width label bar along the bottom.
- Album cover art on the label, from the audio file or a chosen image.
- An optional QR code for a web link.
- A choice to keep the label on screen or fade it out.
- Remembered artist names.
- Opening a song by dropping it on the Dock icon or through Finder's Open With.
- An app icon with light, dark and tinted appearances.
- An Xcode project.
- A command-line tool for rendering, analysis and validation.

### Known issues
- One recording at a time. No batch export or Shortcuts support.
- The QR code has not been scanned from a screen with a phone.
- No artwork preview before export.
- AAC bitrate and sample rate can't be chosen.
- Output validation doesn't decode every frame or check colour.
- Long-recording memory use and audiovisual sync have not been systematically checked.
