import SwiftUI
import AppKit

@main
struct H3VR2ToolApp: App {
    private let model = Model.shared

    init() {
        if CommandLine.arguments.contains(where: { $0.hasPrefix("--selftest") }) { SelfTest.run(); exit(0) }
        if let i = CommandLine.arguments.firstIndex(of: "--render"), CommandLine.arguments.count > i + 1 {
            let dir = CommandLine.arguments[i + 1]
            MainActor.assumeIsolated { RenderCheck.run(dir) }
            exit(0)
        }
        if let i = CommandLine.arguments.firstIndex(of: "--cli-action"), CommandLine.arguments.count > i + 2 {
            // --cli-action <serial> unlock-all|gold|scan-all|topoff|chip|refill|snapshot|compare-latest|info : runs one of the app's actions headlessly
            let serial = CommandLine.arguments[i + 1], action = CommandLine.arguments[i + 2]
            Task { @MainActor in
                let m = Model.shared
                await m.refreshDevices(); m.selectedSerial = serial; await m.refreshHeadsetInfo()
                do {
                    switch action {
                    case "unlock-all": try await m.unlockEverything()
                    case "gold": try await m.goldAllChallenges()
                    case "scan-all": try await m.scanEverything()
                    case "topoff": try await m.topOff()
                    case "chip": m.addChipToCart(); try await m.addCartToInventory()
                    case "refill": try await m.refillAmmo()
                    case "refill-at":        // 1-based page:item, as shown in the app, e.g. refill-at 2:7 2:8
                        try await m.loadSave()
                        var refs = Set<InvRef>()
                        for a in CommandLine.arguments.dropFirst(i + 3) {
                            let p = a.split(separator: ":").compactMap { Int($0) }
                            guard p.count == 2, p[0] >= 1, p[1] >= 1 else { print("bad page:item", a); exit(2) }
                            refs.insert(InvRef(page: p[0] - 1, index: p[1] - 1))
                        }
                        guard !refs.isEmpty else { print("give page:item pairs"); exit(2) }
                        for t in m.invRefillPlan where refs.contains(t.ref) { print("  will refill p\(t.page + 1):\(t.item + 1)", t.label) }
                        try await m.refillAmmo(only: refs)
                    case "snapshot": try await m.takeSnapshot(label: "Taken from the command line")
                    case "compare-latest":   // read-only
                        m.loadBackups()
                        guard let s = m.snapshots.first else { print("no snapshots"); break }
                        for d in try await m.compareSnapshot(s) { print(" ", d.name, d.status) }
                    case "info":             // read-only: what the update check sees
                        try await m.loadSave()
                        print("version", m.gameVersion, "updated", m.gameUpdateTime, "lastSeen", m.lastSeenVersion, "gameUpdated", m.gameUpdated)
                        print("catalog", m.catalog?.gameVersion ?? "-", "mismatch", m.catalogMismatch)
                        print("files", m.headsetFiles.joined(separator: ","), "unknown files", m.unknownSaveFiles, "unknown flags", m.unknownFlags, "cheat", m.cheatFlagsSet)
                        print("inventory pages", m.invItems.count, "items", m.inventoryItems, "refill targets", m.invRefillPlan.count)
                    default: print("unknown action")
                    }
                } catch { print("ERROR:", error.localizedDescription) }
                for e in m.log where e.kind != .out && e.kind != .cmd { print(e.text) }
                exit(0)
            }
            RunLoop.main.run()
        }
        if let i = CommandLine.arguments.firstIndex(of: "--cli-add"), CommandLine.arguments.count > i + 2 {
            // --cli-add <serial> <itemId> [itemId...]  : runs the app's real add-items path headlessly
            let args = Array(CommandLine.arguments[(i + 1)...])
            Task { @MainActor in
                let m = Model.shared
                await m.refreshDevices()
                m.selectedSerial = args[0]
                await m.refreshHeadsetInfo()
                for id in args.dropFirst() {
                    guard let item = m.catalog?.byId[id] else { print("unknown", id); exit(2) }
                    m.addToCart(item)
                    if item.isGun, let i = m.cart.indices.last { m.cart[i].extraMags = 0 }
                }
                do { try await m.addCartToInventory() } catch { print("ERROR:", error.localizedDescription) }
                for e in m.log where e.kind != .out { print(e.text) }
                exit(0)
            }
            RunLoop.main.run()
        }
        NSApplication.shared.setActivationPolicy(.regular)
        DispatchQueue.main.async { NSApp.activate(ignoringOtherApps: true) }
    }

    var body: some Scene {
        WindowGroup("H3VR2 Save Tool") {
            AppRoot()
                .environment(model)
                .frame(minWidth: 940, minHeight: 600)
                .preferredColorScheme(.dark)
                .tint(Theme.mustard)
                .task {
                    model.loadBackups()
                    await model.refreshDevices()
                    await model.autoConnectWifi()
                    if model.connected { await model.loadAndSnapshot() }
                }
        }
        .windowResizability(.contentMinSize)
    }
}

enum Page: String, CaseIterable, Identifiable {
    case connection = "Connection", resources = "Resources", inventory = "Inventory", items = "Add Items", unlocks = "Unlocks",
         flags = "All Flags", snapshots = "Snapshots", backups = "Backups", log = "Log"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .connection: "cable.connector"
        case .resources: "dollarsign.circle"
        case .inventory: "square.grid.3x2"
        case .items: "shippingbox"
        case .unlocks: "lock.open"
        case .flags: "flag"
        case .snapshots: "camera.aperture"
        case .backups: "clock.arrow.circlepath"
        case .log: "terminal"
        }
    }
}

struct RootView: View {
    @Environment(Model.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("H3VR2").font(Theme.display(38)).foregroundStyle(Theme.mustard).padding(.bottom, -8)
                    Text("Save Tool").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.khakiDim)
                }
                .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 14)
                List(Page.allCases, selection: $model.page) { p in
                    Label(p.rawValue, systemImage: p.icon)
                        .foregroundStyle(Theme.khaki)
                        .tag(p)
                }
                .scrollContentBackground(.hidden)
                HeadsetCard().padding(10)
            }
            .background(Theme.panel)
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
        } detail: {
            VStack(spacing: 0) {
                if model.gameRunning == true { GameRunningBanner() }
                if model.gameUpdated { GameUpdatedBanner() }
                Group {
                    switch model.page ?? .resources {
                    case .connection: ConnectionView()
                    case .resources: ResourcesView()
                    case .inventory: InventoryView()
                    case .items: AddItemsView()
                    case .unlocks: UnlocksView()
                    case .flags: FlagsView()
                    case .snapshots: SnapshotsView()
                    case .backups: BackupsView()
                    case .log: LogView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.base)
                StatusBar()
            }
            .background(Theme.base)
        }
        .toolbar {
            ToolbarItemGroup {
                if model.busy { ProgressView().controlSize(.small) }
                Button {
                    Task { await model.refreshDevices(); if model.connected { await model.loadAndSnapshot() } }
                } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                .help("Scan for the headset again and reload the save")
                .disabled(model.busy)
            }
        }
    }
}

struct HeadsetCard: View {
    @Environment(Model.self) private var model
    var body: some View {
        let lamp: Color = !model.connected ? Theme.ketchup : (model.gameRunning == true ? Theme.mustard : Theme.okGreen)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Circle().fill(lamp).frame(width: 9, height: 9)
                    .shadow(color: lamp.opacity(0.8), radius: 4)
                Text(model.selectedDevice?.title ?? "No headset").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.khaki).lineLimit(1)
            }
            if model.connected {
                Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 2) {
                    GridRow { Text("Game").foregroundStyle(Theme.khakiDim); Text(model.gameVersion).foregroundStyle(Theme.khaki) }
                    GridRow { Text("Battery").foregroundStyle(Theme.khakiDim); Text(model.battery).foregroundStyle(Theme.khaki) }
                    GridRow {
                        Text("H3VR2").foregroundStyle(Theme.khakiDim)
                        Text(model.gameRunning == true ? "Running" : "Closed")
                            .foregroundStyle(model.gameRunning == true ? Theme.mustard : Theme.khaki)
                    }
                }
                .font(.system(size: 11))
            } else {
                Text("Plug in the Quest or connect over Wi-Fi.").font(.system(size: 11)).foregroundStyle(Theme.khakiDim)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Theme.base.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line, lineWidth: 1))
    }
}

struct GameRunningBanner: View {
    @Environment(Model.self) private var model
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.mustard)
            Text("H3VR2 is running, so writing is paused: the game would overwrite your changes. Close it in the headset, or stop it here and lose progress since its last autosave.")
                .font(.callout).foregroundStyle(Theme.khaki)
            Spacer()
            Button("Stop game") { Task { await model.stopGame() } }.buttonStyle(SecondaryButtonStyle(danger: true))
            Button("Check again") { Task { await model.refreshHeadsetInfo() } }.buttonStyle(SecondaryButtonStyle())
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Theme.ketchup.opacity(0.22))
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.ketchup.opacity(0.6)).frame(height: 1) }
    }
}

struct StatusBar: View {
    @Environment(Model.self) private var model
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: statusIcon).foregroundStyle(statusColor).font(.system(size: 11))
            Text(model.status).font(.system(size: 11.5)).foregroundStyle(statusColor).lineLimit(1)
            Spacer()
            Text(model.profile).font(.system(size: 11.5)).foregroundStyle(Theme.khakiDim)
        }
        .padding(.horizontal, 14).padding(.vertical, 7)
        .background(Theme.panel)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
    var lastKind: LogEntry.Kind? { model.log.last(where: { $0.kind != .cmd && $0.kind != .out })?.kind }
    var statusColor: Color {
        switch lastKind { case .error: Theme.ketchup; case .ok: Theme.okGreen; default: Theme.khakiDim }
    }
    var statusIcon: String {
        switch lastKind { case .error: "xmark.octagon.fill"; case .ok: "checkmark.circle.fill"; default: "circle.fill" }
    }
}
