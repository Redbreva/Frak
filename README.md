# Frak! (macOS Native Edition) — v1.1

A standalone, native macOS recreation of the 1984 BBC Micro / Aardvark Software classic **Frak!**, built in Swift with **AppKit**, **Metal**, **AVAudioEngine**, **GameController**, and **CoreHaptics** — with zero external dependencies.

**Frak!** stays true to the original 1984 BBC Micro disk layouts across all three scrolling stages (**Prehistoric**, **Jungle**, and **City**), featuring **Trogg** and his yo-yo, furry **Scrubblies**, perched **Poglets**, bug-eyed **Hooters**, the iconic `"FRAK!"` comic speech bubble, and the classic *Hornpipe* title tune — rendered in an `rgba16Float` linear HDR Metal pipeline with switchable **Modern HD** (3D animated-film style characters, studio-lit platforms, and parallax skies), **Arcade CRT**, and pixel-exact 1984 **BBC Micro** Mode 1 display modes.

## Gallery

| Title Screen | Level 1 — Prehistoric Skies | Level 2 — Jungle Canopy |
|---|---|---|
| ![Title Screen](docs/00_title.png) | ![Level 1](docs/02_level1_frak.png) | ![Level 2](docs/03_level2_ropes.png) |

| Level 3 — City Skyline | "FRAK!" Death Bubble | Lights-Out Mode |
|---|---|---|
| ![Level 3](docs/04_level3_chains.png) | ![FRAK! Death](docs/05_frak_death.png) | ![Lights Out](docs/06_lights_out.png) |

| Loop 2: Upside-Down Mode | Arcade CRT Mode | BBC Micro Mode |
|---|---|---|
| ![Upside Down](docs/07_upside_down.png) | ![Arcade CRT](docs/10_crt.png) | ![BBC Micro](docs/11_micro.png) |

## Downloads

| Release | What | Files |
|---|---|---|
| **v1.1** | Current version (this code) | `Frak-v1.1-macOS-arm64.dmg`, `Frak-v1.1-macOS-arm64.zip` |
| **v1.0** | Initial release | `Frak-v1.0-macOS-arm64.dmg`, `Frak-v1.0-macOS-arm64.zip` |

It is on the [Releases](../../releases) page. The app is ad hoc signed, not notarised: the first time, right-click **Frak.app** and choose **Open** (or allow it in **System Settings › Privacy & Security**).

## Key Features

### Classic Gameplay & 3-Level Looping

- **Exact 1984 Disk Levels & Authentic Movement**:
  - Authentic platform, ladder, rope, chain, enemy, pickup, and spawn coordinates decoded directly from `Disc006-Frak.ssd`.
  - Smooth ladder/rope/chain auto-top-out, direct-Up upper-ladder climbing, clean ladder descent without bottom glitches, safe cliffside respawn positioning, diagonal slide-off ledge falls, and velocity-aligned diving daggers.
  - Commanding 94%-height playfield viewport scaling with responsive HUD/title layout, zero-drift analog controller thumbstick snap-stop, and 120Hz latched Square-button / quick-tap yo-yo throwing.
  - Resizable window with automatic aspect-preserving 1:1 play-area scaling.
- **Horizontal Hold-to-Extend Yo-Yo**:
  - Tap **Space / X / Shift** (or gamepad fire) for a crisp quick-flick throw, or hold to extend Trogg's yo-yo up to `260` units; release early to snap it back (rendered with an upright 3D throw pose and warm low-pass filtered audio).
  - Destroys towering **Scrubblies** (`150` pts), **Poglets** (`200` pts), and **Hooters** (`250` pts), and swats rising **Balloons** (`100` pts) & diagonally-diving **Daggers** (`125` pts) while the lights are on.
- **Light Timer & Darkness Mechanic**:
  - Each stage starts with up to a `2:00` countdown timer. When time expires, **Lights Out!** plunges the sky into pitch blackness except for Trogg's lantern halo and glowing Keys/Bulbs — and yo-yos can no longer swat moving Balloons or Daggers. Collect **Light Bulbs** (`+32s`) to restore daylight.
- **Classic 3-Level Looping Twists**:
  - **Level 1 (`PREHISTORIC`)**: Cyan skies, sandstone & magenta turf sky-island pods, wooden cross-rung ladders spelling **`F R A K !`**, and giant Scrubblies.
  - **Level 2 (`JUNGLE`)**: Tropical skies, sculpted magenta tree logs, braided golden ropes, and Poglets.
  - **Level 3 (`CITY`)**: Sunset skyline, metallic X-truss girders, alternating magenta/gold chains, and Hooters.
  - Collecting all **3 Keys** clears the stage (`remaining light × 20` bonus). Clearing Stage 3 loops back through Levels 1–3 with escalating BBC Micro display twists: **Upside Down** → **Monochrome** → **Strobe Flash** → **Inverted Strobe**.
- **Top-8 High Scores & Secret Score Phrases**:
  - Persistent Top-8 high-score table (`~/Library/Application Support/Frak/highscores.json`) with 3-initial entry and a deterministic 6-word absurd secret score phrase generator.
  - Extra life awarded every `10,000` points (up to 5 lives).

### Display Modes (`G` or View Menu)

- **Modern HD**: 3D animated-film CGI Trogg (8-frame left/right walk cycles, throw, rear climb, and studio HUD portrait), 3D Scrubblies, Poglets, Hooters, pickups, and 3D sculpted platforms/climbables over HDR parallax skies with subtle bloom.
- **Arcade CRT**: Curved CRT glass, scanlines, RGB shadow-mask phosphor grille, and halation over the 3D Modern HD artwork.
- **BBC Micro**: Authentic 1984 pixel-exact BBC Micro Mode 1 sprites decoded directly from the original Acornsoft sprite bank with nearest-neighbor sampling and BBC cyan sky.

## Controls

- **Keyboard**:
  - **Move / Climb**: `Arrow Keys` or `WASD`
  - **Jump**: `Z`, `Up`, or `W`
  - **Yo-Yo (Hold to Extend)**: `Space`, `X`, or `Shift`
  - **System**: `P` / `Esc` Pause, `G` Cycle Display Mode, `M` Mute Sound, `F` Toggle Fullscreen
- **PS5 DualSense / DualShock 4 & Xbox Wireless**:
  - **Move / Climb**: Left Stick or D-Pad
  - **Jump**: Cross (PS) / A (Xbox)
  - **Yo-Yo (Hold to Extend)**: Square / Circle / R1 / R2 (PS) / X / B / RB / RT (Xbox)
  - **Pause**: Options / Menu
  - Includes CoreHaptics rumble and stage/lights-out/death reactive DualSense light bar illumination.

## User Guide

The illustrated user guide, `Frak_UserGuide.pdf`, is packed beside the app in the release downloads (from the next release on).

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
./package_release.sh 1.1
```

## Project Structure

| Path | What |
|---|---|
| `Sources/FrakCore/` | The game: engine (`FrakEngine.swift`), the levels decoded from the original disc (`LevelData.swift`), high scores |
| `Sources/FrakApp/` | The Mac app: Metal renderer and shaders (`Renderer.swift`, `Shaders.swift`), art and sprite atlas, screens and effects, audio, input, app icon and `--snapshot`, and the original sprite bank (`SpriteBankData.swift`) |
| `Tests/FrakCoreTests/` | The tests |
| `reference/` | The original disc image (`Disc006-Frak.ssd`), its decoded files and the scripts that decode it |
| `assets/` | The app icon |
| `docs/` | The gallery pictures, and `guide/` (the user guide's source) |
| `bundle_app.sh`, `run_tests.sh`, `package_release.sh` | Build the app, run the tests, make the release downloads |
