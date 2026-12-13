import Foundation

/// Everything here was confirmed from the game data (build 20261210B) or from saves the game itself wrote.
enum Game {
    static let package = "com.rustltd.h3vr2"
    static let saveRoot = "/sdcard/Android/data/com.rustltd.h3vr2/files/SaveData"
    static func saveDir(_ profile: String) -> String { "\(saveRoot)/\(profile)/footlong.base" }
    static let flagPrefix = "extref://footlong.base/FacilityFlag/"

    static let topOffMoney = 999_999
    /// Meat/Metal/Mustard cap at capacity upgrade level 10 (level 0 is 500).
    static let materialCap = 30_000
    static let capacityFlags = ["BaseUpgrade/MeatCapacity", "BaseUpgrade/MetalCapacity", "BaseUpgrade/MustardCapacity"]

    /// Files the editor changes (Inventory only ever gets new pages appended).
    static let editableFiles = ["Economy", "Experience", "Flags", "Inventory"]
    /// Flags that exist in the game data but aren't on the Unlocks page on purpose (see docs/SAVE_FORMAT.md).
    static let otherKnownFlags = ["DefaultCosmeticsGranted", "CannedMeat", "OldMeat", "BaseUpgrade/StoreB", "BaseUpgrade/StoreC",
                                  "BaseUpgrade/HomeApartment", "BaseUpgrade/ExampleFlag"]
    /// Game builds are named like 20261210B.
    static func looksLikeVersion(_ v: String) -> Bool { v.wholeMatch(of: #/\d{8}\w*/#) != nil }
    static let allFiles = ["Challenges", "Cosmetics", "Economy", "Experience", "FacilityPrefs", "FacilityRunHistory", "Flags",
                           "HubItemsAutosave", "Inventory", "Meatmas2026", "PlayerHubState", "PlayStats", "ScanData",
                           "Settings", "Stores", "WorkOrders"]
}

struct KnownFlag: Identifiable, Hashable {
    let name: String      // part after FacilityFlag/
    let label: String
    let max: Int
    var id: String { name }
    var key: String { Game.flagPrefix + name }
}

struct FlagGroup: Identifiable {
    let title: String
    let note: String
    let flags: [KnownFlag]
    var id: String { title }
}

enum KnownFlags {
    static let groups: [FlagGroup] = [
        FlagGroup(title: "Loadouts", note: "Facility loadouts. Hunter, Scavenger, Procedural and Naked are always available.", flags: [
            KnownFlag(name: "LoadoutUnlock_1_Maintence", label: "Maintenance", max: 1),
            KnownFlag(name: "LoadoutUnlock_2_Sentry", label: "Sentry", max: 1),
            KnownFlag(name: "LoadoutUnlock_3_Noisemaker", label: "Noisemaker (added Dec 4)", max: 1),
        ]),
        FlagGroup(title: "Levels", note: "Facility levels. Bunker 6 Bridge has no unlock flag.", flags: [
            KnownFlag(name: "LevelUnlock_Bunker_1_InfectedReach", label: "Bunker 1 – Infected Reach", max: 1),
            KnownFlag(name: "LevelUnlock_Bunker_2_Offices", label: "Bunker 2 – Offices", max: 1),
            KnownFlag(name: "LevelUnlock_Bunker_3_Warehouses", label: "Bunker 3 – Warehouses", max: 1),
            KnownFlag(name: "LevelUnlock_Bunker_4_Habs", label: "Bunker 4 – Habs", max: 1),
            KnownFlag(name: "LevelUnlock_Bunker_5_Stilts", label: "Bunker 5 – Stilts", max: 1),
        ]),
        FlagGroup(title: "Merchants", note: "Merchant discovery. 1 is the default, 2 is the maximum.", flags: [
            KnownFlag(name: "FoundMerchant_0_StarterMeat", label: "Starter Meat", max: 2),
            KnownFlag(name: "FoundMerchant_1_PocketMeat", label: "Pocket Meat", max: 2),
            KnownFlag(name: "FoundMerchant_2_FashionMeat", label: "Fashion Meat", max: 2),
            KnownFlag(name: "FoundMerchant_3_HoardingMeat", label: "Hoarding Meat", max: 2),
        ]),
        FlagGroup(title: "Base upgrades (UpgradR)", note: "Capacity level 10 raises the Meat/Metal/Mustard cap from 500 to 30,000.", flags: [
            KnownFlag(name: "BaseUpgrade/MeatCapacity", label: "Meat capacity", max: 10),
            KnownFlag(name: "BaseUpgrade/MetalCapacity", label: "Metal capacity", max: 10),
            KnownFlag(name: "BaseUpgrade/MustardCapacity", label: "Mustard capacity", max: 10),
            KnownFlag(name: "BaseUpgrade/InventoryCapacity", label: "Inventory capacity", max: 5),
            KnownFlag(name: "BaseUpgrade/ExtractCapacity", label: "Extract capacity", max: 10),
            KnownFlag(name: "BaseUpgrade/RecyclerEfficiency", label: "Recycler efficiency", max: 10),
            KnownFlag(name: "BaseUpgrade/StoreA", label: "Store discount", max: 5),
            KnownFlag(name: "BaseUpgrade/HomeCloset", label: "Home closet", max: 1),
        ]),
    ]
    static var all: [KnownFlag] { groups.flatMap(\.flags) }
    /// Flags that should never be set: the in-game cheat marker.
    static let dangerous = ["IsAFilthyCheater", "CheatA"]
}
