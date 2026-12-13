# H3VR2 Save Tool

A Mac app for editing your H3VR2 save on a Meta Quest over adb: top off money and materials, unlock loadouts, levels and upgrades, add guns, mags and ammo to your inventory, see and refill your inventory, and take snapshots of your whole save to go back to.

> Fan-made tool, not affiliated with RUST LTD. It edits your own single-player save; back up first and use it at your own risk. Don't press "Enable Cheats" in the game's UpgradR app: that marks the save for good.

## Download

Get `H3VR2Tool-macOS.zip` from [Releases](../../releases), unzip it, and move **H3VR2Tool.app** to Applications.

- Needs an Apple Silicon Mac on macOS 14 or later, and adb: `brew install android-platform-tools`.
- The app isn't notarized, so macOS blocks it the first time. Right-click it, choose **Open**, then **Open** again. If that doesn't work, go to System Settings › Privacy & Security and press **Open Anyway**.

## Build it yourself

```sh
./build.sh          # builds H3VR2Tool.app (needs only the Xcode Command Line Tools)
open H3VR2Tool.app
```
You need adb: `brew install android-platform-tools`.

## First time

1. Plug the Quest in with USB, put it on, and accept **Allow USB debugging**.
2. On **Connection**, press **Scan for headset**, then **Load save**.
3. Optional: press **Switch to Wi-Fi**, then unplug. Plug in once after every headset reboot.

## Pages

| Page | What it does |
|---|---|
| **Resources** | Edit Money, Meat, Metal, Mustard and XP. **Top off** sets money to 999,999 and the materials to 30,000 (raising the capacity upgrades if needed). |
| **Inventory** | See every inventory page as a grid, find items, refill mags and ammo boxes (all or just the ones you select), and remove items. |
| **Add Items** | Browse the spawner's items, then add guns (with loaded mags and an ammo box), mags, ammo boxes and gear. They go on new inventory pages. |
| **Unlocks** | Loadouts, levels, merchants and UpgradR upgrades, or **Unlock everything**. |
| **All Flags** | Every flag in the save. Don't touch the red ones: they're the cheat markers. |
| **Snapshots** | Your whole save at a moment in time. Compare one with the headset, or put the whole save back. One is taken automatically when the save has changed since the last one. |
| **Backups** | Every change is backed up to `~/H3VR2 Backups` first. Restore any file from here. |
| **Log** | Every adb command and its output. |

## Things to know

- **Close the game before writing.** The app refuses while H3VR2 is running, because the game would overwrite your changes.
- **Adding items:** put everything on the list and add it in one go. Each add makes at least one new page.
- **What arrives unloaded or empty:** guns arrive unloaded. Speedloaders, stripper clips and coupled mags arrive empty.
- **After a game update:** a banner says what changed in your save. New items won't show on Add Items until the catalog is rebuilt (see `docs/GAME_UPDATES.md`).
- **Item photos** on the Inventory and Add Items pages are real-world placeholders from Wikimedia Commons (free licences). Click the credit line under a selected item to see who took it. Game-only items have none. Full list: `Resources/item_images/credits.json`.
- **Snapshots can't bring back** SpawnR blueprints or the cheat marker: the game keeps those in storage the Mac can't reach.
