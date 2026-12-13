# History of this save and this tool

Newest first. Dates are 2026.

## Dec 13 (night): real-world placeholder photos for inventory items
- Covered all 214 distinct objects in the inventory, plus the 33 round types inside ammo boxes. Ammo box tiles show their round.
- **158 have a photo; 89 don't.** Of the ones with a photo, 37 are `exact` (that product) and the rest `generic` (the right kind of thing, e.g. an EOTech for the "Classic HOLOsight", a Docter mini red dot for the HC507). The ones without are either game inventions or real items with no good free photo.
- **Sources:** Wikipedia and Commons only, free licences. Every image was checked on a contact sheet. Rejected leads: muzzle-flash photo for flash hiders, plastic caps for the thread protector, a diagram for the muzzle brake, the reticle view for scopes.
- The images are bundled at build time (2 MB); the app never downloads anything.

## Dec 13 (evening): features #6–#9 built, mostly not live-tested
- **#6 Inventory page:** draws every page as a 12×8 grid from the stored `rectMin`/`rectSize`, with search across pages, mag and box fill bars, and item details. **Remove from inventory** cuts the selected items out of the text. Refused if the inventory changed since it was loaded, or if the item's ItemDef or InstanceSeed doesn't match.
  - Offline-tested on a copy of the live inventory (`--selftest-refill`): removing 2 items changed nothing else. **Not yet run on the headset.**
- **#7 Refill ammo** (on the Inventory page): everything, or only the selected items.
  - **Box mags:** only catalog type 2 with exactly a `Magazine` or `Main` component, topped up with the round already most common in the mag (the default round if it's empty). New rounds go at the end of `LoadedRounds`; which end the game feeds from is **unverified**.
  - **Ammo boxes:** back to 50 (25 for `GA_`).
  - **Left alone:** tube and internal mags (M24A1 and Model 37 carry `LoadedRounds` too), stripper clips, speedloaders and coupled mags.
  - Offline on the live copy: 9 mags (79 rounds) and 2 boxes (8 → 50, 2 → 25). An independent Python check confirmed only those 11 values changed. **Not yet run on the headset.** First live run should be 1–2 items (e.g. the two low boxes on page 2), then the user loads the game.
- **#8 Snapshots** page:
  - **Taking one:** pulls all of SaveData plus a `snapshot.json` manifest into `~/H3VR2 Backups/<ts>_snapshot*/`. The old "Back up all saves" button now takes a snapshot.
  - **Compare:** works per file and treats recompressed-but-equal files as the same.
  - **Restore whole save:** pushes only the files that differ, checks the game is closed before each push, reads each file back byte for byte, and takes a `before_restore` snapshot first.
  - **Automatic:** on load, a snapshot is taken if the save changed since the newest one.
  - **Live-tested:** taking a snapshot and comparing (both read-only on the headset). The first snapshot is `2026-12-13_10-07-43_snapshot`. Compare was also tested against an altered temporary copy. **Restore not live-tested** (it writes).
- **#9 Game update check:**
  - **What it watches:** the last-seen `versionName` and `lastUpdateTime`.
  - **On a new build:** a banner shows old → new, whether the catalog is stale, flags in the save that the app doesn't know, and new save files. The Connection page has a "Game updates" section. Rebuilding the catalog is still done by Claude (UnityPy isn't in the app).
  - **Live:** 20261210B, nothing unknown, cheat marker not set.

## Dec 13 (later): quick-win features
- **Wi-Fi auto-reconnect at launch** (toggle on the Connection page). Tested: dropped the Wi-Fi ADB connection, opened the app, and it reconnected.
- **Blueprint CHIP button** on Add Items. Live-tested: a 547-item CHIP is on **page 14** (the old 526-item CHIP is still on page 1, so inserting doesn't use it up). It adds 29 newer blueprints, e.g. Model 442, M1917/Trapdoor bayonets, pistol sight rails, STANAG Polymag/USGI and USAS-12 mags, targets and props. **The user still needs to insert it in the hub.**
- **Gold on all / Scan everything** on Unlocks. Live: challenges were already gold (no write); scans went from 45 to 46 (added `Sosig_Greydog_Heavy`).
- Bunker 1 Infected Reach was already unlocked by the game itself; nothing was needed.
- Catalog now also holds challenges (gold scores) and scannables.
- Next planned: inventory viewer/manager (#6), refill ammo (#7), whole-save snapshots (#8), in-app update checker (#9). Built the same evening; see above.

## Dec 13: tool built
- Built the macOS app: connection (USB and Wi-Fi), resources, top off, unlocks, all-flags editor, backups and restore, log.
- Added the **Add Items** page, with a catalog built from 20261210B and inserted into the inventory text.
  - **Live test:** added a Model 442 .38 Special and a .38 Special ammo box on page 13 via `--cli-add`. The bytes on the headset matched the original plus the inserted page.
  - Backup: `~/H3VR2 Backups/2026-12-13_09-29-11_add_items/`.
  - **Not yet confirmed in-game by the user.**
- Redesigned the UI (range-crate theme) and added the splash "Powered by PF Academy College of Movement".
- Added `LevelUnlock_Bunker_1_InfectedReach` (found in 20261210B) to the Levels group, and `CheatA` to the dangerous list.

## Dec 5: Noisemaker
- Dec 4 update (20261204F) added the **Noisemaker** loadout. Set `LoadoutUnlock_3_Noisemaker = 1`, and the user confirmed it unlocked.
- **Known game bug:** Noisemaker's `loot` points to `FLoadout_2_Group`, so it gives Sentry's gear. Its own `FLoadout_3_Noisemaker_Group` exists but isn't linked: a Sterling Mk7 or Vz.61 with mags, 3 grenades (RGO / No.69 / TechFrag), a plumber belt and a scout rig. Still unlinked in 20261210B. It can't be fixed from the save; the user already owns all that gear.

## Nov 22–26: initial save edits (done with scripts, before the app existed)
- **Unlocks:** Maintenance and Sentry loadouts; Bunker 2–5; all 4 merchants (2); every UpgradR upgrade maxed.
- **Stats:** Money 999,999; Meat, Metal and Mustard 30,000; XP 500,000; gold on all IPSC challenges; all 45 scans.
- **Inventory:**
  - all 57 player guns, each with 5 matching mags (loaded) and an ammo box per round type
  - all 121 attachments, including bayonets
  - about 12 pages in total
- **Blueprints:** a CHIP with 526 items uploaded to SpawnR. The user confirmed everything unlocked.
- **Nov 26 top-up:** currencies refilled, all box mags filled, ammo boxes back to 50 (25 for shells).
  - **Mistake made and fixed:** a crashed refill script still pushed an empty inventory. It was restored from a backup taken seconds earlier, with the game closed throughout. That's why the pipelines now validate before pushing.

## Things that turned out wrong (don't repeat)
- "Blueprints live in private storage, so they can't be edited." Wrong: a CHIP item in the inventory works.
- Merchant flags set to 1 do nothing (1 is the default); 2 is max.
- The missing `Item/` prefix on gun refs is normal. Only wearables and the ammo box use `Item/`.

## Open questions
- Does the game accept a page with `"items":[]`? Removing the last item on a page leaves one. A game-written save has never shown an empty page, especially past the inventory capacity. For the first live remove, pick an item on a page that keeps other items, and never the page-14 CHIP (the user still has to insert it).
- Which end of `LoadedRounds` is the top of the mag (refill appends at the end).
- Intermediate currency caps per capacity level; per-level XP.
- How speedloaders, stripper clips and coupled mags store their rounds.
- What `CannedMeat`, `OldMeat`, `StoreB`/`C` and `HomeApartment` do.
