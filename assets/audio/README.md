# Audio drop-in convention

`Audio` (`src/audio/audio_manager.gd`) automatically uses any correctly-named
file dropped into this folder — no code change required. A missing file is a
silent no-op (logged once to the console), so the game is fully playable with
zero audio assets.

## Expected files

| File | Used for |
|---|---|
| `ui.wav` | Generic UI tap (buttons, panel open/close) |
| `select.wav` | Selecting a piece |
| `move.wav` | A piece moving to an empty square |
| `capture.wav` | A capture (plays alongside the battle animation) |
| `check.wav` | Check delivered |
| `checkmate.wav` | Game over — checkmate |
| `music.ogg` (or `music.wav`) | Background music, looped automatically |

## Format notes

- **SFX**: short (< 1s ideally), mono, 16-bit PCM `.wav`. Keep them punchy —
  they play at small pool size (a handful of overlapping voices), not a full
  mixer.
- **Music**: `.ogg` (Vorbis) preferred for size; loops seamlessly regardless of
  authored loop points (`Audio` forces loop mode on load). Aim for a calm,
  ambient bed — this is a board game, not an action game.
- All volumes are controlled by the player via Settings (SFX/Music sliders);
  author your source files at a consistent, moderate peak level and let the
  in-app mixer handle the rest.

Drop a file in, relaunch (or re-import in the editor), and `Audio.play_move()`
etc. will use it automatically.
