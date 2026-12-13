import Foundation

/// `H3VR2Tool --selftest <dir with Economy.json.gz & Flags.json.gz> <out dir>`
/// Runs the real decode → transform → encode path offline, no headset needed.
enum SelfTest {
    static func run() {
        let args = CommandLine.arguments
        if let j = args.firstIndex(of: "--selftest-inv"), args.count > j + 3 { runInventory(args[j + 1], args[j + 2], args[j + 3]); return }
        if let j = args.firstIndex(of: "--selftest-refill"), args.count > j + 3 { runRefill(args[j + 1], args[j + 2], args[j + 3]); return }
        guard let i = args.firstIndex(of: "--selftest"), args.count > i + 2 else {
            print("usage: --selftest <inDir> <outDir>"); return
        }
        let inDir = URL(fileURLWithPath: args[i + 1]), outDir = URL(fileURLWithPath: args[i + 2])
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        let cases: [(String, String, (inout [String: Any]) -> Bool)] = [
            ("Economy", "topoff", Transforms.topOffEconomy),
            ("Flags", "topoff", Transforms.topOffFlags),
            ("Flags", "unlockall", Transforms.unlockAll),
            ("Experience", "roundtrip", { _ in true }),
        ]
        for (name, label, t) in cases {
            do {
                let gz = try Data(contentsOf: inDir.appendingPathComponent("\(name).json.gz"))
                var root = try GzipJSON.decode(gz)
                var data = root["Data"] as! [String: Any]
                let changed = t(&data)
                root["Data"] = data
                let out = try GzipJSON.encode(root)
                let back = try GzipJSON.decode(out)
                let same = NSDictionary(dictionary: back).isEqual(to: root)
                try out.write(to: outDir.appendingPathComponent("\(name).\(label).json.gz"))
                print("\(name) \(label): changed=\(changed) roundtrip=\(same ? "OK" : "MISMATCH") bytes=\(out.count)")
            } catch {
                print("\(name) \(label): ERROR \(error.localizedDescription)")
            }
        }
    }

    /// --selftest-refill <Inventory.json (plain)> <catalog.json> <outDir>
    /// Plans and applies a full refill and a two-item removal offline, writing refill.json and remove.json.
    static func runRefill(_ inPath: String, _ catPath: String, _ outDir: String) {
        guard let catalog = Catalog.load(from: URL(fileURLWithPath: catPath)) else { print("catalog load failed"); return }
        let out = URL(fileURLWithPath: outDir)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        do {
            let text = try Data(contentsOf: URL(fileURLWithPath: inPath))
            let t0 = Date()
            let spans = try JSONSpans.parse([UInt8](text))
            print("span scan OK in \(Int(Date().timeIntervalSince(t0) * 1000)) ms, \(spans.at(["Data", "InventoryPages"])?.children.count ?? -1) pages")
            guard let root = try JSONSerialization.jsonObject(with: text) as? [String: Any] else { print("parse failed"); return }
            let items = InventoryDoc.items(root, catalog: catalog)
            print("items per page:", items.map(\.count))
            let plan = InventoryDoc.refillPlan(root, catalog: catalog)
            for t in plan { print("  p\(t.page + 1) i\(t.item + 1) o\(t.object) c\(t.component):", t.label) }
            let r = try InventoryDoc.refill(text, plan: plan, catalog: catalog)
            try r.newText.write(to: out.appendingPathComponent("refill.json"))
            print("REFILL OK:", r.summary, "bytes \(text.count) -> \(r.newText.count)")
            // second pass must find nothing left to do
            let again = InventoryDoc.refillPlan(r.newRoot, catalog: catalog)
            print("plan after refill:", again.count, "targets")
            // selection-limited refill
            if let first = plan.first {
                let sel = InventoryDoc.refillPlan(root, catalog: catalog, only: [first.ref])
                print("selection-only plan for p\(first.page + 1) i\(first.item + 1):", sel.map(\.label))
            }
            // removal: the last item on the last page, plus the first item on page 1
            let lastPage = items.count - 1
            let picks = [InvRef(page: 0, index: 0), InvRef(page: lastPage, index: items[lastPage].count - 1)]
            var expect: [InvRef: (def: String, seed: Int?)] = [:]
            for p in picks { let it = items[p.page][p.index]; expect[p] = (it.main?.def ?? "", it.seed); print("  remove", p, it.title) }
            let rm = try InventoryDoc.remove(text, refs: Set(picks), expect: expect)
            try rm.newText.write(to: out.appendingPathComponent("remove.json"))
            print("REMOVE OK:", rm.summary, "bytes \(text.count) -> \(rm.newText.count)")
            // a stale selection must be refused
            var wrong = expect; wrong[picks[0]] = ("extref://footlong.base/Nope", 1)
            do { _ = try InventoryDoc.remove(text, refs: [picks[0]], expect: wrong); print("STALE CHECK FAILED: removal went through") }
            catch { print("stale selection refused OK:", error.localizedDescription) }
        } catch { print("ERROR", error.localizedDescription) }
    }

    /// --selftest-inv <Inventory.json (plain)> <catalog.json> <out.json>
    static func runInventory(_ inPath: String, _ catPath: String, _ outPath: String) {
        guard let catalog = Catalog.load(from: URL(fileURLWithPath: catPath)) else { print("catalog load failed"); return }
        let ids = ["extref://footlong.base/SterlingMk7", "extref://footlong.base/Vz61Skorpion", "extref://footlong.base/AKM",
                   "extref://footlong.base/Mossberg590", "extref://footlong.base/SterlingStandardMagazine"]
        var cart: [CartLine] = []
        for id in ids where catalog.byId[id] != nil {
            var l = CartLine(itemId: id)
            if catalog.byId[id]!.isGun { l.extraMags = 3; l.withAmmoBox = true }
            cart.append(l)
        }
        cart.append(CartLine(itemId: "extref://footlong.base/Round_9x19mm_FMJ_115gr", isAmmoBox: true, quantity: 2))
        cart.append(CartLine(itemId: Catalog.chipId, isChip: true))
        for g in catalog.spawnable where g.isGun { print("gun", g.shortId, "->", catalog.bestMag(for: g)?.shortId ?? "-", "| box", catalog.ammoBoxRound(for: g)?.shortId ?? "-") }
        do {
            let d = try Data(contentsOf: URL(fileURLWithPath: inPath))
            let r = try InventoryEditor.add(cart, toInventoryJSON: d, catalog: catalog)
            try r.newText.write(to: URL(fileURLWithPath: outPath))
            print("OK pagesBefore=\(r.pagesBefore) added pages=\(r.pagesAdded) items=\(r.itemsAdded)")
            print(r.labels.joined(separator: " | "))
        } catch { print("ERROR", error.localizedDescription) }
    }
}
