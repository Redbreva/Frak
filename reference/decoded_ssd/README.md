# Decoded Disc006-Frak.ssd Reference Archive

Extracted from `Frak/reference/Disc006-Frak.ssd` (Acorn DFS, 204,800 bytes).

## DFS Catalog

| DFS File | Local File | Load | Exec | Length | Sector |
|---|---|---:|---:|---:|---:|
| `$.Frak3` | `...` | `$2F00` | `$237D` | `0x2D4B` | `30` |
| `$.Frak2` | `...` | `$204C` | `$209F` | `0x05ED` | `24` |
| `$.FrakScr` | `...` | `$7C00` | `$0000` | `0x0320` | `20` |
| `$.Frak` | `...` | `$1900` | `$1900` | `0x07A0` | `12` |
| `$.Frak-L` | `...` | `$1900` | `$1900` | `0x08A0` | `3` |
| `$.!BOOT` | `...` | `$0000` | `$0000` | `0x002F` | `2` |

## Decrypted & Relocated Artifacts

- `Frak3_header_2f00_2fff.bin` — Plaintext `$2F00..$2FFF` (`0x100` bytes).
- `Frak3_decrypted_3000_5c4a.bin` — Decrypted main game binary (`$3000..$5C4A`, `0x2C4B` bytes) decoded via the `$237D`/`$2354` chained-carry ADC decryptor using keystream `$.Frak2` (`$204C..$2638`).
- `Frak_runtime_ram_0000_5fff.bin` — Reconstructed 24 KB BBC Micro RAM after executing the 8 `JSR $47DF` relocations at `$46A6..$46ED` (entry point `$468B` -> `$0380`).
- `Frak_sprite_bank_1ffd_2fff.bin` — Relocated sprite descriptor tables (`$1FFD..$2224`, 92 sprites `$00..$5B`) and Mode 1 pixel/composite tables (`$2225..$2FFF`).

## Mode 1 Palette (Level 1)

- Colour `0`: Sky / Transparent (Cyan `#00FFFF`)
- Colour `1`: Magenta (`#FF00FF`)
- Colour `2`: Yellow (`#FFFF00`)
- Colour `3`: Black (`#000000`)
