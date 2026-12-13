import AppKit

/// Real-world placeholder photos for items (Resources/item_images, built by tools/fetch_item_images.py).
/// Keyed by the item's short id (the part after the last "/"). Bundled with the app; nothing is downloaded at runtime.
@MainActor
enum ItemImages {
    struct Entry: Decodable { let image: String; let tag: String }
    struct Credit: Decodable { let file: String; let page: String; let artist: String; let license: String; let licenseUrl: String }

    private static let dir: URL? = {
        let candidates = [Bundle.main.resourceURL?.appendingPathComponent("item_images"),
                          URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("../Resources/item_images"),
                          URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("../../Resources/item_images")]
        return candidates.compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("index.json").path) }
    }()
    private static let index: [String: Entry] = load("index.json") ?? [:]
    private static let credits: [String: Credit] = load("credits.json") ?? [:]
    private static var cache: [String: NSImage] = [:]

    private static func load<T: Decodable>(_ name: String) -> T? {
        guard let dir, let d = try? Data(contentsOf: dir.appendingPathComponent(name)) else { return nil }
        return try? JSONDecoder().decode(T.self, from: d)
    }

    static func key(_ itemId: String) -> String { itemId.components(separatedBy: "/").last ?? itemId }

    static func entry(_ itemId: String) -> Entry? { index[key(itemId)] }

    static func image(_ itemId: String) -> NSImage? {
        guard let e = entry(itemId), let dir else { return nil }
        if let im = cache[e.image] { return im }
        guard let im = NSImage(contentsOf: dir.appendingPathComponent(e.image)) else { return nil }
        cache[e.image] = im
        return im
    }

    static func credit(_ itemId: String) -> Credit? { entry(itemId).flatMap { credits[$0.image] } }
}

extension InvItem {
    /// Which object's photo to show: the gun in a gun item, the round in an ammo box, otherwise the first object.
    var imageId: String? {
        if let g = objects.first(where: { $0.kind == .gun }) { return g.def }
        if let m = main, m.kind == .ammoBox { return m.boxRoundId }
        return main?.def
    }
}
