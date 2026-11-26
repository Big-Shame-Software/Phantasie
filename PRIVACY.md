# Phantasie privacy

Phantasie contains no networking code, analytics or accounts. The app and command-line tool send nothing to Big Shame Software or anyone else. Analysis uses Apple's frameworks.

## What it reads

- The audio file you choose, drop or open, including its embedded credits and cover art.
- A cover image, if you choose or drop one.

Your audio file is never changed.

## What it writes

- The video, where you choose to save it. The artist, title, album and year you confirm are written into its metadata. The label, cover art and QR code are drawn into the picture, so anyone you give the video to can see them.
- Temporary files, in your Mac's temporary folder and in a hidden `.phantasie-…` folder beside the destination. They are removed afterwards. A crash or forced quit can leave them behind.

## What it remembers

Stored in the app's preferences on your Mac:

- Your last video format and **On** or **Fade** choice.
- Up to 50 artist names you have confirmed. **Forget All Artists** clears them.

If something fails, a diagnostic message may be written to your Mac's system log.

## Links

Phantasie turns a link you type into a QR code. It doesn't open or check the link.
