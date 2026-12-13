import Foundation

struct CatalogItem: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let w: Int
    let h: Int
    let type: Int?
    let hidden: Bool
    let folder: String
    let folderPath: String
    var capacity: Int?
    var defaultRound: String?
    var containerType: String?
    var roundTypes: [String]?
    var containers: [String]?
    var gunDefaultRounds: [String]?
    var gunRoundTypes: [String]?
    var components: [String]?

    var shortId: String { id.components(separatedBy: "/").last ?? id }
    var isGun: Bool { type == 1 }
    var isContainer: Bool { type == 2 }
    var isRound: Bool { type == 4 }
    /// Box mags we know how to fill: a single "Magazine" or "Main" component.
    var loadableComponent: String? {
        guard isContainer, let c = components, c.count == 1, c[0] == "Magazine" || c[0] == "Main",
              (capacity ?? 0) > 0, defaultRound != nil else { return nil }
        return c[0]
    }
    /// "Firearms/Pistol" style category from the spawner folder path.
    var category: String {
        let p = folderPath.replacingOccurrences(of: "ItemSpawnerFolder/", with: "")
        return p == "ItemSpawnerFolder" ? "Misc" : p
    }
}

struct ChallengeDef: Decodable, Hashable {
    let id: String
    let gold: Int?
}

struct CatalogFile: Decodable {
    let version: Int
    let gameVersion: String?
    let items: [CatalogItem]
    var challenges: [ChallengeDef]?
    var scannables: [String]?
}

final class Catalog {
    let items: [CatalogItem]
    let byId: [String: CatalogItem]
    let gameVersion: String
    /// What the item spawner shows (the same filter the working SpawnR CHIP used).
    let spawnable: [CatalogItem]
    let categories: [String]
    let rounds: [CatalogItem]
    /// IPSC stage challenges (the ones whose save format is known: Scores/Medals keyed by name + one digit).
    let ipscChallenges: [ChallengeDef]
    let scannables: [String]
    static let ammoBoxId = "extref://footlong.base/Item/AmmoBox"
    static let chipId = "extref://footlong.base/Module_CHIP"

    init(file: CatalogFile) {
        items = file.items
        byId = Dictionary(file.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        gameVersion = file.gameVersion ?? "?"
        spawnable = file.items.filter { !$0.hidden && !$0.folder.isEmpty && $0.type != nil && !$0.folderPath.contains("DevTool") && !$0.id.hasSuffix("/SimpleGun") }
            .sorted { ($0.category, $0.name) < ($1.category, $1.name) }
        categories = Array(Set(spawnable.map(\.category))).sorted()
        rounds = spawnable.filter(\.isRound)
        ipscChallenges = (file.challenges ?? []).filter { $0.id.hasPrefix("IPSC") && ($0.gold ?? 0) > 0 }
        scannables = file.scannables ?? []
    }

    /// Everything to put on a blueprint CHIP: every item the spawner shows.
    var blueprintIds: [String] { spawnable.map(\.id) }

    static func load(from url: URL? = nil) -> Catalog? {
        let candidates = [url,
                          Bundle.main.url(forResource: "catalog", withExtension: "json"),
                          URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
                              .appendingPathComponent("../Resources/catalog.json"),
                          // bare binary in .build/release during development
                          URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
                              .appendingPathComponent("../../Resources/catalog.json")].compactMap { $0 }
        for u in candidates {
            if let d = try? Data(contentsOf: u), let f = try? JSONDecoder().decode(CatalogFile.self, from: d) {
                return Catalog(file: f)
            }
        }
        return nil
    }

    /// The magazine to pair with a gun: matching container type and cartridge, default round preferred,
    /// regular-size (≤35) preferred over drums, no coupled mags.
    func bestMag(for gun: CatalogItem) -> CatalogItem? {
        guard let types = gun.containers, !types.isEmpty else { return nil }
        let typeSet = Set(types)
        var c = items.filter { $0.isContainer && $0.containerType.map(typeSet.contains) == true && !$0.id.contains("Coupled") }
        let visible = c.filter { !$0.hidden }
        if !visible.isEmpty { c = visible }
        if let rt = gun.gunRoundTypes?.first {
            let f = c.filter { $0.roundTypes?.contains(rt) == true }; if !f.isEmpty { c = f }
        }
        if let dr = gun.gunDefaultRounds?.first {
            let f = c.filter { $0.defaultRound == dr }; if !f.isEmpty { c = f }
        }
        let small = c.filter { ($0.capacity ?? 0) <= 35 }; if !small.isEmpty { c = small }
        return c.max { a, b in
            let ka = (a.capacity ?? 0, a.id.contains("FDE") ? 0 : 1, -a.id.count)
            let kb = (b.capacity ?? 0, b.id.contains("FDE") ? 0 : 1, -b.id.count)
            return ka < kb
        }
    }

    func ammoBoxRound(for gun: CatalogItem) -> CatalogItem? {
        gun.gunDefaultRounds?.first.flatMap { byId[$0] }
    }
}
