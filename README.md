# Bonk Board

A small iOS soundboard: round arcade buttons, each playing an m4a, mp3 or wav file.

- **Add sounds:** record with the microphone, or from Files (m4a, mp3, wav, aiff, caf), or straight from myinstants.com: search, browse what's popular, or paste a sound's link. Imported buttons keep the site's title and colour.
- **Countdown:** a ring around a playing button runs down as the sound plays.
- **Edit a button:** rename it, pick one of ten colours, and trim with start and end handles on a waveform. Trimming never changes the file, so Reset always works.
- **Arrange:** drag a button onto another to move it. Long-press for Edit, Move to Folder and Delete.
- **Folders:** chips across the top filter the board; All shows everything. A button is in one folder or none. Drag a button onto a chip, or use Move to Folder. Drag one chip onto another to reorder the folders. Long-press a chip to rename or delete it; deleting a folder keeps its buttons.
- **Backup:** pick a folder in iCloud Drive once; "Back Up Now" writes a dated folder there with the audio files and `library.json`. Restore replaces the board with a backup.

## Build

The Xcode project is generated, not checked in:

```
xcodegen generate
open BonkBoard.xcodeproj
```

Change `DEVELOPMENT_TEAM` in `project.yml` to your own team, then run on a device or simulator (iOS 17 or later).

`make` lists the test and release targets. The UI tests and `make store-shots` need a folder of short audio files to make sample buttons from: `make ui-test SEED_AUDIO=/path/to/sounds`.

## Layout

- `BonkBoard/Models/Sound.swift`: the button model and colour palette.
- `BonkBoard/Services/`: `SoundStore` (library on disk), `AudioPlayerService`, `Waveform`, `MyInstants` (page parser and downloader), `Backup`.
- `BonkBoard/Views/`: board, arcade button, editor, trim control, MyInstants browser, backup screen.
- `BonkBoardTests/`: parser and model tests, with trimmed copies of two myinstants.com pages as fixtures.

## iPhone Duo

Written to the three sizes the Duo's simulator reports: 466 x 678 closed, 951 x 669 open, 669 x 951 open and turned.

- The board is one adaptive grid, so it reflows from 3 or 4 buttons across on the cover display to 7 or 8 when open. Nothing is rebuilt when the phone opens, so a sound keeps playing and an open editor keeps its unsaved changes.
- The three sheets (editor, MyInstants, backup) call `keepsNavigationBar()`, because iOS 27 minimises a bar on a short display and their Save, Cancel and Done live there.
- There is no sideways scroller and no tab bar, so nothing runs under the cover display's trailing strip.
- Landscape is allowed on iPhone.

## Notes

- The MyInstants import reads the site's HTML, so it breaks if they change their markup. `MyInstantsParser` is the one place to fix.
- Backups use a folder you pick, not an iCloud container, so the app needs no iCloud entitlement.

## Privacy

Bonk Board collects nothing and has no server. See [the privacy policy](https://hollandcloud.github.io/bonkboard/privacy.html).

## Licence

MIT. See `LICENSE`.
