import Foundation

/// One line in the "to add" list.
struct CartLine: Identifiable, Hashable {
    let id = UUID()
    var itemId: String            // item, or the round inside an ammo box
    var isAmmoBox = false
    var quantity = 1
    var loaded = true             // mags: fill with the default round
    var extraMags = 0             // guns: how many matching mags to add
    var withAmmoBox = false       // guns: one box of its default round
    var isChip = false            // blueprint CHIP holding every spawner item
}

/// Adds items to Inventory.json by inserting new pages into the original text.
/// Existing bytes are never re-serialized, so everything already in the inventory stays exactly as the game wrote it.
enum InventoryEditor {
    static let pageW = 12, pageH = 8
    static let boxRotation = "[0.50000006,-0.50000006,0.49999997,-0.49999997]"

    struct Entry { let w: Int; let h: Int; let label: String; let json: (Int, Int) -> String }

    enum Err: LocalizedError {
        case msg(String)
        var errorDescription: String? { if case .msg(let s) = self { return s }; return nil }
    }

    static func jstr(_ s: String) -> String {
        let d = try! JSONSerialization.data(withJSONObject: s, options: [.fragmentsAllowed, .withoutEscapingSlashes])
        return String(decoding: d, as: UTF8.self)
    }

    static func seed() -> Int { Int(Int32.random(in: Int32.min...Int32.max)) }

    static func itemJSON(_ id: String, w: Int, h: Int, components: String, rotation: String = "[0.0,0.0,0.0,0.0]") -> (Int, Int) -> String {
        let def = jstr(id)
        let s = seed()
        return { x, y in
            "{\"contents\":{\"Objects\":[{\"ItemDef\":\(def),\"Transform\":{\"Position\":[0.0,0.0,0.0],\"Rotation\":[0.0,0.0,0.0,1.0]},\"InstanceSeed\":\(s),\"Components\":\(components)}],\"Affixments\":[],\"GridSize\":[\(w),\(h)],\"Version\":0},\"rectMin\":[\(x),\(y)],\"rectSize\":[\(w),\(h)],\"position\":[0.0,0.0,0.0],\"rotation\":\(rotation)}"
        }
    }

    static func entry(for item: CatalogItem, loaded: Bool) -> Entry {
        var comps = "[]"
        if loaded, let comp = item.loadableComponent, let cap = item.capacity, let rnd = item.defaultRound {
            let r = "{\"ItemDef\":\(jstr(rnd)),\"Fired\":false}"
            let rounds = Array(repeating: r, count: cap).joined(separator: ",")
            comps = "[{\"Id\":\(jstr(comp)),\"State\":{\"LoadedRounds\":[\(rounds)],\"ConnectedCompoundMagazineIndices\":[],\"Version\":0}}]"
        }
        return Entry(w: item.w, h: item.h, label: item.name, json: itemJSON(item.id, w: item.w, h: item.h, components: comps))
    }

    static func ammoBox(round: String, catalog: Catalog) -> Entry {
        let qty = round.contains("GA_") ? 25 : 50
        let box = catalog.byId[Catalog.ammoBoxId]
        let w = box?.w ?? 1, h = box?.h ?? 1
        let comps = "[{\"Id\":\"box\",\"State\":{\"contents\":\(jstr(round)),\"contentsQuantity\":\(qty),\"purchased\":false,\"Version\":0}}]"
        let name = catalog.byId[round]?.name ?? round
        return Entry(w: w, h: h, label: "Ammo box (\(name))", json: itemJSON(Catalog.ammoBoxId, w: w, h: h, components: comps, rotation: boxRotation))
    }

    /// Blueprint CHIP: inserting it in the hub uploads every stored item to SpawnR (format confirmed Nov 22).
    static func chip(catalog: Catalog) throws -> Entry {
        guard let c = catalog.byId[Catalog.chipId] else { throw Err.msg("Module_CHIP isn't in the catalog.") }
        let ids = catalog.blueprintIds.map(jstr).joined(separator: ",")
        let comps = "[{\"Id\":\"CHIP\",\"State\":{\"StoredItems\":[\(ids)],\"StoredApps\":[],\"Version\":0}}]"
        return Entry(w: c.w, h: c.h, label: "Blueprint CHIP (\(catalog.blueprintIds.count) items)",
                     json: itemJSON(c.id, w: c.w, h: c.h, components: comps))
    }

    /// Expands cart lines into individual inventory entries.
    static func entries(_ cart: [CartLine], catalog: Catalog) throws -> [Entry] {
        var out: [Entry] = []
        for line in cart {
            if line.isChip {
                for _ in 0..<line.quantity { out.append(try chip(catalog: catalog)) }
                continue
            }
            if line.isAmmoBox {
                guard catalog.byId[line.itemId] != nil else { throw Err.msg("Unknown round \(line.itemId)") }
                for _ in 0..<line.quantity { out.append(ammoBox(round: line.itemId, catalog: catalog)) }
                continue
            }
            guard let item = catalog.byId[line.itemId] else { throw Err.msg("Unknown item \(line.itemId)") }
            guard item.w <= pageW, item.h <= pageH else { throw Err.msg("\(item.name) is too big for a page") }
            for _ in 0..<line.quantity {
                out.append(entry(for: item, loaded: line.loaded))
                if item.isGun {
                    if line.extraMags > 0, let mag = catalog.bestMag(for: item) {
                        for _ in 0..<line.extraMags { out.append(entry(for: mag, loaded: true)) }
                    }
                }
            }
            if item.isGun, line.withAmmoBox, let r = catalog.ammoBoxRound(for: item) {
                out.append(ammoBox(round: r.id, catalog: catalog))
            }
        }
        return out
    }

    /// First-fit packing onto fresh 12×8 pages, biggest items first.
    static func pages(_ entries: [Entry]) -> [String] {
        struct Page { var grid = Array(repeating: Array(repeating: false, count: InventoryEditor.pageW), count: InventoryEditor.pageH); var items: [String] = [] }
        var pages: [Page] = []
        let sorted = entries.enumerated().sorted { ($0.element.w * $0.element.h, -$0.offset) > ($1.element.w * $1.element.h, -$1.offset) }.map(\.element)
        func tryPlace(_ e: Entry, _ p: inout Page) -> Bool {
            for y in 0...(pageH - e.h) {
                for x in 0...(pageW - e.w) {
                    var free = true
                    outer: for j in 0..<e.h { for i in 0..<e.w where p.grid[y + j][x + i] { free = false; break outer } }
                    if free {
                        for j in 0..<e.h { for i in 0..<e.w { p.grid[y + j][x + i] = true } }
                        p.items.append(e.json(x, y)); return true
                    }
                }
            }
            return false
        }
        for e in sorted {
            var placed = false
            for i in pages.indices where tryPlace(e, &pages[i]) { placed = true; break }
            if !placed { var p = Page(); _ = tryPlace(e, &p); pages.append(p) }
        }
        return pages.map { "{\"gridSize\":[\(pageW),\(pageH)],\"items\":[\($0.items.joined(separator: ","))],\"Version\":0}" }
    }

    /// Finds the byte offset of the `]` closing Data.InventoryPages, plus whether the array is empty.
    static func pagesArrayEnd(_ b: [UInt8]) throws -> (close: Int, empty: Bool) {
        var i = 0, depth = 0
        var lastString = "", lastStringEnd = -1
        var hits: [(Int, Bool)] = []
        while i < b.count {
            let c = b[i]
            if c == UInt8(ascii: "\"") {
                var j = i + 1; var bytes: [UInt8] = []
                while j < b.count, b[j] != UInt8(ascii: "\"") {
                    if b[j] == UInt8(ascii: "\\") { bytes.append(b[j]); j += 1 }
                    bytes.append(b[j]); j += 1
                }
                lastString = String(decoding: bytes, as: UTF8.self); lastStringEnd = j
                i = j + 1; continue
            }
            if c == UInt8(ascii: "{") || c == UInt8(ascii: "[") {
                // key "InventoryPages" directly inside Data (depth 2) followed by ':' then '['
                if c == UInt8(ascii: "["), depth == 2, lastString == "InventoryPages",
                   b[(lastStringEnd + 1)..<i].allSatisfy({ $0 == UInt8(ascii: ":") || $0 == 32 || $0 == 10 || $0 == 13 || $0 == 9 }) {
                    // walk to matching close
                    var d = 0, k = i, inStr = false
                    while k < b.count {
                        let ch = b[k]
                        if inStr { if ch == UInt8(ascii: "\\") { k += 1 } else if ch == UInt8(ascii: "\"") { inStr = false } }
                        else if ch == UInt8(ascii: "\"") { inStr = true }
                        else if ch == UInt8(ascii: "[") || ch == UInt8(ascii: "{") { d += 1 }
                        else if ch == UInt8(ascii: "]") || ch == UInt8(ascii: "}") { d -= 1; if d == 0 { break } }
                        k += 1
                    }
                    let inner = b[(i + 1)..<k].filter { !($0 == 32 || $0 == 10 || $0 == 13 || $0 == 9) }
                    hits.append((k, inner.isEmpty))
                }
                depth += 1
            } else if c == UInt8(ascii: "}") || c == UInt8(ascii: "]") {
                depth -= 1
            }
            i += 1
        }
        guard hits.count == 1 else { throw Err.msg("Couldn't find the inventory page list (found \(hits.count)); nothing written.") }
        return hits[0]
    }

    struct Result {
        let newText: Data
        let newRoot: [String: Any]
        let pagesBefore: Int
        let pagesAdded: Int
        let itemsAdded: Int
        let labels: [String]
    }

    /// Builds the new Inventory text and validates it against the original.
    static func add(_ cart: [CartLine], toInventoryJSON original: Data, catalog: Catalog) throws -> Result {
        let list = try entries(cart, catalog: catalog)
        guard !list.isEmpty else { throw Err.msg("Nothing to add.") }
        let newPages = pages(list)
        let bytes = [UInt8](original)
        let (close, empty) = try pagesArrayEnd(bytes)
        let insert = (empty ? "" : ",") + newPages.joined(separator: ",")
        var out = Data(bytes[0..<close]); out.append(Data(insert.utf8)); out.append(Data(bytes[close...]))

        // ---- validation ----
        guard let oldRoot = try JSONSerialization.jsonObject(with: original) as? [String: Any],
              let newRoot = try JSONSerialization.jsonObject(with: out) as? [String: Any],
              let oldData = oldRoot["Data"] as? [String: Any], let newData = newRoot["Data"] as? [String: Any],
              let oldPages = oldData["InventoryPages"] as? [[String: Any]], let allPages = newData["InventoryPages"] as? [[String: Any]]
        else { throw Err.msg("Validation failed: result doesn't parse as an inventory.") }
        guard NSDictionary(dictionary: oldRoot.filter { $0.key != "Data" }).isEqual(to: newRoot.filter { $0.key != "Data" }),
              NSDictionary(dictionary: oldData.filter { $0.key != "InventoryPages" }).isEqual(to: newData.filter { $0.key != "InventoryPages" })
        else { throw Err.msg("Validation failed: something other than the page list changed.") }
        guard allPages.count == oldPages.count + newPages.count,
              NSArray(array: Array(allPages.prefix(oldPages.count))).isEqual(to: oldPages)
        else { throw Err.msg("Validation failed: existing pages changed.") }
        var added = 0
        for page in allPages.dropFirst(oldPages.count) {
            var grid = Array(repeating: Array(repeating: false, count: pageW), count: pageH)
            for it in page["items"] as? [[String: Any]] ?? [] {
                guard let rm = it["rectMin"] as? [Int], let rs = it["rectSize"] as? [Int], rm.count == 2, rs.count == 2,
                      rm[0] >= 0, rm[1] >= 0, rm[0] + rs[0] <= pageW, rm[1] + rs[1] <= pageH
                else { throw Err.msg("Validation failed: item outside its page.") }
                for j in 0..<rs[1] { for i in 0..<rs[0] {
                    if grid[rm[1] + j][rm[0] + i] { throw Err.msg("Validation failed: overlapping items.") }
                    grid[rm[1] + j][rm[0] + i] = true
                } }
                let objs = (it["contents"] as? [String: Any])?["Objects"] as? [[String: Any]] ?? []
                for o in objs {
                    guard let def = o["ItemDef"] as? String, catalog.byId[def] != nil else { throw Err.msg("Validation failed: unknown item id.") }
                    for c in o["Components"] as? [[String: Any]] ?? [] {
                        let st = c["State"] as? [String: Any] ?? [:]
                        for r in st["LoadedRounds"] as? [[String: Any]] ?? [] {
                            guard let rd = r["ItemDef"] as? String, catalog.byId[rd] != nil else { throw Err.msg("Validation failed: unknown round id.") }
                        }
                        if let box = st["contents"] as? String, catalog.byId[box] == nil { throw Err.msg("Validation failed: unknown ammo box round.") }
                        for s in st["StoredItems"] as? [Any] ?? [] {
                            guard let sid = s as? String, catalog.byId[sid] != nil else { throw Err.msg("Validation failed: unknown blueprint id on CHIP.") }
                        }
                    }
                }
                added += 1
            }
        }
        guard added == list.count else { throw Err.msg("Validation failed: expected \(list.count) new items, found \(added).") }
        return Result(newText: out, newRoot: newRoot, pagesBefore: oldPages.count, pagesAdded: newPages.count,
                      itemsAdded: added, labels: list.map(\.label))
    }
}
