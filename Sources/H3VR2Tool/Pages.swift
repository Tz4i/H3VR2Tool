import SwiftUI
import AppKit

// MARK: - Connection

struct ConnectionView: View {
    @Environment(Model.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            PageHeader(title: "Connection", subtitle: "Reach the Quest over USB or Wi-Fi")
            Form {
                Section("Headset") {
                    if model.devices.isEmpty {
                        Text("No headset found. Plug the Quest in with USB, put it on and accept \"Allow USB debugging\".")
                            .foregroundStyle(Theme.khakiDim)
                    } else {
                        Picker("Use", selection: $model.selectedSerial) {
                            ForEach(model.devices) { d in
                                Text("\(d.title)  [\(d.state)]  \(d.serial)").tag(Optional(d.serial))
                            }
                        }
                        .onChange(of: model.selectedSerial) { Task { await model.refreshHeadsetInfo() } }
                    }
                    HStack {
                        Button("Scan for headset") { Task { await model.refreshDevices() } }.buttonStyle(SecondaryButtonStyle())
                        if model.connected {
                            Button("Load save") { Task { await model.loadAndSnapshot() } }.buttonStyle(PrimaryButtonStyle())
                        }
                    }
                    if model.profiles.count > 1 {
                        Picker("Save profile", selection: $model.profile) {
                            ForEach(model.profiles, id: \.self) { Text($0).tag($0) }
                        }
                    }
                }

                Section {
                    Button("Switch to Wi-Fi") { Task { await model.enableWireless() } }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(model.selectedDevice?.usable != true || model.selectedDevice?.isWireless == true || model.busy)
                    HStack {
                        TextField("Headset IP or IP:port", text: $model.hostInput, prompt: Text(model.lastWifiHost.isEmpty ? "192.168.1.50:5555" : model.lastWifiHost))
                            .onSubmit { connect() }
                        Button("Connect") { connect() }.buttonStyle(SecondaryButtonStyle()).disabled(model.busy)
                    }
                    Toggle("Reconnect over Wi-Fi when the app opens", isOn: $model.autoReconnect)
                    if model.selectedDevice?.isWireless == true {
                        Button("Disconnect Wi-Fi") { Task { await model.disconnectWireless() } }.buttonStyle(SecondaryButtonStyle(danger: true))
                    }
                } header: {
                    Text("Wireless")
                } footer: {
                    Text("With the cable plugged in, Switch to Wi-Fi moves ADB onto your network; then you can unplug. The headset forgets this when it reboots, so plug in once after each restart. Your Mac and the Quest need to be on the same Wi-Fi.")
                        .font(.caption).foregroundStyle(Theme.khakiDim)
                }

                Section {
                    HStack {
                        TextField("Pairing IP:port", text: $model.pairHost)
                        TextField("Code", text: $model.pairCode).frame(width: 90)
                        Button("Pair") { Task { await model.pair(host: model.pairHost, code: model.pairCode) } }
                            .buttonStyle(SecondaryButtonStyle())
                            .disabled(model.pairHost.isEmpty || model.pairCode.isEmpty || model.busy)
                    }
                } header: {
                    Text("Pair without a cable")
                } footer: {
                    Text("Only needed if the headset shows Wireless debugging › Pair device with pairing code. Afterwards, connect to the IP:port listed on that screen.")
                        .font(.caption).foregroundStyle(Theme.khakiDim)
                }

                Section("Game") {
                    LabeledContent("Version", value: model.gameVersion)
                    LabeledContent("Status", value: model.gameRunning == nil ? "–" : (model.gameRunning! ? "Running" : "Closed"))
                    LabeledContent("Battery", value: model.battery)
                    HStack {
                        Button("Launch H3VR2") { Task { await model.launchGame() } }.buttonStyle(SecondaryButtonStyle())
                        Button("Stop game") { Task { await model.stopGame() } }.buttonStyle(SecondaryButtonStyle(danger: true))
                        Button("Check again") { Task { await model.refreshHeadsetInfo() } }.buttonStyle(SecondaryButtonStyle())
                    }
                    .disabled(!model.connected)
                }

                GameUpdateSection()

                Section("adb") {
                    LabeledContent("Using", value: model.adbPath ?? "Not found – install with brew install android-platform-tools")
                    TextField("Custom adb path (optional)", text: $model.adbPathOverride)
                }
            }
            .formStyle(.grouped)
            .themedScroll()
        }
    }

    func connect() {
        let h = model.hostInput.isEmpty ? model.lastWifiHost : model.hostInput
        Task { await model.connectWireless(h) }
    }
}

// MARK: - Resources

struct ResourcesView: View {
    @Environment(Model.self) private var model

    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                TopOffCrate()

                VStack(alignment: .leading, spacing: 0) {
                    CurrencyRow(name: "Money", icon: "dollarsign", color: Theme.okGreen,
                                value: $model.money, original: model.original.economy[safe: 0])
                    Divider().overlay(Theme.line)
                    CurrencyRow(name: "Meat", icon: "fork.knife", color: Theme.meat,
                                value: $model.meat, original: model.original.economy[safe: 1], cap: Game.materialCap)
                    Divider().overlay(Theme.line)
                    CurrencyRow(name: "Metal", icon: "gearshape.2.fill", color: Theme.metal,
                                value: $model.metal, original: model.original.economy[safe: 2], cap: Game.materialCap)
                    Divider().overlay(Theme.line)
                    CurrencyRow(name: "Mustard", icon: "drop.fill", color: Theme.mustard,
                                value: $model.mustard, original: model.original.economy[safe: 3], cap: Game.materialCap)
                    Divider().overlay(Theme.line)
                    CurrencyRow(name: "XP", icon: "star.fill", color: Theme.khaki,
                                value: $model.xp, original: model.original.xp)
                }
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line, lineWidth: 1))
                .disabled(!model.loaded)

                Text("Meat, Metal and Mustard can't go above their capacity upgrade's limit: 30,000 at level 10. 500,000 XP reaches the top level.")
                    .font(.caption).foregroundStyle(Theme.khakiDim)

                SaveBar()
            }
            .padding(.horizontal, 22).padding(.bottom, 22)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            PageHeader(title: "Resources", subtitle: "Money, materials and XP in your save").background(Theme.base)
        }
        .overlay { if !model.loaded { NotLoaded() } }
    }
}

/// The page's one loud element: a hazard-striped crate lid.
struct TopOffCrate: View {
    @Environment(Model.self) private var model
    var body: some View {
        Button {
            model.run("Top off") { try await model.topOff() }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "bolt.fill").font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.mustard)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Top off money and materials").font(Theme.display(25)).foregroundStyle(Theme.khaki)
                        .padding(.bottom, -4)
                    Text("Money to \(Game.topOffMoney.formatted()), Meat, Metal and Mustard to \(Game.materialCap.formatted()) each")
                        .font(.system(size: 12)).foregroundStyle(Theme.khakiDim)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
            .background(Theme.base, in: RoundedRectangle(cornerRadius: 4))
            .padding(10)
            .background(HazardStripes())
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(CrateButtonStyle())
        .disabled(!model.canWrite)
        .help(model.canWrite ? "Also raises the three capacity upgrades to level 10 if they're lower, so the game doesn't cut materials back to 500."
                             : "Connect the headset and close the game first.")
    }
}

struct CrateButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.99 : 1)
            .brightness(configuration.isPressed ? -0.06 : 0)
            .saturation(enabled ? 1 : 0)
            .opacity(enabled ? 1 : 0.45)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct CurrencyRow: View {
    let name: String
    let icon: String
    let color: Color
    @Binding var value: Int
    var original: Int?
    var cap: Int? = nil

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 32, height: 32)
                .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.khakiDim)
                Text(value.formatted()).font(Theme.number(30)).foregroundStyle(Theme.khaki)
                    .padding(.bottom, -6)
                if let cap {
                    CapBar(fraction: Double(value) / Double(cap), color: color).frame(width: 180)
                }
            }
            .frame(width: 200, alignment: .leading)
            Spacer()
            if let original, original != value {
                Badge(text: "was \(original.formatted())", color: Theme.mustard)
            }
            TextField(name, value: $value, format: .number)
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .frame(width: 120)
                .onChange(of: value) { if value < 0 { value = 0 }; if value > Int(Int32.max) { value = Int(Int32.max) } }
            if let cap {
                Button("Max") { value = cap }.buttonStyle(SecondaryButtonStyle())
            } else {
                Color.clear.frame(width: 52, height: 1)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }
}

struct CapBar: View {
    let fraction: Double
    let color: Color
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(Theme.line)
                Rectangle().fill(color).frame(width: g.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 3)
    }
}

struct SaveBar: View {
    @Environment(Model.self) private var model
    var body: some View {
        let dirty = model.economyDirty || model.xpDirty || model.flagsDirty
        HStack(spacing: 10) {
            Circle().fill(dirty ? Theme.mustard : Theme.line).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(dirty ? "Unsaved changes" : "Everything matches the headset")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(dirty ? Theme.khaki : Theme.khakiDim)
                Text("Writing backs up each file first, then reads it back from the headset to check it.")
                    .font(.system(size: 11)).foregroundStyle(Theme.khakiDim)
            }
            Spacer()
            Button("Discard") { Task { try? await model.loadSave() } }
                .buttonStyle(SecondaryButtonStyle()).disabled(!dirty || model.busy)
            Button("Write to headset") { model.run("Write") { try await model.saveEdits() } }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!dirty || !model.canWrite)
        }
        .padding(12)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(dirty ? Theme.mustard.opacity(0.5) : Theme.line, lineWidth: 1))
    }
}

struct NotLoaded: View {
    @Environment(Model.self) private var model
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: model.connected ? "tray.and.arrow.down" : "cable.connector.slash")
                .font(.system(size: 34, weight: .light)).foregroundStyle(Theme.khakiDim)
            Text(model.connected ? "Save not loaded" : "No headset connected")
                .font(Theme.display(28)).foregroundStyle(Theme.khaki)
            Text(model.connected ? "Load the save from the headset to start editing." : "Plug the Quest in with USB, or connect over Wi-Fi on the Connection page.")
                .font(.callout).foregroundStyle(Theme.khakiDim).multilineTextAlignment(.center).frame(maxWidth: 360)
            if model.connected {
                Button("Load save") { Task { await model.loadAndSnapshot() } }.buttonStyle(PrimaryButtonStyle())
            } else {
                Button("Open Connection") { model.page = .connection }.buttonStyle(SecondaryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.base)
    }
}

// MARK: - Unlocks

struct UnlocksView: View {
    @Environment(Model.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ProgressPanel()
                ForEach(KnownFlags.groups) { group in UnlockGroupPanel(group: group) }
                SaveBar()
            }
            .padding(.horizontal, 22).padding(.bottom, 22)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .disabled(!model.loaded)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            PageHeader(title: "Unlocks", subtitle: "Loadouts, levels, merchants and base upgrades") {
                Button("Unlock everything") { model.run("Unlock all") { try await model.unlockEverything() } }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!model.canWrite)
                    .help("Sets every item on this page to its maximum and writes it to the headset straight away. Never lowers anything.")
            }
            .background(Theme.base)
        }
        .overlay { if !model.loaded { NotLoaded() } }
    }
}

/// Challenges and scans live in their own files and are written straight away.
struct ProgressPanel: View {
    @Environment(Model.self) private var model
    var body: some View {
        let gTotal = model.catalog?.ipscChallenges.count ?? 0
        let sTotal = model.catalog?.scannables.count ?? 0
        VStack(alignment: .leading, spacing: 0) {
            Text("Challenges and scans").font(Theme.display(22)).foregroundStyle(Theme.khaki)
                .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 2)
            Text("These write to the headset as soon as you press them.").font(.system(size: 11.5)).foregroundStyle(Theme.khakiDim)
                .padding(.horizontal, 16).padding(.bottom, 8)
            Divider().overlay(Theme.line)
            row(title: "IPSC challenges", detail: "\(model.goldCount) of \(gTotal) gold", done: gTotal > 0 && model.goldCount >= gTotal,
                button: "Gold on all", help: "Gold medal and a gold score on every IPSC stage. Certification courses aren't included: their save format isn't known.") {
                model.run("Gold challenges") { try await model.goldAllChallenges() }
            }
            Divider().overlay(Theme.line)
            row(title: "WienRpedia scans", detail: "\(model.scannedCount) of \(sTotal) scanned", done: sTotal > 0 && model.scannedCount >= sTotal,
                button: "Scan everything", help: "Marks every scannable as scanned. Never removes anything.") {
                model.run("Scan everything") { try await model.scanEverything() }
            }
        }
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line, lineWidth: 1))
    }

    func row(title: String, detail: String, done: Bool, button: String, help: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Text(title).foregroundStyle(Theme.khaki)
            Text(detail).font(.system(size: 11.5)).foregroundStyle(done ? Theme.okGreen : Theme.khakiDim)
            Spacer()
            Button(button, action: action).buttonStyle(SecondaryButtonStyle())
                .disabled(!model.canWrite || done).help(help)
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
    }
}

struct UnlockGroupPanel: View {
    @Environment(Model.self) private var model
    let group: FlagGroup

    var body: some View {
        let done = group.flags.filter { (model.flags[$0.key] ?? 0) >= $0.max }.count
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(group.title).font(Theme.display(22)).foregroundStyle(Theme.khaki)
                Text("\(done) of \(group.flags.count) maxed").font(.system(size: 11.5))
                    .foregroundStyle(done == group.flags.count ? Theme.okGreen : Theme.khakiDim)
                Spacer()
                Button("Max all") {
                    for f in group.flags { model.flags[f.key] = max(model.flags[f.key] ?? 0, f.max) }
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(done == group.flags.count)
            }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 4)
            Text(group.note).font(.system(size: 11.5)).foregroundStyle(Theme.khakiDim)
                .padding(.horizontal, 16).padding(.bottom, 8)
            ForEach(group.flags) { flag in
                Divider().overlay(Theme.line)
                FlagRow(flag: flag).padding(.horizontal, 16).padding(.vertical, 8)
            }
        }
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line, lineWidth: 1))
    }
}

struct FlagRow: View {
    @Environment(Model.self) private var model
    let flag: KnownFlag

    var body: some View {
        let value = model.flags[flag.key] ?? 0
        let changed = (model.original.flags[flag.key] ?? 0) != value
        HStack(spacing: 10) {
            Text(flag.label).foregroundStyle(Theme.khaki)
            if changed { Badge(text: "edited", color: Theme.mustard) }
            Spacer()
            if flag.max == 1 {
                Toggle("", isOn: Binding(get: { value >= 1 }, set: { model.flags[flag.key] = $0 ? 1 : 0 }))
                    .labelsHidden().toggleStyle(.switch).tint(Theme.mustard)
            } else {
                TickMeter(value: value, max: flag.max, color: value >= flag.max ? Theme.okGreen : Theme.mustard)
                Text("\(value)/\(flag.max)").font(Theme.number(17)).foregroundStyle(Theme.khaki).frame(width: 40, alignment: .trailing)
                Stepper("", value: Binding(get: { value }, set: { model.flags[flag.key] = $0 }), in: 0...flag.max)
                    .labelsHidden()
            }
        }
    }
}

// MARK: - All flags (raw)

struct FlagsView: View {
    @Environment(Model.self) private var model
    var body: some View {
        @Bindable var model = model
        let filter = model.flagFilter
        let keys = model.flags.keys.sorted().filter { filter.isEmpty || $0.localizedCaseInsensitiveContains(filter) }
        VStack(spacing: 0) {
            PageHeader(title: "All flags", subtitle: "Every flag in your save, for anything the other pages don't cover") {
                TextField("Filter", text: $model.flagFilter).textFieldStyle(.roundedBorder).frame(width: 220)
            }
            List {
                ForEach(keys, id: \.self) { k in
                    HStack {
                        Text(k.replacingOccurrences(of: Game.flagPrefix, with: "")).font(.system(size: 12.5, design: .monospaced))
                            .foregroundStyle(KnownFlags.dangerous.contains(where: k.contains) ? Theme.ketchup : Theme.khaki)
                        if model.original.flags[k] != model.flags[k] { Badge(text: "edited", color: Theme.mustard) }
                        Spacer()
                        TextField("", value: Binding(get: { model.flags[k] ?? 0 }, set: { model.flags[k] = $0 }), format: .number)
                            .labelsHidden().textFieldStyle(.roundedBorder).frame(width: 70).multilineTextAlignment(.trailing)
                        Button(role: .destructive) { model.flags.removeValue(forKey: k) } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless).foregroundStyle(Theme.ketchup).help("Remove flag")
                    }
                    .listRowBackground(Theme.panel)
                }
            }
            .themedScroll()
            VStack(spacing: 10) {
                HStack {
                    Text("Add flag").foregroundStyle(Theme.khakiDim)
                    TextField("FlagName", text: $model.newFlagName).textFieldStyle(.roundedBorder)
                    TextField("", value: $model.newFlagValue, format: .number).frame(width: 60).textFieldStyle(.roundedBorder)
                    Button("Add") {
                        let n = model.newFlagName.trimmingCharacters(in: .whitespaces)
                        guard !n.isEmpty else { return }
                        model.flags[Game.flagPrefix + n] = model.newFlagValue; model.newFlagName = ""
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                SaveBar()
            }
            .padding(14)
        }
        .disabled(!model.loaded)
        .overlay { if !model.loaded { NotLoaded() } }
    }
}

// MARK: - Backups

struct BackupsView: View {
    @Environment(Model.self) private var model
    private var confirm: URL? { model.confirmRestore }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Backups", subtitle: "A copy of each file is saved before every change. Whole-save snapshots are on the Snapshots page.") {
                HStack {
                    Button("Take snapshot") { model.run("Snapshot") { try await model.takeSnapshot() } }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(!model.connected || model.busy)
                    Button("Restore a file…") { pickFile() }.buttonStyle(SecondaryButtonStyle()).disabled(!model.canWrite)
                    Button("Show in Finder") {
                        try? FileManager.default.createDirectory(at: Model.backupRoot, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(Model.backupRoot)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
            }
            if model.backups.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "archivebox").font(.system(size: 30, weight: .light)).foregroundStyle(Theme.khakiDim)
                    Text("No backups yet").font(Theme.display(24)).foregroundStyle(Theme.khaki)
                    Text("One is made automatically before every write.").foregroundStyle(Theme.khakiDim)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(model.backups) { folder in
                        Section {
                            ForEach(folder.files) { f in
                                HStack {
                                    Image(systemName: "doc.zipper").foregroundStyle(Theme.khakiDim)
                                    Text(f.url.path.replacingOccurrences(of: folder.url.path + "/", with: "")).foregroundStyle(Theme.khaki)
                                    Spacer()
                                    if Game.allFiles.contains(f.saveName) {
                                        Button("Restore") { model.confirmRestore = f.url }
                                            .buttonStyle(SecondaryButtonStyle()).disabled(!model.canWrite)
                                    }
                                }
                                .listRowBackground(Theme.panel)
                            }
                        } header: {
                            Text(folderTitle(folder.url.lastPathComponent)).foregroundStyle(Theme.khakiDim)
                        }
                    }
                }
                .themedScroll()
            }
        }
        .onAppear { model.loadBackups() }
        .confirmationDialog("Restore this file to the headset?", isPresented: Binding(get: { model.confirmRestore != nil }, set: { if !$0 { model.confirmRestore = nil } })) {
            Button("Restore", role: .destructive) {
                if let u = model.confirmRestore { model.run("Restore") { try await model.restore(u) } }
                model.confirmRestore = nil
            }
        } message: {
            Text("\(confirm?.lastPathComponent ?? "") will replace the file on the headset. The current file is backed up first.")
        }
    }

    /// "2026-12-13_09-29-11_add_items" -> "13 Dec 2026, 09:29 – add items"
    func folderTitle(_ name: String) -> String {
        let parts = name.split(separator: "_", maxSplits: 2).map(String.init)
        guard parts.count >= 2 else { return name }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH-mm-ss"
        guard let d = f.date(from: parts[0] + " " + parts[1]) else { return name }
        let label = parts.count > 2 ? parts[2].replacingOccurrences(of: "_", with: " ") : ""
        return d.formatted(date: .abbreviated, time: .shortened) + (label.isEmpty ? "" : " – \(label)")
    }

    func pickFile() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.init(filenameExtension: "gz")!]
        p.directoryURL = Model.backupRoot
        p.message = "Pick a save file such as Economy.json.gz (backups named like Economy.before_x.json.gz work too)"
        if p.runModal() == .OK, let u = p.url { model.confirmRestore = u }
    }
}

// MARK: - Log

struct LogView: View {
    @Environment(Model.self) private var model
    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Log", subtitle: "Every adb command this session and what it returned") {
                Button("Clear") { model.log.removeAll() }.buttonStyle(SecondaryButtonStyle())
            }
            ScrollViewReader { proxy in
                List(model.log) { e in
                    HStack(alignment: .top, spacing: 8) {
                        Text(e.date, format: .dateTime.hour().minute().second()).foregroundStyle(Theme.khakiDim.opacity(0.7))
                        Text(prefix(e.kind)).foregroundStyle(color(e.kind))
                        Text(e.text).foregroundStyle(color(e.kind)).textSelection(.enabled)
                    }
                    .font(.system(size: 11.5, design: .monospaced))
                    .id(e.id)
                    .listRowBackground(Theme.base)
                }
                .themedScroll()
                .onChange(of: model.log.count) { if let l = model.log.last { proxy.scrollTo(l.id, anchor: .bottom) } }
            }
        }
    }
    func prefix(_ k: LogEntry.Kind) -> String { switch k { case .cmd: "$"; case .out: " "; case .info: "·"; case .ok: "✓"; case .error: "✗" } }
    func color(_ k: LogEntry.Kind) -> Color {
        switch k { case .cmd: Theme.mustard; case .out: Theme.khakiDim; case .info: Theme.khaki; case .ok: Theme.okGreen; case .error: Theme.ketchup }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
