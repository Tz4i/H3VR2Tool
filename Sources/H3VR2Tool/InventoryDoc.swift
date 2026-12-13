import Foundation

/// Points at one item: page and position in that page's `items` list (both 0-based).
struct InvRef: Hashable, Comparable {
    let page: Int
    let index: Int
    static func < (a: InvRef, b: InvRef) -> Bool { (a.page, a.index) < (b.page, b.index) }
}

/// One object inside an inventory item (an item can hold a gun plus its inserted mag and suppressor, or a pile of loose rounds).
struct InvObject: Hashable {
    enum Kind: String { case gun, mag, round, ammoBox, attachment, chip, other }
    let def: String
    let name: String
    let kind: Kind
    var rounds: Int?          // box mags: rounds loaded now
    var capacity: Int?        // box mags: catalog capacity
    var boxQty: Int?          // ammo box: rounds inside
    var boxRound: String?     // ammo box: round name
    var boxRoundId: String?   // ammo box: round id
    var chipCount: Int?       // CHIP: blueprints stored
}

struct InvItem: Identifiable, Hashable {
    let ref: InvRef
    let x: Int, y: Int, w: Int, h: Int
    let objects: [InvObject]
    let seed: Int?
    var id: InvRef { ref }

    var main: InvObject? { objects.first }
    var kind: InvObject.Kind {
        if objects.contains(where: { $0.kind == .gun }) { return .gun }
        return main?.kind ?? .other
    }
    var title: String {
        guard let m = main else { return "Empty item" }
        if objects.count > 1, objects.allSatisfy({ $0.kind == .round }) { return "\(objects.count) loose rounds" }
        if let gun = objects.first(where: { $0.kind == .gun }) { return gun.name }
        if m.kind == .ammoBox { return "Ammo box: \(m.boxRound ?? "empty")" }
        return m.name
    }
    /// Fits a one-cell-wide tile: the colour already says what kind of thing it is.
    var shortTitle: String {
        if objects.count > 1, objects.allSatisfy({ $0.kind == .round }) { return "\(objects.count) rounds" }
        if let m = main, m.kind == .ammoBox { return m.boxRound ?? "Empty box" }
        return title
    }
    /// Mag fill or ammo box count, for the grid.
    var fill: (have: Int, of: Int)? {
        if let m = main, m.kind == .ammoBox, let q = m.boxQty { return (q, InventoryDoc.boxTarget(m.boxRoundId ?? "")) }
        if let mag = objects.first(where: { $0.kind == .mag && $0.capacity != nil }), let r = mag.rounds, let c = mag.capacity { return (r, c) }
        return nil
    }
    func matches(_ q: String) -> Bool {
        objects.contains { $0.name.localizedCaseInsensitiveContains(q) || $0.def.localizedCaseInsensitiveContains(q)
            || ($0.boxRound?.localizedCaseInsensitiveContains(q) ?? false) }
    }
}

/// What a refill would change.
struct RefillTarget: Hashable {
    enum Action: Hashable { case mag(add: Int, round: String), box(from: Int, to: Int) }
    let page: Int, item: Int, object: Int, component: Int
    let action: Action
    let label: String
    var ref: InvRef { InvRef(page: page, index: item) }
}

struct PatchResult {
    let newText: Data
    let newRoot: [String: Any]
    let summary: String
}

enum InventoryDoc {
    enum Err: LocalizedError {
        case msg(String)
        var errorDescription: String? { if case .msg(let s) = self { return s }; return nil }
    }

    /// Ammo boxes refill to 50 rounds, or 25 for shotgun shells (same rule as when the app adds a box).
    static func boxTarget(_ round: String) -> Int { round.contains("GA_") ? 25 : 50 }

    static func pages(_ root: [String: Any]) -> [[String: Any]]? {
        (root["Data"] as? [String: Any])?["InventoryPages"] as? [[String: Any]]
    }

    // MARK: reading

    static func items(_ root: [String: Any], catalog: Catalog?) -> [[InvItem]] {
        guard let pages = pages(root) else { return [] }
        return pages.enumerated().map { pi, page in
            (page["items"] as? [[String: Any]] ?? []).enumerated().map { ii, it in
                let contents = it["contents"] as? [String: Any] ?? [:]
                let objs = (contents["Objects"] as? [[String: Any]] ?? []).map { object($0, catalog: catalog) }
                let rm = it["rectMin"] as? [Int] ?? [0, 0], rs = it["rectSize"] as? [Int] ?? [1, 1]
                let seed = (contents["Objects"] as? [[String: Any]])?.first?["InstanceSeed"] as? Int
                return InvItem(ref: InvRef(page: pi, index: ii), x: rm[safe: 0] ?? 0, y: rm[safe: 1] ?? 0,
                               w: rs[safe: 0] ?? 1, h: rs[safe: 1] ?? 1, objects: objs, seed: seed)
            }
        }
    }

    static func object(_ o: [String: Any], catalog: Catalog?) -> InvObject {
        let def = o["ItemDef"] as? String ?? "?"
        let c = catalog?.byId[def]
        let short = def.components(separatedBy: "/").last ?? def
        let comps = o["Components"] as? [[String: Any]] ?? []
        let kind: InvObject.Kind
        if def == Catalog.ammoBoxId { kind = .ammoBox }
        else if def == Catalog.chipId { kind = .chip }
        else if let t = c?.type {
            switch t { case 1: kind = .gun; case 2: kind = .mag; case 4: kind = .round; case 8, 40: kind = .attachment; default: kind = .other }
        } else { kind = .other }
        var obj = InvObject(def: def, name: c?.name ?? short, kind: kind)
        if let comp = c?.loadableComponent,
           let st = comps.first(where: { $0["Id"] as? String == comp })?["State"] as? [String: Any],
           let lr = st["LoadedRounds"] as? [Any] {
            obj.rounds = lr.count; obj.capacity = c?.capacity
        }
        if kind == .ammoBox, let st = comps.first(where: { $0["Id"] as? String == "box" })?["State"] as? [String: Any] {
            obj.boxQty = st["contentsQuantity"] as? Int
            if let r = st["contents"] as? String, !r.isEmpty {
                obj.boxRoundId = r
                obj.boxRound = catalog?.byId[r]?.name ?? r.components(separatedBy: "/").last
            }
        }
        if kind == .chip, let st = comps.first(where: { $0["Id"] as? String == "CHIP" })?["State"] as? [String: Any] {
            obj.chipCount = (st["StoredItems"] as? [Any])?.count
        }
        return obj
    }

    // MARK: refill plan

    /// Box mags (catalog containers whose only component is Magazine or Main) below capacity, and ammo boxes below 50/25.
    /// Tube and internal mags, stripper clips, speedloaders and coupled mags are never touched.
    static func refillPlan(_ root: [String: Any], catalog: Catalog, only: Set<InvRef>? = nil) -> [RefillTarget] {
        guard let pages = pages(root) else { return [] }
        var out: [RefillTarget] = []
        for (pi, page) in pages.enumerated() {
            for (ii, it) in (page["items"] as? [[String: Any]] ?? []).enumerated() {
                if let only, !only.contains(InvRef(page: pi, index: ii)) { continue }
                let objs = (it["contents"] as? [String: Any])?["Objects"] as? [[String: Any]] ?? []
                for (oi, o) in objs.enumerated() {
                    guard let def = o["ItemDef"] as? String else { continue }
                    let comps = o["Components"] as? [[String: Any]] ?? []
                    if def == Catalog.ammoBoxId {
                        for (ci, comp) in comps.enumerated() where comp["Id"] as? String == "box" {
                            guard let st = comp["State"] as? [String: Any], let r = st["contents"] as? String, !r.isEmpty,
                                  catalog.byId[r] != nil, let q = st["contentsQuantity"] as? Int else { continue }
                            let to = boxTarget(r)
                            if q < to {
                                out.append(RefillTarget(page: pi, item: ii, object: oi, component: ci, action: .box(from: q, to: to),
                                                        label: "Ammo box of \(catalog.byId[r]?.name ?? r): \(q) → \(to)"))
                            }
                        }
                        continue
                    }
                    guard let c = catalog.byId[def], let compId = c.loadableComponent, let cap = c.capacity else { continue }
                    for (ci, comp) in comps.enumerated() where comp["Id"] as? String == compId {
                        guard let st = comp["State"] as? [String: Any], let lr = st["LoadedRounds"] as? [[String: Any]] else { continue }
                        guard lr.count < cap else { continue }
                        // Top up with the round that's already most common in this mag (first seen wins a tie), else the mag's default.
                        var counts: [String: Int] = [:], order: [String] = []
                        for r in lr { if let d = r["ItemDef"] as? String { if counts[d] == nil { order.append(d) }; counts[d, default: 0] += 1 } }
                        let round = order.max { counts[$0]! < counts[$1]! || (counts[$0]! == counts[$1]! && order.firstIndex(of: $0)! > order.firstIndex(of: $1)!) }
                            ?? c.defaultRound
                        guard let round, catalog.byId[round] != nil else { continue }
                        out.append(RefillTarget(page: pi, item: ii, object: oi, component: ci, action: .mag(add: cap - lr.count, round: round),
                                                label: "\(c.name): \(lr.count) → \(cap) (\(catalog.byId[round]?.name ?? round))"))
                    }
                }
            }
        }
        return out
    }

    // MARK: patches

    static func roundJSON(_ id: String) -> String { "{\"ItemDef\":\(InventoryEditor.jstr(id)),\"Fired\":false}" }

    static func parseBoth(_ text: Data) throws -> (bytes: [UInt8], spans: JSpan, root: NSMutableDictionary) {
        let bytes = [UInt8](text)
        let spans = try JSONSpans.parse(bytes)
        guard let root = try JSONSerialization.jsonObject(with: text, options: [.mutableContainers]) as? NSMutableDictionary
        else { throw Err.msg("Inventory doesn't parse.") }
        return (bytes, spans, root)
    }

    /// The parsed result must equal the expected tree exactly (only the planned values changed).
    static func finish(_ bytes: [UInt8], _ edits: [ByteEdit], expected: NSDictionary, summary: String) throws -> PatchResult {
        let out = try JSONSpans.apply(edits, to: bytes)
        let data = Data(out)
        guard let newRoot = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Err.msg("Validation failed: result doesn't parse.")
        }
        guard NSDictionary(dictionary: newRoot).isEqual(to: expected as! [AnyHashable: Any]) else {
            throw Err.msg("Validation failed: the result has changes other than the planned ones. Nothing written.")
        }
        return PatchResult(newText: data, newRoot: newRoot, summary: summary)
    }

    /// Tops up mags and ammo boxes in place: inserts rounds before each mag's closing `]` and rewrites box counts.
    static func refill(_ text: Data, plan: [RefillTarget], catalog: Catalog) throws -> PatchResult {
        guard !plan.isEmpty else { throw Err.msg("Nothing to refill.") }
        let (bytes, spans, root) = try parseBoth(text)
        let oldPages = pages(root as! [String: Any]) ?? []
        var edits: [ByteEdit] = []
        for t in plan {
            let base: [Any] = ["Data", "InventoryPages", t.page, "items", t.item, "contents", "Objects", t.object, "Components", t.component, "State"]
            guard let st = spans.at(base), st.kind == .object,
                  let pagesArr = root.value(forKeyPath: "Data.InventoryPages") as? NSMutableArray,
                  let page = pagesArr[t.page] as? NSMutableDictionary, let items = page["items"] as? NSMutableArray,
                  let item = items[t.item] as? NSMutableDictionary, let objs = item.value(forKeyPath: "contents.Objects") as? NSMutableArray,
                  let obj = objs[t.object] as? NSMutableDictionary, let comps = obj["Components"] as? NSMutableArray,
                  let comp = comps[t.component] as? NSMutableDictionary, let state = comp["State"] as? NSMutableDictionary
            else { throw Err.msg("Couldn't find page \(t.page + 1) item \(t.item + 1) in the inventory text.") }
            switch t.action {
            case .mag(let add, let round):
                guard add > 0, let lr = st["LoadedRounds"], lr.kind == .array, let arr = state["LoadedRounds"] as? NSMutableArray,
                      arr.count == lr.children.count else { throw Err.msg("Mag on page \(t.page + 1) isn't where expected.") }
                let close = lr.range.upperBound - 1
                guard bytes[close] == UInt8(ascii: "]") else { throw Err.msg("Mag round list end not found.") }
                let new = Array(repeating: roundJSON(round), count: add).joined(separator: ",")
                edits.append(ByteEdit(close..<close, (lr.children.isEmpty ? "" : ",") + new))
                for _ in 0..<add { arr.add(NSMutableDictionary(dictionary: ["ItemDef": round, "Fired": false])) }
            case .box(let from, let to):
                guard let q = st["contentsQuantity"], q.kind == .number, JSONSpans.text(bytes, q) == "\(from)",
                      state["contentsQuantity"] as? Int == from
                else { throw Err.msg("Ammo box on page \(t.page + 1) isn't where expected.") }
                edits.append(ByteEdit(q.range, "\(to)"))
                state["contentsQuantity"] = to
            }
        }
        let r = try finish(bytes, edits, expected: root,
                           summary: refillSummary(plan))
        // belt and braces: same pages, same items, same places
        let newPages = pages(r.newRoot) ?? []
        guard newPages.count == oldPages.count else { throw Err.msg("Validation failed: page count changed.") }
        for (a, b) in zip(oldPages, newPages) {
            let ia = a["items"] as? [[String: Any]] ?? [], ib = b["items"] as? [[String: Any]] ?? []
            guard ia.count == ib.count else { throw Err.msg("Validation failed: item count changed.") }
            for (x, y) in zip(ia, ib) {
                guard (x["rectMin"] as? [Int]) == (y["rectMin"] as? [Int]), (x["rectSize"] as? [Int]) == (y["rectSize"] as? [Int])
                else { throw Err.msg("Validation failed: an item moved.") }
            }
        }
        for t in plan { if case .mag(_, let round) = t.action, catalog.byId[round] == nil { throw Err.msg("Validation failed: unknown round id.") } }
        return r
    }

    static func refillSummary(_ plan: [RefillTarget]) -> String {
        var mags = 0, rounds = 0, boxes = 0
        for t in plan { switch t.action { case .mag(let a, _): mags += 1; rounds += a; case .box: boxes += 1 } }
        var parts: [String] = []
        if mags > 0 { parts.append("\(mags) mag\(mags == 1 ? "" : "s") topped up (\(rounds) rounds)") }
        if boxes > 0 { parts.append("\(boxes) ammo box\(boxes == 1 ? "" : "es") refilled") }
        return parts.joined(separator: ", ")
    }

    /// Cuts items out of their pages. `expect` maps each ref to the ItemDef and InstanceSeed of its first object,
    /// so a stale selection can never delete the wrong item.
    static func remove(_ text: Data, refs: Set<InvRef>, expect: [InvRef: (def: String, seed: Int?)]) throws -> PatchResult {
        guard !refs.isEmpty else { throw Err.msg("Nothing selected.") }
        let (bytes, spans, root) = try parseBoth(text)
        guard let pageSpans = spans.at(["Data", "InventoryPages"]), let pagesArr = root.value(forKeyPath: "Data.InventoryPages") as? NSMutableArray
        else { throw Err.msg("Couldn't find the inventory pages.") }
        let oldCounts = (pagesArr as? [[String: Any]] ?? []).map { ($0["items"] as? [Any])?.count ?? 0 }
        var edits: [ByteEdit] = []
        for (p, refsOnPage) in Dictionary(grouping: refs, by: \.page) {
            guard let arr = pageSpans[p]?["items"], arr.kind == .array,
                  let page = pagesArr[p] as? NSMutableDictionary, let items = page["items"] as? NSMutableArray,
                  items.count == arr.children.count else { throw Err.msg("Page \(p + 1) not found.") }
            let idx = refsOnPage.map(\.index).sorted()
            for i in idx {
                guard i < items.count, let it = items[i] as? NSDictionary,
                      let first = (it.value(forKeyPath: "contents.Objects") as? [[String: Any]])?.first,
                      let e = expect[InvRef(page: p, index: i)], first["ItemDef"] as? String == e.def, first["InstanceSeed"] as? Int == e.seed
                else { throw Err.msg("Page \(p + 1) item \(i + 1) isn't the item you selected (the inventory changed). Reload and select again.") }
            }
            // group into runs of neighbouring indices; each run is cut with exactly one separating comma
            var runs: [(Int, Int)] = []
            for i in idx { if let last = runs.last, last.1 == i - 1 { runs[runs.count - 1].1 = i } else { runs.append((i, i)) } }
            let k = arr.children, n = k.count
            for (a, b) in runs {
                if b < n - 1 { edits.append(ByteEdit(delete: k[a].range.lowerBound..<k[b + 1].range.lowerBound)) }
                else if a > 0 { edits.append(ByteEdit(delete: k[a - 1].range.upperBound..<k[b].range.upperBound)) }
                else { edits.append(ByteEdit(delete: k[a].range.lowerBound..<k[b].range.upperBound)) }
            }
            for i in idx.reversed() { items.removeObject(at: i) }
        }
        let r = try finish(bytes, edits, expected: root, summary: "\(refs.count) item\(refs.count == 1 ? "" : "s") removed")
        let newCounts = (pages(r.newRoot) ?? []).map { ($0["items"] as? [Any])?.count ?? 0 }
        guard newCounts.count == oldCounts.count, newCounts.reduce(0, +) == oldCounts.reduce(0, +) - refs.count
        else { throw Err.msg("Validation failed: wrong number of items after removing.") }
        return r
    }
}
