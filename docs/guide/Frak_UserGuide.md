---
title: Frak!
subtitle: macOS Native Edition — Version 1.5
cover: ../02_level1_frak.png
cover_alt: Frak! Stage 1 Prehistoric in Hi-Res
palette: 6A1B5E AD3A9A F8E3F4
---
Guide **Trogg** and his trusty yo-yo across three scrolling sky-island stages — *Prehistoric*, *Jungle*, and *City* — past Scrubblies, Poglets, and Hooters, grabbing every key before the lights go out.

Play in sharp **2027 Hi-Res** with animated 3D CGI characters and HDR parallax skies, or switch live (**F12**) to the pixel-exact **1984 BBC Micro** Mode 1 picture. Supports keyboard and DualSense / Xbox game controllers.

# Background

Originally released by **Aardvark Software** in 1984 for the BBC Micro, **Frak!** earned a cult following for its cheeky humour, towering yo-yo-slinging enemies, lights-out tension, and absurd deterministic high-score phrases.

This native macOS edition preserves all three classic scrolling stages decoded from the original layout data inside the collection's BBC function-key frame, adding fluid distance-locked walk and climb animation, responsive analog/keyboard control, HDR parallax skies, and full DualSense / Xbox haptic feedback.

# Gallery

| ![Title page (Hi-Res)](../00_title.png) | ![BBC Micro title page](../01_title_micro.png) |
|---|---|
| ![Stage 1 — Prehistoric](../02_level1_frak.png) | ![Stage 2 — Jungle](../03_level2_ropes.png) |
| ![Stage 3 — City: a Hooter gets Trogg (FRAK!)](../04_level3_chains.png) | ![Lights out](../06_lights_out.png) |
| ![Loop 2: upside down](../07_upside_down.png) | ![Stage 2 — Jungle on the BBC Micro](../11_micro.png) |

# How to Play

- **Goal:** Explore each scrolling stage to collect every **Key** before the **LIGHT** timer runs out. Clearing a stage awards a bonus of **20 × remaining light**.
- **The Three Stages:**
  - **Stage 1 — Prehistoric:** Cyan skies, sandstone and magenta turf islands, cross-rung ladders spelling **F R A K !**, and towering **Scrubblies** (150 pts).
  - **Stage 2 — Jungle:** Tropical skies, sculpted magenta tree logs, braided golden ropes, and **Poglets** (200 pts).
  - **Stage 3 — City:** Sunset skyline, metallic X-truss girders, alternating magenta and gold chains, and **Hooters** (250 pts).
- **Hold-to-Extend Yo-Yo:** Tap **Fire** for a quick flick, or hold to extend Trogg's yo-yo up to full reach; release early to snap it back. While the lights are on, it also swats rising **Balloons** (100 pts) and diving **Daggers** (125 pts).
- **Lights Out!:** Each stage gives up to 2:00 of daylight. When time runs out, darkness falls except for Trogg's lantern halo and glowing keys and bulbs — and the yo-yo can no longer swat balloons or daggers. Grab **Light Bulbs** (+32s) to restore daylight.
- **Classic Looping Twists:** Clearing Stage 3 loops back through Stages 1–3 with escalating twists: **Upside Down** → **Monochrome** → **Strobe Flash** → **Inverted Strobe**.
- **Lives & High-Score Phrases:** Earn an extra Trogg every **10,000 points** (up to 5 lives). Qualifying runs enter the top 8 with initials and generate a classic absurd 6-word secret score phrase.

| ![High scores page (F5)](../08_high_scores.png) | ![Cast & points page (F7)](../10_cast.png) |
|---|---|

\pagebreak

# The Screen & Function Keys

The game fills a fixed **4:3 picture (1024 × 768)** above a strip of twelve red BBC function keys, inside an aspect-locked window that letterboxes cleanly in full screen.

- **Top bar:** your **SCORE** (left), the **HIGH** score (centre), and the current **STAGE** name (right).
- **Bottom bar:** spare Troggs (left), the active loop twist on later loops (centre), and the **LIGHT** gauge and remaining **KEYS** (right).
- **Function-key strip:** press a function key or click it directly. Blue keys are active; dimmed keys are unavailable right now.

## Function Keys

| Key | What It Does |
|---|---|
| F1 | **PLAY** from the title screen; **RESUME** when paused |
| F2 | **PAUSE** and resume gameplay |
| F3 | **SOUND** effects on / off (also **M**) |
| F4 | **MUSIC** on / off (sound effects remain active) |
| F5 | **HI-SCORES:** view the top 8 scores and secret phrases (title screen) |
| F6 | **CONTROLS:** view keyboard and controller bindings (title screen) |
| F7 | **CAST & POINTS:** view enemies, pickups, and values (title screen) |
| F8 | **CONTROL:** switch between **KEYS** and **JOYSTICK** (title screen or paused) |
| F9 | Not used |
| F10 | **FULLSCRN:** toggle full screen (also **⌃⌘F**) |
| F11 | **END GAME / TITLE:** end the current run and return to the title screen (prompts for initials if you qualify) |
| F12 | **HI-RES:** switch live between **2027 Hi-Res** and **1984 BBC Micro** modes (also **G**) |

| ![Paused](../12_pause.png) | ![A new high score, with its secret phrase](../13_initials.png) |
|---|---|

# Controls & Game Controllers

The keyboard always works. When a DualSense or Xbox controller is connected, press **F8** (on the title screen or while paused) to switch to **JOYSTICK** mode with CoreHaptics rumble and DualSense light-bar feedback. If a controller disconnects or its battery runs flat mid-game, **Frak! pauses automatically** — reconnect to resume straight back on controller, or keep playing on keyboard. A non-blocking low-battery banner appears when charge drops to **20% or below**. You can also start, pause, or end a game from the **Game** menu in the macOS menu bar.

| Action | Keyboard | DualSense (F8 JOYSTICK) | Xbox (F8 JOYSTICK) |
|---|---|---|---|
| Start | Space, Return, or F1 | ✕ | A |
| Move & climb | Arrows or W A S D | Left stick or D-pad | Left stick or D-pad |
| Jump | Z, or ↑ / W off a ladder | ✕ | A |
| Yo-yo (hold to extend) | Space, X, or Shift | □, ○, R1, or R2 | X, B, RB, or RT |
| Pause / Resume | F2, Esc, or P | Options | Menu |
| Sound / Music | F3 or M · F4 | — | — |
| Display / Full Screen | F12 or G · F10 or ⌃⌘F | — | — |
| End Game | F11 | — | — |

![Controls page (F6)](../09_controls.png)

# Display, Audio & Saves

- **Display Modes:** Press **F12** (or **⌘G**) at any time to switch between **Hi-Res** (3D CGI characters, sculpted platforms, HDR parallax skies, subtle bloom) and **BBC Micro** (pixel-exact 1984 Mode 1 sprites, BBC cyan sky, authentic font, and blocky MODE 2 title screen). The first time you play, the game starts in the BBC Micro picture; after that it starts in whichever you used last.
- **Audio:** Stereo synthesis effects (**F3**) and music (**F4**) adapt to the active display mode.
- **High Scores:** Top 8 scores with initials and secret phrases save automatically to `~/Library/Application Support/Frak/highscores.json`.

# Credits

- **Original game:** *Frak!* (1984) by **Aardvark Software**.
- **macOS Edition:** Native Swift, AppKit, Metal, AVFoundation, GameController, and CoreHaptics build with zero external runtime dependencies.
