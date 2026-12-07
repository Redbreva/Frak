---
title: Frak!
subtitle: macOS Native Edition, version 1.1
cover: ../11_micro.png
cover_alt: BBC Micro mode
palette: 6A1B5E AD3A9A F8E3F4
---
A native macOS recreation of Aardvark Software’s 1984 BBC Micro platform game Frak!, built in Swift with AppKit, Metal, AVFoundation, GameController and CoreHaptics — zero external dependencies.

You guide Trogg and his yo-yo across three scrolling stages, Prehistoric, Jungle and City, past Scrubblies, Poglets and Hooters, collecting the keys before the lights go out. Play in the pixel-exact BBC Micro Mode 1 picture, or switch at any time to Modern HD or an Arcade CRT.

# Gallery

| ![Title Screen](../00_title.png) | ![Level 1 — Prehistoric Skies](../02_level1_frak.png) | ![Level 2 — Jungle Canopy](../03_level2_ropes.png) |
|---|---|---|
| ![Level 3 — City Skyline](../04_level3_chains.png) | ![“FRAK!” Death Bubble](../05_frak_death.png) | ![Lights-Out Mode](../06_lights_out.png) |
| ![Loop 2: Upside-Down Mode](../07_upside_down.png) | ![Arcade CRT Mode](../10_crt.png) | ![BBC Micro Mode](../11_micro.png) |

# Classic Gameplay & 3-Level Looping
- **Exact 1984 Disk Levels & Authentic Movement**:
  - Authentic platform, ladder, rope, chain, enemy, pickup, and spawn coordinates decoded directly from Disc006-Frak.ssd.
  - Smooth ladder/rope/chain auto-top-out, direct-Up upper-ladder climbing, clean ladder descent without bottom glitches, safe cliffside respawn positioning, diagonal slide-off ledge falls, and velocity-aligned diving daggers.
  - Enlarged playfield viewport scaling with responsive HUD/title layout, zero-drift analog thumbstick snap-stop, and 120Hz latched Square-button yo-yo firing.
  - Resizable window with automatic aspect-preserving 1:1 play-area scaling.
- **Horizontal Hold-to-Extend Yo-Yo**:
  - Tap **Space / X / Shift** (or gamepad fire) for a crisp quick-flick throw, or hold to extend Trogg's yo-yo up to 260 units; release early to snap it back.
  - Destroys towering **Scrubblies** (150 pts), **Poglets** (200 pts), and **Hooters** (250 pts), and swats rising **Balloons** (100 pts) & diagonally-diving **Daggers** (125 pts) while the lights are on.
- **Light Timer & Darkness Mechanic**:
  - Each stage starts with up to a 2:00 countdown timer. When time expires, **Lights Out!** plunges the sky into pitch blackness except for Trogg's lantern halo and glowing Keys/Bulbs — and yo-yos can no longer swat moving Balloons or Daggers. Collect **Light Bulbs** (+32s) to restore daylight.
- **Classic 3-Level Looping Twists**:
  - **Level 1 (PREHISTORIC)**: Cyan skies, sandstone & magenta turf sky-island pods, wooden cross-rung ladders spelling **F R A K !**, and giant Scrubblies.
  - **Level 2 (JUNGLE)**: Tropical skies, sculpted magenta tree logs, braided golden ropes, and Poglets.
  - **Level 3 (CITY)**: Sunset skyline, metallic X-truss girders, alternating magenta/gold chains, and Hooters.
  - Collecting all **3 Keys** clears the stage (remaining light × 20 bonus). Clearing Stage 3 loops back through Levels 1–3 with escalating BBC Micro display twists: **Upside Down** → **Monochrome** → **Strobe Flash** → **Inverted Strobe**.
- **Top-8 High Scores & Secret Score Phrases**:
  - Persistent Top-8 high-score table (`~/Library/Application Support/Frak/highscores.json`) with 3-initial entry and a deterministic 6-word absurd secret score phrase generator.
  - Extra life awarded every 10,000 points (up to 5 lives).

# Display Modes (G or View Menu)
- **Modern HD**: 3D animated-film CGI Trogg (8-frame left/right walk cycles, throw, rear climb, and studio HUD portrait), 3D Scrubblies, Poglets, Hooters, pickups, and 3D sculpted platforms/climbables over HDR parallax skies with subtle bloom.
- **Arcade CRT**: Curved CRT glass, scanlines, RGB shadow-mask phosphor grille, and halation over the 3D Modern HD artwork.
- **BBC Micro**: Authentic 1984 pixel-exact BBC Micro Mode 1 sprites decoded directly from the original Acornsoft sprite bank with nearest-neighbor sampling and BBC cyan sky.

# Controls
- **Keyboard**:
  - **Move / Climb**: Arrow Keys or WASD
  - **Jump**: Z, Up, or W
  - **Yo-Yo (Hold to Extend)**: Space, X, or Shift
  - **System**: P / Esc Pause, G Cycle Display Mode, M Mute Sound, F Toggle Fullscreen
- **PS5 DualSense / DualShock 4 & Xbox Wireless**:
  - **Move / Climb**: Left Stick or D-Pad
  - **Jump**: Cross (PS) / A (Xbox)
  - **Yo-Yo (Hold to Extend)**: Square / Circle / R1 / R2 (PS) / X / B / RB / RT (Xbox)
  - **Pause**: Options / Menu
  - Includes CoreHaptics rumble and stage/lights-out/death reactive DualSense light bar illumination.

# Building & Testing

Everything builds outside iCloud Drive, in `~/Developer/Builds/Frak` (`FRAK_BUILD_DIR` to change it).

```
./bundle_app.sh
open ~/Developer/Builds/Frak/Frak.app
```

```
./run_tests.sh
```

Make release packages (DMG, zip, checksums in `~/Developer/Builds/Frak/dist/`):

```
./package_release.sh 1.1
```
