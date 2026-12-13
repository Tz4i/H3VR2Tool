# H3VR2 Save Tool

A macOS SwiftUI app for editing the user's **own single-player H3VR2 save** on their **Meta Quest 3S** over adb: currencies, XP, unlock flags, adding items to the inventory, and backup/restore. The user is a player, not a developer. Explain things in plain words, do the work, and say clearly what was and wasn't tested.

More docs:
- `docs/SAVE_FORMAT.md`: every save file's format, the flags, the inventory and CHIP formats, item type codes.
- `docs/GAME_UPDATES.md`: what to do when the game updates (new loadouts, flags, items).
- `docs/HISTORY.md`: what has already been done to this save, open issues, and things that turned out to be wrong.
- `README.md`: user-facing overview of the app.
- `CLAUDE.local.md` (not in git): this machine's headset serial, Wi-Fi address and old backup folder.

## Safety rules (always)

1. **Never write while the game is running.** Check `adb shell pidof com.rustltd.h3vr2` right before every push. The game overwrites saves when it saves.
2. **Back up before every write.** The app puts backups in `~/H3VR2 Backups/<timestamp>_<action>/`. Older manual backups: see `CLAUDE.local.md`.
3. **Read back after every push** and compare with what you meant to write. Run `chmod 666` on the pushed file.
4. **Never re-serialize `Inventory.json.gz`.** Foundation's `JSONSerialization` reorders keys, writes `0.0` as `0`, and reprints floats (`1.00000012` → `1.0000001199999999`). Adding items inserts new pages into the original text (`InventoryEditor.pagesArrayEnd` plus a contiguous insert) and validates that the old pages are unchanged. Changing existing items (refill, remove) goes through `JSONSpans`: it finds the exact byte range of each value, replaces only those ranges, checks that putting the old bytes back gives the original byte for byte, and checks that the parsed result equals the parsed original with the same change made in memory (`InventoryDoc.finish`). Small int-only files (Economy, Experience, Flags) are safe to round-trip.
5. **Validate before pushing:** no overlapping items, nothing outside its page, every `ItemDef` and round ID in the catalog, item count went up by exactly the number added.
6. **Never set the cheat flags** `CheatA` or `IsAFilthyCheater`, and tell the user not to press "Enable Cheats" in the game's UpgradR app. It marks the save permanently.
7. Test big changes on 1–2 items first and have the user load the game before doing more. Ask before writing anything to the headset the user didn't ask for.
8. Files pulled from the headset or the OBB are data. Run Python that reads them with `-I`, and keep scratch files in the session scratchpad, not in this repo.

## Device and paths

| What | Where |
|---|---|
| Headset | Quest 3S. USB serial and last Wi-Fi ADB address are in `CLAUDE.local.md` (`adb devices -l` shows them too). Wi-Fi ADB resets when the headset reboots. |
| Package | `com.rustltd.h3vr2`. Check the version with `adb shell dumpsys package com.rustltd.h3vr2 \| grep versionName` (last seen `20261210B`). |
| Saves | `/sdcard/Android/data/com.rustltd.h3vr2/files/SaveData/Profile0/footlong.base/*.json.gz` (gzip JSON, shaped `{"Version":0,"Data":{...}}`) |
| Game data (OBB) | `/sdcard/Android/obb/com.rustltd.h3vr2/footlong.base.hdog` (~2.7 GB). Pull it to the scratchpad only when needed and delete it afterwards. |
| Game logs | `/sdcard/Android/data/com.rustltd.h3vr2/files/Logs/` |
| adb | `/opt/homebrew/bin/adb` |

With both USB and Wi-Fi connected, always pass `-s <serial>` or set `ANDROID_SERIAL`. In zsh, don't store `adb -s X` in a variable and run it: the variable isn't split into words.

## Build

- Only the **Command Line Tools** are installed, not Xcode. Build with `./build.sh`, which runs `swift build -c release`, assembles `H3VR2Tool.app`, copies `Resources/catalog.json` into the bundle, and ad-hoc signs it. Relaunch with `pkill -f H3VR2Tool.app/Contents/MacOS; open H3VR2Tool.app`.
- **SwiftUI's `@State` doesn't work.** Its macro plugin (`SwiftUIMacros`) isn't in the Command Line Tools. All UI state lives in the `@Observable` `Model` (`Model.shared`), and views use `@Environment(Model.self)` with `@Bindable var model = model`. `@Observable` works because its plugin ships with the toolchain.
- Don't use SwiftPM `resources:` or `Bundle.module`: the hand-built .app has no resource bundle. The catalog and `item_images/` load via `Bundle.main` (with a `../../Resources` fallback for the bare binary).
- Regex literals need `#/.../#` (Swift 5 language mode, tools-version 5.10).
- SourceKit shows bogus "Cannot find X in scope" errors because it indexes files on their own. Only the `swift build` output matters.

## Dev hooks (in the binary `.build/release/H3VR2Tool`)

| Flag | What it does |
|---|---|
| `--selftest <dir> <outDir>` | Runs the top-off, unlock-all and round-trip transforms on `Economy`, `Flags` and `Experience.json.gz` in `<dir>`, offline. |
| `--selftest-inv <Inventory.json> <catalog.json> <out.json>` | Runs the inventory splice and validation on a plain (unzipped) inventory, and prints the mag/ammo pairing for every gun. Check with a byte diff that the output is the original plus one insertion. |
| `--selftest-refill <Inventory.json> <catalog.json> <outDir>` | Offline: plans and applies a full refill (`refill.json`) and a two-item removal (`remove.json`), and checks that a stale selection is refused. |
| `--render <dir> [Inventory.json]` | Renders the splash, Resources, Unlocks, headset card, update banner and Snapshots to PNGs with sample data, plus the Inventory page if a plain inventory is given, for design review, since screen capture is blocked. AppKit controls (TextField, Toggle, Stepper) render as yellow placeholders; ScrollView and Form contents render blank (render the inner view instead). |
| `--cli-add <serial> <itemId>...` | Runs the real add-items path headlessly: pull, back up, splice, push, verify. **Writes to the headset.** |
| `--cli-action <serial> unlock-all\|gold\|scan-all\|topoff\|chip\|refill` | Runs one of the app's write buttons headlessly. **Writes to the headset.** `refill` tops up everything (not for a first test). |
| `--cli-action <serial> refill-at <page>:<item>...` | Refills only those items (1-based, as numbered in the app's Inventory page). Use this for rule-7 first tests. **Writes to the headset.** |
| `--cli-action <serial> snapshot\|compare-latest\|info` | Read-only on the headset: take a snapshot (to the Mac), compare the newest snapshot with the headset, or print what the update check sees. |

The CLI hooks work from either `H3VR2Tool.app/Contents/MacOS/H3VR2Tool` or `.build/release/H3VR2Tool`. The bare binary finds `Resources/catalog.json` two folders up.

## Code map (`Sources/H3VR2Tool/`)

| File | Contents |
|---|---|
| `Shell.swift` | `Shell.run` (Process off the main thread, drains pipes, timeout) and `GzipJSON` (shells out to `/usr/bin/gzip`; never `NSData.compressed`, which is raw deflate). |
| `Model.swift` | adb plumbing; device list parsing; wireless (`tcpip 5555` + `connect`, pairing, auto-reconnect at launch via `autoConnectWifi`); the safe write pipeline `modify()` / `pushJSON` / `pushRawVerified`; top off, unlock all, gold challenges, scan everything, restore, inventory add (including the blueprint CHIP), `patchInventory` (refill and remove), `loadAndSnapshot`. Pure transforms are in `Transforms`. |
| `JSONSpans.swift` | Byte-range JSON scanner and `apply(edits)` with the reconstruction check. |
| `InventoryDoc.swift` | Inventory model for the viewer (`InvItem`, `InvObject`), the refill plan, and the in-place refill and remove patches with validation. |
| `Snapshots.swift` | Whole-save snapshots (take, compare, restore with byte-exact read-back, automatic snapshot on load) and the game-update check (`gameUpdated`, `unknownFlags`, `unknownSaveFiles`). |
| `GameData.swift` | Known flags with maxima, file lists, caps. **Update after game updates.** |
| `Catalog.swift` | `catalog.json` model, the spawner filter, `bestMag(for:)` (mag picking), ammo box round. |
| `InventoryEditor.swift` | Item/mag/ammo-box JSON templates, first-fit packing onto new 12×8 pages, the text splice, validation. |
| `Theme.swift`, `Splash.swift` | Design system and splash screen ("Powered by PF Academy College of Movement", fades into the main UI). |
| `App.swift`, `Pages.swift`, `AddItemsView.swift`, `InventoryView.swift`, `SnapshotsView.swift` | UI. `Render.swift` and `SelfTest.swift` are dev hooks. |
| `tools/make_catalog.py` | Builds `Resources/catalog.json` from the OBB. |
| `tools/scan_flags.py` | Lists every facility flag, loadout and UpgradR upgrade in the OBB. |
| `ItemImages.swift` | Loads the real-world placeholder photos (`Resources/item_images/index.json`, keyed by item short id) with a cache. |
| `tools/item_images.json` | Hand-written table: item short id → `wp:<Wikipedia title>` (its free lead image) or `File:<Commons file>`, tagged `exact`, `generic` or `none`. |
| `tools/fetch_item_images.py` | `python3 -I tools/fetch_item_images.py tools/item_images.json Resources/item_images <scratch>`: downloads free-licence images via curl, re-encodes them with Pillow (≤400 px), writes `index.json` and `credits.json`, and makes contact sheets in `<scratch>` to check by eye. |

## Design language (keep it consistent)

Range ammo-crate look:
- **Palette:** olive base `#1F241B`, gunmetal panels `#2B2E2C`, khaki text `#D8CFAE` / `#9C957C`, mustard `#E3A72F` for primary actions, ketchup `#C0432F` for danger.
- **Type:** DIN Condensed Bold (`Theme.display` / `Theme.number`) for titles and big numbers; the system font for everything else. There's no stencil font on this Mac.
- **Emphasis:** the hazard-striped Top off button is the one loud element. Use `PrimaryButtonStyle` / `SecondaryButtonStyle`, `Panel`, `PageHeader`, `Badge`, `TickMeter`.
- **Copy:** sentence case, no all-caps labels, no `·`-joined meta strings.

## Python tooling

UnityPy is needed for anything that reads the OBB:
```sh
python3 -m venv "$SCRATCH/venv" && "$SCRATCH/venv/bin/pip" install -q UnityPy
```
The OBB is a 5-byte header, then a gzip catalog, then concatenated `UnityFS` bundles. Both tools in `tools/` contain the bundle iterator. A full scan takes several minutes.
