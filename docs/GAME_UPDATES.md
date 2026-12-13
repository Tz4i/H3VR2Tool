# When H3VR2 updates

The game updates often (20261119E → 20261124C → 20261204F → 20261210B). Each update can add loadouts, levels, flags or items. The user usually asks "unlock the new X". This is the workflow.

## 1. Check what changed on the headset

```sh
export ANDROID_SERIAL=<headset serial from adb devices>   # or the Wi-Fi ip:5555
adb shell dumpsys package com.rustltd.h3vr2 | grep -E 'versionName|lastUpdateTime'
adb shell pidof com.rustltd.h3vr2 || echo closed
adb shell ls /sdcard/Android/data/com.rustltd.h3vr2/files/SaveData/Profile0/footlong.base/
```
New save files can appear after updates; `Meatmas2026` and `FacilityPrefs` appeared this way. Add them to `Game.allFiles` in `GameData.swift` so Restore accepts them.

## 2. Pull the OBB and set up UnityPy (scratchpad only)

```sh
S=<session scratchpad>
python3 -m venv $S/venv && $S/venv/bin/pip install -q UnityPy
mkdir -p $S/h3vr2 && adb pull /sdcard/Android/obb/com.rustltd.h3vr2/footlong.base.hdog $S/h3vr2/
```
It's about 2.7 GB and takes around 10 s over USB.

## 3. Scan flags and loadouts

```sh
$S/venv/bin/python -I tools/scan_flags.py $S/h3vr2/footlong.base.hdog $S/h3vr2/flags.json
```
Compare the output with `KnownFlags` in `Sources/H3VR2Tool/GameData.swift`, and with the table in `docs/SAVE_FORMAT.md`:
- **New loadout:** its `unlockFlag` is a new `LoadoutUnlock_*` flag. Add it to the Loadouts group. Also check its `loot` points to its own `LootGroup`; Noisemaker still points at Sentry's.
- **New level:** a new `LevelUnlock_*` flag.
- **Upgrades:** max levels come from the flag's `_maxValue`.
- **Unknown flags:** leave them out of "Unlock everything" until their meaning is known. Never add `Cheat*` flags.

## 4. Rebuild the item catalog

```sh
$S/venv/bin/python -I tools/make_catalog.py $S/h3vr2/footlong.base.hdog Resources/catalog.json <versionName>
```
This takes a few minutes. It should report `container comps N missing 0`. Then check:
- **New guns:** compare the gun list with the previous catalog (`type == 1`, not hidden).
- **Mag pairing:** run `--selftest-inv`, which prints the mag and ammo-box pairing for every gun.

## 4b. Item photos (optional)

New items have no photo until they're added to `tools/item_images.json`. Map each one to a Wikipedia title or Commons file (tag `exact`, `generic` or `none` for game inventions), then run `tools/fetch_item_images.py`. Look at the contact sheets it writes before building: Wikipedia lead images are sometimes a muzzle flash, a diagram or a soldier rather than the part.

## 5. Rebuild, test, clean up

```sh
./build.sh
.build/release/H3VR2Tool --selftest <dir with copies of Economy/Flags/Experience.json.gz> <out>
pkill -f H3VR2Tool.app/Contents/MacOS; open H3VR2Tool.app
rm $S/h3vr2/footlong.base.hdog
```
Update `docs/SAVE_FORMAT.md`, `docs/HISTORY.md` and the version mentioned in `CLAUDE.md`.

## Unlocking something directly (without the app)

Follow the safety rules in `CLAUDE.md`: game closed, back up, modify, validate, push, `chmod 666`, read back. Python works for Flags, Economy and Experience. For the inventory, use the app's `--cli-add` path or the splice approach; never re-serialize it.
