<p align="center"><img src=".github/big-shame-logo.png" alt="Big Shame Software" width="360"></p>

# Phantasie: Turn a Song into a Video of Moving Light

<p><img src=".github/icon-512.png" alt="" width="96" align="right"></p>

*Filed under: Music and Audio Production*

Phantasie is a native macOS app that makes a 4K music video from one audio file, entirely on your Mac.

You have a song and the video site wants a picture to go with it. A single still picture was available, and the song had earned more than that. Phantasie listens to the recording and draws ribbons of light that respond to it. It's an early version, published as source only, so you'll need an Apple silicon Mac, macOS 27 and Xcode 27 to build it.

<p align="center"><img src=".github/screenshot-main.png" alt="The Phantasie window: a pixel cassette above Drop a song here and a Choose Audio File button" width="640"></p>

## What it does

- Analyses the recording on your Mac: loudness, frequency bands, stereo width, and Apple's Music Understanding beats, vocal activity and song sections.
- Draws seeded ribbons that react to those. Passages that sound alike get a related composition, and the final seconds settle.
- Exports 3840 × 2160 (**Landscape · 16:9**) or 2160 × 3840 (**Portrait · 9:16**) H.264 video at 60 fps with an AAC soundtrack.
- Offers a live **Preview** in the main window. It draws the artwork as the song plays, with the label, cover, QR code and the On or Fade timing, and writes no file. It has a play/pause button, a scrub bar and the elapsed and total time. Export from the preview reuses its analysis.
- Shows a citation lower left, as in `Beyonce. “Formation.” Lemonade. Parkwood Entertainment, 2015.`, set in Ostrich Sans (all capitals). An optional **Originally by** line sits under a rule. It reads what's embedded in the file, and you can edit it first.
- Draws album cover art beside the citation, from the file's embedded art or an image you choose.
- Draws a QR code for a web link, lower right, if you give it one.
- Keeps the label, cover and QR code up for the whole video (**On**) or shows them for 8 seconds and fades them over 2 (**Fade**). Your choice is remembered.
- Remembers artist names you've confirmed and offers them in a menu. **Forget All Artists** clears the list.
- Opens a song dropped on its window or Dock icon.
- In **Portrait · 9:16**, runs the label as one bar across the bottom, with the cover on the left and the QR code on the right.
- Previews the label before you export.
- Includes a command-line tool.

<p align="center"><img src=".github/screenshot-preview.png" alt="The live preview in the Phantasie window: ribbons of light with the sample credits label, cover art and a QR code, above play, scrub, Edit Credits, Close and Export buttons" width="640"></p>

## What it doesn't do yet

- It takes one recording at a time, mono or stereo. There is no batch export or Shortcuts support.
- The live preview follows the audio player's clock, read at each display refresh. The picture can trail the sound by a frame or two, and with Bluetooth headphones it can run ahead of what you hear.
- Colour in the live preview hasn't been compared with the exported file played in QuickTime. The preview is tagged Rec. 709, like the video.
- The label preview on the credits sheet is a still and doesn't show the fade. The live preview does.
- The QR code has been decoded from exported frames in software. It hasn't been scanned from a screen with a phone. With **Fade**, viewers have only the first few seconds to scan it.
- A citation longer than three lines is cut off with three periods. Characters Ostrich Sans lacks are drawn in a substitute font.
- The AAC soundtrack uses Apple's M4A preset. You can't choose its bitrate or sample rate.
- Output checks cover tracks, duration, frame rate and size. They don't decode every frame or check colour.
- Long recordings haven't been measured for memory use, and audio-to-picture sync hasn't been judged by ear and eye in a systematic way.
- Section matching compares sound balance and loudness shape. It doesn't recognise melodies, verses or choruses.
- Your audio file is never changed. If you choose an existing video and confirm **Replace**, that file is replaced after the new one passes its checks.
- During an export, Phantasie keeps temporary files in a hidden `.phantasie-…` folder next to the destination and removes it afterwards. A crash or forced quit can leave it behind; it's safe to delete when no export is running.

## Use

1. Click **Choose Audio File**, or drop a song on the window.
2. Check the credits. A song title is required.
3. Pick **Landscape · 16:9** or **Portrait · 9:16**.
4. Optionally add a cover with **Choose Image…**, or type a **QR code link**.
5. Under **Label**, pick **On** or **Fade**.
6. Optionally click **Preview** to watch it first. **Edit Credits** goes back to the sheet with your choices, **Close** ends the preview, and **Export…** carries on to step 8.
7. Otherwise click **Continue to Export…**.
8. Choose where to save the MP4. Cancelling the save dialog from a preview keeps the preview.
9. When it finishes, click **Play Video** or **Show in Finder**.

### Command line

```bash
swift run phantasie render song.wav video.mp4 --title "Song title" --artist "Artist"
```

- `render INPUT OUTPUT` also takes `--album`, `--label`, `--year`, `--originally-by`, `--cover IMAGE`, `--link URL`, `--fade`, `--portrait`, `--preview` (a 960 × 540 export, or 540 × 960 with `--portrait`) and `--smoke` (a small test export). Without an embedded title, `--title` is required. It won't overwrite an existing file.
- `analyze INPUT`, `understand INPUT` and `direct INPUT` print the analysis and the visual plan as JSON.
- `validate OUTPUT` checks an exported video.

## Requirements

- A Mac with Apple silicon
- macOS 27 or later
- Xcode 27 or later
- Optional: [XcodeGen](https://github.com/yonaskolb/XcodeGen), only if you change `project.yml`

## Build

Open `Phantasie.xcodeproj` in Xcode and run the **Phantasie** scheme, or from Terminal:

```bash
./Scripts/build-app.sh
```

```bash
open .build/Phantasie.app
```

To run the tests, which need GPU and media-encoder access:

```bash
swift test
```

The app is signed ad hoc, so no Apple developer account is needed. No prebuilt binaries are published.

## Versioning

Phantasie uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html). Changes are listed in [CHANGELOG.md](CHANGELOG.md).

## How to help

If an export fails, please open an issue on this repository. Click **Show Error Details**, then **Copy Error**, and paste it in with the audio format and your macOS version. The error includes the audio file's name, so edit that out if you'd rather not share it. We don't take pull requests, so an issue is the way in.

Giving money is optional and unlocks nothing. If you'd like to anyway, the Bitcoin address is under **Support** on the [Big Shame Software profile](https://github.com/Big-Shame-Software).

## Credits and thanks

- Beat, vocal and song-structure analysis come from Apple's Music Understanding framework. Rendering and encoding use Metal, AVFoundation, Accelerate and Core Text.
- No third-party code packages.
- The label font is [Ostrich Sans](https://github.com/theleagueof/ostrich-sans) by Tyler Finck, from The League of Moveable Type.
- Phantasie was created with ChatGPT (GPT-6.1 Sol Light) and Claude models. No Grok was used.

## Licence

N©! Big Shame Software 2026. Public domain, via [the Unlicense](LICENSE). The bundled Ostrich Sans font is the exception: it stays under the SIL Open Font License. See [THIRD-PARTY.md](THIRD-PARTY.md).

a Big Shame Software app
