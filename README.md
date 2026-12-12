# AZ Creator Cam

**A Zeus mod for Eaglercraft** 26.3 (and 26.2) by Azrael. Filming tools for YouTube clips:
a REC dot and timer, 3-2-1 countdown, clean mode, letterbox bars, thirds grid, title cards,
info overlays, smooth look, FOV / hold-to-zoom and PNG snapshots.

## Install

1. Open <https://eaglercraft.com/play?version=26.3> and click **Launch Game**.
2. Download `AZ-Creator-Cam-1.0.0.zip` from the [latest release](https://github.com/glamrockf44-debug/az-creator-cam/releases/latest).
3. Drag the zip onto the game window, or use **Mods > Import mod > Choose a .zip or .lua file...**, then click **Install**.
4. Join a world and press **K** (or type `/cam`).

## Keys

| Key | Chromebook | What it does |
| --- | --- | --- |
| K | K | Open the Creator Cam menu |
| F8 | Search + 8 | Start / stop REC (with countdown) |
| F9 | Search + 9 | Clean mode (hides the HUD) |
| F7 | Search + 7 | Smooth look |
| F6 | Search + 6 | Snapshot (PNG to Downloads) |
| Hold Z | Hold Z | Zoom |

Keys can be changed in **Mods > AZ Creator Cam > Settings**. On touch screens, open the pause menu:
it has **Start REC**, **Creator Cam** and **Clean** buttons.

## Menu tabs

| Tab | What it does |
| --- | --- |
| Record | Start/stop REC, countdown, beeps, blinking dot, camera corners, snapshot and its size, pause-menu buttons |
| Look | Clean mode, letterbox bars and ratio, thirds grid, title card text, subtitle, time, color and band |
| Info | FPS, coordinates, clock and WASD keystrokes |
| Camera | Smooth look, slow pan, FOV slider, zoom FOV, reset FOV |
| Help | Keys and how to record video |

Chat: `/cam`, `/cam rec [on|off|now]`, `/cam clean`, `/cam bars`, `/cam grid`, `/cam title <text>`, `/cam sub <text>`,
`/cam countdown`, `/cam shot`, `/cam fov <n>`, `/cam smooth`, `/cam pan [speed]`, `/cam info`, `/cam status`.

## Recording video

Mods can't record video; the REC overlay is only the look. On a Chromebook press
**Ctrl + Shift + Show windows**, pick **Screen record**, start, and press F8 in the game.
Stop with the red button on the shelf. The video lands in Downloads.

## Not possible from a mod

- Recording video (use the screen recorder).
- Switching to third person (press F5) or hiding your hand (press F1).

## Files

```
src/metadata.json    mod info (id az-creator-cam, permission gl)
src/main.lua         overlays, menu, keys, pause-menu buttons, /cam command
src/lib/capture.lua  reads the screen for snapshots (WebGL)
src/lib/png.lua      PNG encoder for snapshots
src/icon.png         mod icon
INSTALL.txt          the install guide that ships in the zip
```

Build: `cd src && zip -r ../dist/AZ-Creator-Cam-1.0.0.zip metadata.json main.lua lib icon.png && cd .. && zip -j dist/AZ-Creator-Cam-1.0.0.zip INSTALL.txt`

Original code and art. No game assets are included. Not affiliated with Mojang or Microsoft.

## License

MIT, see [LICENSE](LICENSE).
