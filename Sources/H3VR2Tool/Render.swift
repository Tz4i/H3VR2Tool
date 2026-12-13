import SwiftUI
import AppKit

/// `H3VR2Tool --render <dir>`: draws key views to PNGs with sample data (for design review without screen capture).
enum RenderCheck {
    @MainActor static func run(_ dir: String) {
        let m = Model.shared
        m.money = 999_999; m.meat = 30_000; m.metal = 18_250; m.mustard = 4_120; m.xp = 500_000
        m.original = ([999_999, 30_000, 12_000, 4_120], 500_000, [:])
        m.flags = [KnownFlags.groups[3].flags[0].key: 10, KnownFlags.groups[3].flags[3].key: 3, KnownFlags.groups[3].flags[7].key: 1]
        m.loaded = true
        m.devices = [Device(serial: "1WMHH000000000", state: "device", model: "Quest_3S")]
        m.selectedSerial = "1WMHH000000000"; m.gameRunning = false; m.gameVersion = "20261210B"; m.battery = "82%"
        func save<V: View>(_ name: String, _ size: CGSize, _ v: V) {
            let r = ImageRenderer(content: v.environment(m).frame(width: size.width, height: size.height).background(Theme.base)
                .environment(\.colorScheme, .dark))
            r.scale = 2
            if let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
                print("wrote", name)
            }
        }
        save("splash_mid", CGSize(width: 940, height: 600), SplashView(phase: 0.45))
        save("splash_full", CGSize(width: 940, height: 600), SplashView(phase: 1))
        save("resources", CGSize(width: 760, height: 620), VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Resources", subtitle: "Money, materials and XP in your save")
            VStack(alignment: .leading, spacing: 18) {
                TopOffCrate()
                VStack(spacing: 0) {
                    CurrencyRow(name: "Money", icon: "dollarsign", color: Theme.okGreen, value: .constant(999_999), original: 999_999)
                    Divider().overlay(Theme.line)
                    CurrencyRow(name: "Meat", icon: "fork.knife", color: Theme.meat, value: .constant(30_000), original: 30_000, cap: 30_000)
                    Divider().overlay(Theme.line)
                    CurrencyRow(name: "Metal", icon: "gearshape.2.fill", color: Theme.metal, value: .constant(18_250), original: 12_000, cap: 30_000)
                }
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line, lineWidth: 1))
                SaveBar()
            }.padding(.horizontal, 22)
            Spacer()
        })
        save("unlocks", CGSize(width: 760, height: 470), VStack { UnlockGroupPanel(group: KnownFlags.groups[3]).padding(22); Spacer() })
        m.goldCount = 15; m.scannedCount = 44
        save("progress", CGSize(width: 760, height: 200), VStack { ProgressPanel().padding(22); Spacer() })
        save("sidebar_card", CGSize(width: 220, height: 130), HeadsetCard().padding(10))

        // Inventory page from a real (unzipped) inventory: --render <dir> <Inventory.json>
        if let i = CommandLine.arguments.firstIndex(of: "--render"), CommandLine.arguments.count > i + 2,
           let text = try? Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[i + 2])),
           let root = try? JSONSerialization.jsonObject(with: text) as? [String: Any] {
            m.inventoryText = text
            m.invItems = InventoryDoc.items(root, catalog: m.catalog)
            m.inventoryItems = m.invItems.reduce(0) { $0 + $1.count }
            m.invRefillPlan = m.catalog.map { InventoryDoc.refillPlan(root, catalog: $0) } ?? []
            m.invPage = 0
            m.invSelection = [InvRef(page: 0, index: 9), InvRef(page: 0, index: 17)]
            save("inventory", CGSize(width: 1000, height: 640), InventoryView())
            m.invSearch = "SCAR"
            save("inventory_search", CGSize(width: 1000, height: 640), InventoryView())
            m.invSearch = "SCAR"
            save("inv_pages", CGSize(width: 700, height: 50), PageButtons().padding(8))
            m.invSearch = ""
            save("inv_side", CGSize(width: 330, height: 640), VStack(spacing: 14) { RefillPanel(); SelectionPanel(); Spacer() })
            m.invSearch = ""; m.invSelection = []; m.invPage = 1
            save("inventory_p2", CGSize(width: 1000, height: 640), InventoryView())
        }
        m.lastSeenVersion = "20261210B"; m.gameVersion = "20261218A"
        m.flags = [Game.flagPrefix + "LoadoutUnlock_4_Something": 0, Game.flagPrefix + "CannedMeat": 1]
        m.headsetFiles = ["Economy", "Inventory", "NewThing2027"]
        save("update_banner", CGSize(width: 900, height: 90), VStack { GameUpdatedBanner(); Spacer() })
        save("update_section", CGSize(width: 700, height: 420), Form { GameUpdateSection() }.formStyle(.grouped).themedScroll())
        m.loadBackups()
        save("snapshots", CGSize(width: 900, height: 560), SnapshotsView())
        if let snap = m.snapshots.first {
            m.snapshotDiffs[snap.url] = [SnapshotDiff(name: "Economy", status: .changed), SnapshotDiff(name: "Inventory", status: .changed),
                                         SnapshotDiff(name: "Stores", status: .onlyOnHeadset)]
            save("snapshot_row", CGSize(width: 900, height: 90), SnapshotRow(snap: snap).padding(.horizontal, 16).background(Theme.panel))
        }
    }
}
