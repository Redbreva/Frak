---
title: Frak!
subtitle: macOS Native Edition, version 1.2
cover: ../11_micro.png
cover_alt: The Jungle stage in the BBC Micro picture
palette: 6A1B5E AD3A9A F8E3F4
---
A native macOS recreation of Aardvark Software’s 1984 BBC Micro platform game Frak!, built in Swift with AppKit, Metal, AVFoundation, GameController and CoreHaptics — zero external dependencies.

You guide Trogg and his yo-yo across three scrolling stages, Prehistoric, Jungle and City, past Scrubblies, Poglets and Hooters, collecting the keys before the lights go out. The game is played in a fixed 4:3 picture over a strip of twelve red BBC Micro function keys, as the pixel-exact **BBC Micro** Mode 1 picture or in sharp **Hi-Res**.

# Gallery

| ![Title page (Hi-Res)](../00_title.png) | ![BBC Micro title page](../01_title_micro.png) |
|---|---|
| ![Stage 1 — Prehistoric](../02_level1_frak.png) | ![Stage 2 — Jungle](../03_level2_ropes.png) |
| ![Stage 3 — City: a Hooter gets Trogg (FRAK!)](../04_level3_chains.png) | ![Lights out](../06_lights_out.png) |
| ![Loop 2: upside down](../07_upside_down.png) | ![Stage 2 — Jungle on the BBC Micro](../11_micro.png) |

# The screen

The game fills a fixed 4:3 picture (1024 × 768) with a strip of twelve red BBC function keys under it. The window is 1024 × 832 and keeps its shape when you resize it or go full screen, with black bars round it. There are no side panels, so you see more of each stage.

- **The score line** runs along the top of the picture: **SCORE**, **HIGH** and **STAGE** (with the stage's name: PREHISTORIC, JUNGLE or CITY).
- **Spare Troggs** sit along the bottom left. The **LIGHT** bar and its countdown, and the **KEYS** still to collect, are on the bottom right; on the later loops the twist (UPSIDE DOWN, MONOCHROME and so on) is shown in the middle.
- **The function-key strip** shows what each key does now. Press the key on the keyboard or click it on the strip. A key that can't be used is dimmed; a key that is on (the page you are looking at, PLAYING, PAUSE, HI-RES) is blue.
- **The mouse pointer** always stays visible, and a click never starts a game.

# The title page

The title page shows the first stage with the FRAK! logo, **PRESS SPACE OR F1 TO PLAY** and the top three scores, on dark panels. Press **Space**, **Return** or **F1** to play. **F5** shows the whole high-score table with the secret phrase, **F6** the controls and **F7** the cast and what everything is worth; press the key again or **Esc** to close the page.

In the BBC Micro picture the title is a period one: a blocky FRAK! built from 8 × 8 character cells in MODE 2 colours, with the page's text in the BBC font.

| ![High scores page (F5)](../08_high_scores.png) | ![Cast & points page (F7)](../10_cast.png) |
|---|---|

# Pausing

**F2**, **Esc** or **P** pauses the game and shows a plain **PAUSED** screen. **F2**, **Esc** or **F1** (RESUME) carries on; **F11** goes back to the title page. You can change the control with **F8** while paused. The game also pauses when you switch to another app.

![Paused](../12_pause.png)

\pagebreak

# Classic Gameplay & 3-Level Looping
- **Exact 1984 Disk Levels & Authentic Movement**:
  - Authentic platform, ladder, rope, chain, enemy, pickup, and spawn coordinates decoded directly from Disc006-Frak.ssd.
  - Smooth ladder/rope/chain auto-top-out, direct-Up upper-ladder climbing, clean ladder descent without bottom glitches, safe cliffside respawn positioning, diagonal slide-off ledge falls, and velocity-aligned diving daggers.
  - Trogg's walk and climb follow the distance he moves: his legs match his speed, and his climbing grips are timed to the rungs and links.
- **Horizontal Hold-to-Extend Yo-Yo**:
  - Tap **Space / X / Shift** (or the controller's fire button) for a crisp quick-flick throw, or hold to extend Trogg's yo-yo up to 260 units; release early to snap it back.
  - Destroys towering **Scrubblies** (150 pts), **Poglets** (200 pts), and **Hooters** (250 pts), and swats rising **Balloons** (100 pts) & diagonally-diving **Daggers** (125 pts) while the lights are on.
- **Light Timer & Darkness Mechanic**:
  - Each stage starts with up to a 2:00 countdown on the LIGHT bar. When time runs out, **Lights Out!** plunges the stage into darkness except for Trogg's lantern halo and the glowing Keys and Bulbs — and the yo-yo can no longer swat Balloons or Daggers. Collect **Light Bulbs** (+32s) to restore daylight.
- **Classic 3-Level Looping Twists**:
  - **Level 1 (PREHISTORIC)**: Cyan skies, sandstone & magenta turf sky-island pods, wooden cross-rung ladders spelling **F R A K !**, and giant Scrubblies.
  - **Level 2 (JUNGLE)**: Tropical skies, sculpted magenta tree logs, braided golden ropes, and Poglets.
  - **Level 3 (CITY)**: Sunset skyline, metallic X-truss girders, alternating magenta/gold chains, and Hooters.
  - Collecting all the **Keys** clears the stage (remaining light × 20 bonus). Clearing Stage 3 loops back through Levels 1–3 with escalating BBC Micro display twists: **Upside Down** → **Monochrome** → **Strobe Flash** → **Inverted Strobe**.
- **Top-8 High Scores & Secret Score Phrases**:
  - Persistent Top-8 high-score table (`~/Library/Application Support/Frak/highscores.json`) with 3-initial entry and a deterministic 6-word absurd secret score phrase, shown when you enter your initials, at game over and on the F5 page.
  - Extra life awarded every 10,000 points (up to 5 lives).
  - **F11** during a game goes back to the title page, by way of the initials if the score makes the table.

![A new high score, with its secret phrase](../13_initials.png)

# Two pictures (F12)
- **Hi-Res**: 3D animated-film CGI Trogg (8-frame left/right walk cycles, throw and rear climb), 3D Scrubblies, Poglets, Hooters, pickups, and 3D sculpted platforms/climbables over HDR parallax skies with subtle bloom.
- **BBC Micro**: Authentic 1984 pixel-exact BBC Micro Mode 1 sprites decoded directly from the original Acornsoft sprite bank with nearest-neighbor sampling, BBC cyan sky, the BBC font, and a blocky MODE 2 title on the title page.

**F12** (or **G**) switches between them at any time.

# Controls

The game starts with the keyboard only. **F8** (on the title page or when paused) chooses **KEYS** or **JOYSTICK**; the choice is remembered between runs, and a controller only plays when chosen. The keyboard always works. There is no mouse control in this game.

| Action | Keyboard | DualSense (F8 JOYSTICK) | Xbox (F8 JOYSTICK) |
|---|---|---|---|
| Move & climb | Arrows or W A S D | Left stick or D-pad | Left stick or D-pad |
| Jump | Z, or ↑ / W off a ladder | ✕ | A |
| Yo-yo (hold to extend) | Space, X or Shift | □, ○, R1 or R2 | X, B, RB or RT |
| Pause | F2, Esc or P | Options | Menu |

Space, Return or F1 start a game; a click never does. **M** turns the sound on and off, **G** switches the picture and **F** goes full screen. Controllers add CoreHaptics rumble and a DualSense light bar that changes with the stage, the lights going out and Trogg's death.

![Controls page (F6)](../09_controls.png)

# Function keys

| Key | What | Key | What |
|---|---|---|---|
| F1 | Play (Resume when paused) | F7 | Cast & points page (title page) |
| F2 | Pause | F8 | Control: KEYS / JOYSTICK (title page or paused) |
| F3 | Sound on/off | F9 | Not used |
| F4 | Music on/off (the sound effects stay) | F10 | Full screen (also ⌃⌘F) |
| F5 | High scores page (title page) | F11 | Back to the title page |
| F6 | Controls page (title page) | F12 | Hi-Res on/off (off is the BBC Micro picture) |

Keys that can't be used are dimmed; a key that is on is blue.

\pagebreak

# Installing a release
1. Download `Frak-v1.2-macOS-arm64.dmg` (or the `.zip`) from the [Releases](https://github.com/Redbreva/Frak/releases) page. It needs a Mac with Apple silicon and macOS 14 or later.
2. Open the disk image and drag **Frak** into **Applications**.
3. The app is ad-hoc signed, not notarised, so macOS blocks it the first time. Try to open it once, then go to **System Settings → Privacy & Security** and click **Open Anyway**. Or run `xattr -dr com.apple.quarantine /Applications/Frak.app` in Terminal.

# Building & Running

Everything builds outside iCloud Drive, in `~/Developer/Builds/Frak` (`FRAK_BUILD_DIR` to change it).

```
./bundle_app.sh
open ~/Developer/Builds/Frak/Frak.app
```

## Run Unit Tests

```
./run_tests.sh
```

Make release packages (DMG, zip, checksums in `~/Developer/Builds/Frak/dist/`):

```
./package_release.sh 1.2
```

## Render Screenshots & Icon

```
~/Developer/Builds/Frak/Frak.app/Contents/MacOS/FrakApp --snapshot ~/Developer/Builds/Frak/snapshots -controlMode keys
~/Developer/Builds/Frak/Frak.app/Contents/MacOS/FrakApp --icon assets/AppIcon.png
```
