# Frak! (macOS Native Edition) — v1.6

A standalone, native macOS recreation of the 1984 BBC Micro / Aardvark Software classic **Frak!**, built in Swift with **AppKit**, **Metal**, **AVAudioEngine**, **GameController**, and **CoreHaptics** — with zero external dependencies.

**Frak!** stays true to the original 1984 BBC Micro disk layouts across all three scrolling stages (**Prehistoric**, **Jungle**, and **City**), featuring **Trogg** and his yo-yo, furry **Scrubblies**, perched **Poglets**, bug-eyed **Hooters**, the iconic `"FRAK!"` comic speech bubble, and the classic *Hornpipe* title tune. It is played in a fixed 4:3 picture over a strip of twelve red BBC function keys, in sharp **Hi-Res** (3D animated-film style characters, studio-lit platforms and parallax skies, in an `rgba16Float` linear HDR Metal pipeline) or as the pixel-exact 1984 **BBC Micro** Mode 1 picture.

## Gallery

| Title page (Hi-Res) | Title page (BBC Micro) | Stage 1 — Prehistoric |
|---|---|---|
| ![Title page (Hi-Res)](docs/00_title.png) | ![BBC Micro title page](docs/01_title_micro.png) | ![Stage 1 — Prehistoric](docs/02_level1_frak.png) |

| Stage 2 — Jungle | Stage 2 — Jungle (BBC Micro) | Stage 3 — City: FRAK! |
|---|---|---|
| ![Stage 2 — Jungle](docs/03_level2_ropes.png) | ![Stage 2 — Jungle on the BBC Micro](docs/11_micro.png) | ![Stage 3 — City, a Hooter gets Trogg](docs/04_level3_chains.png) |

| Lights out | Loop 2: upside down | Paused |
|---|---|---|
| ![Lights out](docs/06_lights_out.png) | ![Loop 2: upside down](docs/07_upside_down.png) | ![Paused](docs/12_pause.png) |

| High scores (F5) | Controls (F6) | Cast & points (F7) |
|---|---|---|
| ![High scores page](docs/08_high_scores.png) | ![Controls page](docs/09_controls.png) | ![Cast and points page](docs/10_cast.png) |

## Downloads

| Release | What | Files |
|---|---|---|
| **v1.6** | Controller pause button fixed (this code) | `Frak-v1.6-macOS-arm64.dmg`, `Frak-v1.6-macOS-arm64.zip` |
| **v1.5** | Clearer title page and a clean start | `Frak-v1.5-macOS-arm64.dmg`, `Frak-v1.5-macOS-arm64.zip` |
| **v1.4** | Remembered display | `Frak-v1.4-macOS-arm64.dmg`, `Frak-v1.4-macOS-arm64.zip` |
| **v1.3** | Hand-over-hand climbing | `Frak-v1.3-macOS-arm64.dmg`, `Frak-v1.3-macOS-arm64.zip` |
| **v1.2** | The BBC frame and function-key strip | `Frak-v1.2-macOS-arm64.dmg`, `Frak-v1.2-macOS-arm64.zip` |
| **v1.1** | Earlier release | `Frak-v1.1-macOS-arm64.dmg`, `Frak-v1.1-macOS-arm64.zip` |
| **v1.0** | First release | `Frak-v1.0-macOS-arm64.dmg`, `Frak-v1.0-macOS-arm64.zip` |

All are on the [Releases](../../releases) page. The app is ad hoc signed, not notarised: the first time, right-click **Frak.app** and choose **Open** (or allow it in **System Settings › Privacy & Security**).

## What's New in v1.6

- **The controller's pause button works**: with JOYSTICK chosen on `F8`, pressing Options (or Menu) paused the game and resumed it at once, so it seemed to do nothing. Now it pauses, and a second press resumes.

## What Was New in v1.5

- **A clearer Hi-Res title page**: the game behind the lettering is darker and a little out of focus.
- **A clean start**: the key or button that starts a game is no longer also taken as your first move or shot in it.

## What Was New in v1.4

- **The game remembers your display**: it now starts in the BBC Micro picture the first time (it always started in Hi-Res), then in whichever you last chose with `F12`.

The game is unchanged.

## What Was New in v1.3

- **Trogg climbs properly**: in the Hi-Res picture he goes hand over hand, with each hand and foot staying on its rung,
  rope or chain link as he rises past it, and he takes hold of the ledge at the top and pushes himself up. There are
  24 frames each for ladders, for ropes and chains, and for the ledge, in place of the 4 used before.
- **Even rungs and links**: the Hi-Res ladder rungs and chain links are now evenly spaced. The levels, the climbing speed
  and the BBC Micro picture are unchanged.

![Trogg climbing a ladder, hand over hand](docs/05_climb.png)

## What Was New in v1.2

- **The BBC frame**: a fixed 4:3 picture (1024 × 768) over a strip of twelve red BBC function keys. The window is
  1024 × 832 and keeps its shape when resized, with black bars round it. The side panels and the in-game menus have gone.
- **Score line and status band**: SCORE, HIGH and STAGE along the top of the picture; the spare Troggs along the bottom
  left, and the LIGHT timer and the KEYS collected along the bottom right. With the side panels gone, you see more of
  each stage.
- **Function keys**: **F1** Play / Resume, **F2** Pause, **F3** Sound, **F4** Music (new: the tunes on or off, sound
  effects stay), **F5** High scores, **F6** Controls, **F7** Cast & points, **F8** Control, **F10** Full screen,
  **F11** Title, **F12** Hi-Res on/off. Keys that can't be used are dimmed; a key that is on is blue. Click them on the
  strip or press them on the keyboard.
- **F8 chooses the control: KEYS or JOYSTICK**. Keyboard only to start with; the choice is remembered. Change it on
  the title page or when paused. A controller only plays when chosen; there is no mouse control.
- **The pointer always stays visible**, and a click never starts a game: Space, Return or F1 do.
- **A new title page** (logo, PRESS SPACE OR F1 TO PLAY, the top three scores, on dark panels), and three pages from it:
  **High scores** on F5 (the whole table and the secret phrase for your last score), **Controls** on F6 and **Cast &
  points** on F7. A plain **PAUSED** screen.
- **A period BBC Micro title**: in the BBC Micro picture the title page has a blocky FRAK! built from 8 × 8 character
  cells in MODE 2 colours, with its text in the BBC font.
- **Two pictures, not three**: the Arcade CRT mode has gone; F12 switches between Hi-Res and the BBC Micro picture.
- **Better walking and climbing**: Trogg's walk and climb animations now follow the distance he moves, so his legs
  match his speed and his climbing grips are timed to the rungs and links.
- **F11 during a game** goes back to the title page, by way of the initials if the score makes the table.
- **Smaller screenshots** in this README and the user guide.

## Key Features

### Classic Gameplay & 3-Level Looping

- **Exact 1984 Disk Levels & Authentic Movement**:
  - Authentic platform, ladder, rope, chain, enemy, pickup, and spawn coordinates decoded directly from `Disc006-Frak.ssd`.
  - Smooth ladder/rope/chain auto-top-out, direct-Up upper-ladder climbing, clean ladder descent without bottom glitches, safe cliffside respawn positioning, diagonal slide-off ledge falls, and velocity-aligned diving daggers.
  - Walk and climb animations driven by the ground covered, zero-drift analog controller thumbstick snap-stop, and 120Hz latched Square-button / quick-tap yo-yo throwing.
- **Horizontal Hold-to-Extend Yo-Yo**:
  - Tap **Space / X / Shift** (or the controller's fire button) for a crisp quick-flick throw, or hold to extend Trogg's yo-yo up to `260` units; release early to snap it back.
  - Destroys towering **Scrubblies** (`150` pts), **Poglets** (`200` pts), and **Hooters** (`250` pts), and swats rising **Balloons** (`100` pts) & diagonally-diving **Daggers** (`125` pts) while the lights are on.
- **Light Timer & Darkness Mechanic**:
  - Each stage starts with up to a `2:00` countdown on the LIGHT bar. When time runs out, **Lights Out!** plunges the stage into darkness except for Trogg's lantern halo and the glowing Keys and Bulbs — and the yo-yo can no longer swat Balloons or Daggers. Collect **Light Bulbs** (`+32s`) to restore daylight.
- **Classic 3-Level Looping Twists**:
  - **Level 1 (`PREHISTORIC`)**: Cyan skies, sandstone & magenta turf sky-island pods, wooden cross-rung ladders spelling **`F R A K !`**, and giant Scrubblies.
  - **Level 2 (`JUNGLE`)**: Tropical skies, sculpted magenta tree logs, braided golden ropes, and Poglets.
  - **Level 3 (`CITY`)**: Sunset skyline, metallic X-truss girders, alternating magenta/gold chains, and Hooters.
  - Collecting all the **Keys** clears the stage (`remaining light × 20` bonus). Clearing Stage 3 loops back through Levels 1–3 with escalating BBC Micro display twists: **Upside Down** → **Monochrome** → **Strobe Flash** → **Inverted Strobe**.
- **Top-8 High Scores & Secret Score Phrases**:
  - Persistent Top-8 high-score table (`~/Library/Application Support/Frak/highscores.json`) with 3-initial entry and a deterministic 6-word absurd secret score phrase, shown on the initials, game-over and F5 pages.
  - Extra life awarded every `10,000` points (up to 5 lives).

### The Screen & Two Pictures (`F12`)

- **The BBC Frame**: the game is played in a fixed 4:3 picture (1024 × 768) over a strip of twelve red BBC function keys, with the score line (SCORE, HIGH, STAGE) along the top, the spare Troggs bottom left, and the LIGHT timer and KEYS bottom right.
- **Hi-Res**: 3D animated-film CGI Trogg (8-frame left/right walk cycles, throw, and a 24-frame climb that grips each rung, rope or chain link and pushes up over the ledge), 3D Scrubblies, Poglets, Hooters, pickups, and 3D sculpted platforms/climbables over HDR parallax skies with subtle bloom.
- **BBC Micro**: Authentic 1984 pixel-exact BBC Micro Mode 1 sprites decoded directly from the original Acornsoft sprite bank with nearest-neighbor sampling, BBC cyan sky, the BBC font, and a blocky MODE 2 title on the title page.

## Controls

The game starts with the keyboard only. `F8` (on the title page or when paused) chooses **KEYS** or **JOYSTICK**; the choice is remembered between runs, and a controller only plays when chosen. The keyboard always works. `Space`, `Return` or `F1` start a game; a click never does.

- **Keyboard**:
  - **Move / Climb**: `Arrow Keys` or `WASD`
  - **Jump**: `Z`, or `Up` / `W` when not on a ladder
  - **Yo-Yo (Hold to Extend)**: `Space`, `X`, or `Shift`
  - **Pause**: `F2`, `Esc` or `P`
  - Also: `M` sound on/off, `G` Hi-Res / BBC Micro picture, `F` full screen
- **PS5 DualSense / DualShock 4 & Xbox Wireless** (`F8` JOYSTICK):
  - **Move / Climb**: Left Stick or D-Pad
  - **Jump**: Cross (PS) / A (Xbox)
  - **Yo-Yo (Hold to Extend)**: Square / Circle / R1 / R2 (PS) / X / B / RB / RT (Xbox)
  - **Pause**: Options / Menu
  - Includes CoreHaptics rumble and stage/lights-out/death reactive DualSense light bar illumination.

### Function Keys

| Key | What | Key | What |
|---|---|---|---|
| `F1` | Play (Resume when paused) | `F7` | Cast & points page (title page) |
| `F2` | Pause | `F8` | Control: KEYS / JOYSTICK (title page or paused) |
| `F3` | Sound on/off | `F9` | Not used |
| `F4` | Music on/off | `F10` | Full screen |
| `F5` | High scores page (title page) | `F11` | Back to the title page |
| `F6` | Controls page (title page) | `F12` | Hi-Res on/off (off is the BBC Micro picture) |

Press the key on the keyboard or click it on the strip. Keys that can't be used are dimmed; a key that is on is blue.

## User Guide

The illustrated user guide, `Frak_UserGuide.pdf`, is packed beside the app in the release downloads.

It is built from `docs/guide/Frak_UserGuide.md` by `python3 docs/guide/build_guide.py` (it needs `wordcraft-cli`, and Swift to check the page layout). Edit the Markdown, not the PDF: the PDF is not kept in the repository, and `./package_release.sh` rebuilds it.

## Building & Testing

Everything builds outside iCloud Drive, in `~/Developer/Builds/Frak` (`FRAK_BUILD_DIR` to change it).

```zsh
./bundle_app.sh
open ~/Developer/Builds/Frak/Frak.app
```

```zsh
./run_tests.sh
```

Make release packages (DMG, zip, checksums in `~/Developer/Builds/Frak/dist/`):

```zsh
./package_release.sh 1.6
```

Render the screenshots (`--snapshot`) and the app icon:

```zsh
~/Developer/Builds/Frak/Frak.app/Contents/MacOS/FrakApp --snapshot ~/Developer/Builds/Frak/snapshots -controlMode keys
~/Developer/Builds/Frak/Frak.app/Contents/MacOS/FrakApp --icon assets/AppIcon.png
```

### In a browser

`Web` builds the same game for a web browser, from the same source: see [Web/README.md](Web/README.md). It is not part of the
Mac downloads, and the Mac app doesn't need it.

## Project Structure

| Path | What |
|---|---|
| `Sources/FrakCore/` | The game: engine (`FrakEngine.swift`), the levels decoded from the original disc (`LevelData.swift`), high scores |
| `Sources/FrakApp/` | The Mac app: Metal renderer and shaders (`Renderer.swift`, `Shaders.swift`), art and sprite atlas, screens and effects, audio, input, app icon and `--snapshot`, the original sprite bank (`SpriteBankData.swift`), the BBC frame and function-key strip (`BBCFrame.swift`) and the BBC Micro block title (`BBCTitle.swift`) |
| `Tests/FrakCoreTests/` | The tests |
| `reference/` | The original disc image (`Disc006-Frak.ssd`), its decoded files and the scripts that decode it |
| `assets/` | The app icon |
| `docs/` | The gallery pictures, and `guide/` (the user guide's source) |
| `Web/` | The browser version: its own shaders and settings; the rest is shared, in BBCGameKit |
| `bundle_app.sh`, `run_tests.sh`, `package_release.sh` | Build the app, run the tests, make the release downloads |
