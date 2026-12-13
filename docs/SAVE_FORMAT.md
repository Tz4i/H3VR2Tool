# H3VR2 save format (Quest, build 20261210B)

All of this was confirmed from files the game wrote, or from the game data with UnityPy. Anything unconfirmed is marked **unverified**.

## General

- **Location:** `/sdcard/Android/data/com.rustltd.h3vr2/files/SaveData/Profile0/footlong.base/<Name>.json.gz`
- **Format:** gzip-compressed JSON, `{"Version":0,"Data":{...}}`
- **References:** in-game IDs look like `extref://footlong.base/<Name>`, `.../Item/<Name>`, `.../FacilityFlag/<Name>`, and so on.
- **When files appear:** a file only exists once the game has something to put in it. `Stores` appeared after the first store visit; `Meatmas2026` and `FacilityPrefs` appeared later.
- **Private storage:** some save types have no visible file and probably live in the app's private storage, which adb can't read on a release build: VendOS uploads, activity, lessons, cheat.

## Small files

| File | Shape | Notes |
|---|---|---|
| `Economy` | `{"Money":int,"Meat":int,"Metal":int,"Mustard":int}` | Meat, Metal and Mustard are capped by the capacity upgrades: 500 at level 0, 30,000 at level 10, intermediate levels unknown. Money has no known cap; 999,999 works. |
| `Experience` | `{"Experience":int}` | 500,000+ is max level (20). Per-level XP is unknown. |
| `Challenges` | `{"Scores":{key:int},"Medals":{key:int}}` | Key = challenge name + one digit (e.g. `IPSCOnboarding11`, and both `IPSCOnboarding30` and `31` exist). Medal **3 = gold**. Gold scores come from the catalog's `challenges`. Only IPSC stages are handled; the save format of the induction/certification courses is unknown. |
| `ScanData` | `{"ScannedScannables":[ref...]}` | WienRpedia scans. The catalog lists 45 in 20261210B. `Scannable_Sosig_Infected` is in the save but no longer defined; `Scannable_Sosig_Greydog_Heavy` is new. Only ever add to this list. |
| `PlayerHubState` | `PlayerState` with health, wearables, pockets, hands, status effects | |
| `Stores` | `storeStates[storeRef].boxes[{item,sectionID,price}]` | Includes a `StoreHub_4_FestiveMeat` (Meatmas) store. |
| `WorkOrders` | `Seen` / `Completed` / `Unlocked` / `RunningWorkOrdersRefs`, plus proc templates | Quests. Not edited on purpose: it could break the NPC story, and rewards aren't paid out. |
| `FacilityPrefs` | Last-used campaign and free-play settings (loadout, level, seed, weather…) | |
| `Meatmas2026` | `{"Ornaments":[{Item,Position,Rotation}]}` | Holiday event decorations. |
| `HubItemsAutosave` | `{"objectStates":[...]}` or `null` | Items lying in the hub. Same item-state shape as inventory `contents`. |
| `Cosmetics`, `PlayStats`, `FacilityRunHistory`, `Settings` | | Not edited. |

## Flags (`Flags.json.gz`)

`{"Flags":{"extref://footlong.base/FacilityFlag/<Name>": int}}`. The values below come from `tools/scan_flags.py` (init/min/max):

| Flag | init/min/max | Meaning |
|---|---|---|
| `LoadoutUnlock_1_Maintence` (sic) | 0/0/1 | Maintenance loadout (deploy cost 1000) |
| `LoadoutUnlock_2_Sentry` | 0/0/1 | Sentry loadout (3000) |
| `LoadoutUnlock_3_Noisemaker` | 0/0/1 | Noisemaker loadout (2000). Added Dec 4. |
| `LevelUnlock_Bunker_1_InfectedReach` | 0/0/1 | New in a recent update. **The game set it to 1 itself** (it was already in the save on Dec 13). |
| `LevelUnlock_Bunker_2_Offices` … `_5_Stilts` | 0/0/1 | Facility levels. Bunker 6 Bridge has no flag. |
| `FoundMerchant_0..3_*` | 1/1/2 | Merchants. 2 is max. |
| `BaseUpgrade/MeatCapacity`, `MetalCapacity`, `MustardCapacity` | 0/0/10 | Currency caps |
| `BaseUpgrade/InventoryCapacity` | 0/0/5 | |
| `BaseUpgrade/ExtractCapacity` | 0/0/10 | |
| `BaseUpgrade/RecyclerEfficiency` | 0/0/10 | Level 10 = 50% |
| `BaseUpgrade/StoreA` | 0/0/5 | UpgradR's "Store Discount" (35% at 5) |
| `BaseUpgrade/HomeCloset` | 1/1/1 | |
| `BaseUpgrade/StoreB`, `StoreC`, `HomeApartment`, `ExampleFlag` | | Exist, but nothing in UpgradR uses them. Left alone. |
| `CannedMeat` 1/1/2, `OldMeat` 0/0/2 | | Unknown (NPC or merchant state?). Left alone. |
| `DefaultCosmeticsGranted` | 0/0/1 | Set by the game |
| **`CheatA`**, **`IsAFilthyCheater`** | | **Cheat markers. Never set them.** |

Always-available loadouts: Hunter, Scavenger, Procedural ("Randomized"), Naked (`FLoadout_99_Naked`, renumbered from 3 in the Dec 4 update).

## Inventory (`Inventory.json.gz`)

```
{"Version":0,"Data":{"InventoryPages":[ PAGE, ... ],"DumpQueue":[]}}
PAGE = {"gridSize":[12,8],"items":[ ITEM, ... ],"Version":0}
ITEM = {"contents":{"Objects":[OBJ, ...],"Affixments":[],"GridSize":[w,h],"Version":0},
        "rectMin":[x,y],"rectSize":[w,h],"position":[..3 floats],"rotation":[..4 floats]}
OBJ  = {"ItemDef":ref,"Transform":{"Position":[0.0,0.0,0.0],"Rotation":[0.0,0.0,0.0,1.0]},
        "InstanceSeed":<random int32>,"Components":[COMPONENT, ...]}
```

- **Pages:** 12×8 cells. There are 13 pages now, and extra pages beyond the upgrade's count load fine.
- **Stored size:** `rectSize` is the footprint the game stored. It can differ from the catalog grid size for items the game placed itself (for example AKM stored as 5×3, catalog 5×2). When checking how much space is taken on existing pages, use the stored `rectSize`.
- **New items:** the template the game accepted uses catalog `w`/`h` for both `GridSize` and `rectSize`, and rotation `[0.0,0.0,0.0,0.0]`.
- **One item, several objects:** an item's `contents.Objects` can hold more than one object. A gun with its inserted mag and a suppressor is `[gun, mag, suppressor]`, with `Affixments: [{"ObjectIndices":[0,1,2],"IsMultiGrab":false}]`. A grabbed pile of loose rounds is several round objects with `IsMultiGrab: true`. A loose round's component is `{"Id":"Main","State":{"Fired":false,"Version":0}}`.
- **Null states:** some components have `"State": null`.
- **Guns with `LoadedRounds`:** tube and internal-mag guns (e.g. `M24A1`, `Model37`) also have a `Magazine` component with `LoadedRounds`. Their catalog capacity isn't a round count, so refill skips them (it only fills type-2 containers).
- **The raw file is one line of compact JSON** (no whitespace).

**Loaded box magazine:** for containers whose prefab component list is exactly `["Magazine"]` or `["Main"]`:
```
{"Id":"Magazine","State":{"LoadedRounds":[{"ItemDef":round,"Fired":false} × capacity],
 "ConnectedCompoundMagazineIndices":[],"Version":0}}
```
The save format of speedloaders (`RevolverSpeedloader`), stripper clips (`StripperClip`) and coupled mags (`Magazine1/2…`) is unknown, so they're added empty. Tube and internal magazines store a tube length, not a round count; don't fill those.

**Ammo box:** `ItemDef` `extref://footlong.base/Item/AmmoBox`, rotation `[0.50000006,-0.50000006,0.49999997,-0.49999997]`:
```
{"Id":"box","State":{"contents":roundRef,"contentsQuantity":50,"purchased":false,"Version":0}}
```
Use 25 for shotgun shells (the round ID contains `GA_`).

## CHIP (SpawnR blueprints)

`Module_CHIP` is a hidden 3×2 item. Inserting it in the hub uploads its blueprints to the SpawnR spawner. **It isn't used up:** the 526-item CHIP from Nov 22 was still in the inventory (page 1) on Dec 13.
```
"Components":[{"Id":"CHIP","State":{"StoredItems":[ref, ...],"StoredApps":[],"Version":0}}]
```
`StoredItems` is a list of plain item refs; that's the format the game re-saved. A CHIP with 526 items unlocked everything on Nov 22. The app's **Add a blueprint CHIP** button makes one from the current catalog: 547 items in 20261210B. That's 29 more, plus a few renamed targets. The uploaded-blueprint list itself is in private storage and can't be read.

## Item catalog (`Resources/catalog.json`)

Built by `tools/make_catalog.py`: `{"version":1,"gameVersion":"20261210B","items":[...],"challenges":[{id,type,bronze,silver,gold,targetTime}],"scannables":[ref]}`. Each item has `id, name, w, h, type, hidden, folder, folderPath`. Containers also have `capacity, defaultRound, containerType, roundTypes, components`. Guns also have `containers, gunDefaultRounds, gunRoundTypes`.

**`type` (`_itemType`) values:**

| Value | Meaning |
|---|---|
| 1 | gun |
| 2 | container (mag, clip, speedloader) |
| 4 | round |
| 8 and 40 | attachments |
| others | 16, 32, 64, 128, 144, 512: explosives, melee, wearables, props, sosig items. Not mapped exactly. |

**Spawner filter:** `!hidden && folder != "" && type != null && !folderPath.contains("DevTool")`, excluding `SimpleGun` (a dev test gun). That's 547 items in 20261210B, including 58 player guns.
