import Foundation
import Observation
import AppKit

struct Device: Identifiable, Hashable {
    let serial: String
    let state: String          // device / unauthorized / offline
    let model: String
    var id: String { serial }
    var isWireless: Bool { serial.contains(":") || serial.contains("._adb-tls") }
    var usable: Bool { state == "device" }
    var title: String { "\(model.isEmpty ? serial : model.replacingOccurrences(of: "_", with: " ")) (\(isWireless ? "Wi-Fi" : "USB"))" }
}

struct LogEntry: Identifiable {
    let id = UUID()
    let date = Date()
    let kind: Kind
    let text: String
    enum Kind { case cmd, out, info, ok, error }
}

struct BackupFile: Identifiable, Hashable {
    let url: URL
    var id: URL { url }
    var saveName: String { String(url.lastPathComponent.split(separator: ".").first ?? "") }
}

struct BackupFolder: Identifiable, Hashable {
    let url: URL
    let files: [BackupFile]
    var id: URL { url }
}

enum ToolError: LocalizedError {
    case msg(String)
    var errorDescription: String? { if case .msg(let s) = self { return s }; return nil }
}

@MainActor @Observable
final class Model {
    // MARK: settings
    var adbPathOverride: String = UserDefaults.standard.string(forKey: "adbPath") ?? "" {
        didSet { UserDefaults.standard.set(adbPathOverride, forKey: "adbPath") }
    }
    var lastWifiHost: String = UserDefaults.standard.string(forKey: "wifiHost") ?? "" {
        didSet { UserDefaults.standard.set(lastWifiHost, forKey: "wifiHost") }
    }
    var autoReconnect: Bool = UserDefaults.standard.object(forKey: "autoReconnect") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoReconnect, forKey: "autoReconnect") }
    }
    var profile: String = UserDefaults.standard.string(forKey: "profile") ?? "Profile0" {
        didSet {
            UserDefaults.standard.set(profile, forKey: "profile")
            if oldValue != profile { loaded = false }   // never write one profile's values into another
        }
    }

    // MARK: UI state (kept here: SwiftUI's @State macro plugin isn't in the Command Line Tools)
    static let shared = Model()
    var page: Page? = .resources
    var hostInput = ""
    var pairHost = ""
    var pairCode = ""
    var flagFilter = ""
    var newFlagName = ""
    var newFlagValue = 1
    var confirmRestore: URL?
    var splashPhase: Double = 0
    var splashDone = false

    // MARK: inventory / add items
    let catalog: Catalog? = Catalog.load()
    var cart: [CartLine] = []
    var itemSearch = ""
    var itemCategory = "Firearms"
    var inventoryPages = 0
    var inventoryItems = 0
    var owned: [String: Int] = [:]
    var lastAdded: [String] = []

    // MARK: inventory viewer / refill
    var inventoryText: Data?                 // decompressed Inventory.json exactly as last loaded
    var invItems: [[InvItem]] = []
    var invRefillPlan: [RefillTarget] = []
    var invPage = 0
    var invSelection: Set<InvRef> = []
    var invSearch = ""
    var confirmRemove = false
    var confirmRefill: Set<InvRef>? = nil    // non-nil while the refill dialog is up (empty set = everything)

    // MARK: snapshots
    var snapshots: [Snapshot] = []
    var snapshotDiffs: [URL: [SnapshotDiff]] = [:]
    var snapshotLabel = ""
    var confirmSnapshotRestore: Snapshot?
    var autoSnapshot: Bool = UserDefaults.standard.object(forKey: "autoSnapshot") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoSnapshot, forKey: "autoSnapshot") }
    }

    // MARK: game update check
    var lastSeenVersion: String = UserDefaults.standard.string(forKey: "lastSeenGameVersion") ?? "" {
        didSet { UserDefaults.standard.set(lastSeenVersion, forKey: "lastSeenGameVersion") }
    }
    var gameUpdateTime = ""
    var headsetFiles: [String] = []
    var goldCount = 0
    var scannedCount = 0

    // MARK: device state
    var devices: [Device] = []
    var selectedSerial: String?
    var profiles: [String] = ["Profile0"]
    var gameRunning: Bool?
    var gameVersion: String = "–"
    var battery: String = "–"
    var busy = false
    var status = "Not connected"
    var log: [LogEntry] = []

    // MARK: save state (as last read from the headset)
    var loaded = false
    var money = 0
    var meat = 0
    var metal = 0
    var mustard = 0
    var xp = 0
    var flags: [String: Int] = [:]          // full key -> value
    var original: (economy: [Int], xp: Int, flags: [String: Int]) = ([], 0, [:])
    var backups: [BackupFolder] = []

    var selectedDevice: Device? { devices.first { $0.serial == selectedSerial } }
    var connected: Bool { selectedDevice?.usable == true }
    var canWrite: Bool { connected && gameRunning == false && !busy }
    var economyDirty: Bool { [money, meat, metal, mustard] != original.economy }
    var xpDirty: Bool { xp != original.xp }
    var flagsDirty: Bool { flags != original.flags }

    static let backupRoot: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("H3VR2 Backups")

    var adbPath: String? {
        let candidates = [adbPathOverride, "/opt/homebrew/bin/adb", "/usr/local/bin/adb",
                          NSHomeDirectory() + "/Library/Android/sdk/platform-tools/adb"]
        return candidates.first { !$0.isEmpty && FileManager.default.isExecutableFile(atPath: $0) }
    }

    // MARK: logging
    func note(_ text: String, _ kind: LogEntry.Kind = .info) {
        log.append(LogEntry(kind: kind, text: text))
        if log.count > 2000 { log.removeFirst(log.count - 2000) }
        if kind != .cmd && kind != .out { status = text }
    }

    // MARK: adb plumbing
    @discardableResult
    func adb(_ args: [String], device: Bool = true, timeout: Double = 30, binaryOut: Bool = false) async -> CmdResult {
        guard let adbPath else {
            note("adb not found. Install it (brew install android-platform-tools) or set its path on the Connection page.", .error)
            return CmdResult(status: -1, out: Data(), err: "adb not found")
        }
        var full = args
        if device {
            guard let s = selectedSerial else { return CmdResult(status: -1, out: Data(), err: "No device selected") }
            full = ["-s", s] + args
        }
        note("adb " + full.joined(separator: " "), .cmd)
        let r = await Shell.run(adbPath, full, timeout: timeout)
        let shown = binaryOut ? (r.ok ? "(\(r.out.count) bytes)" : r.err) : r.combined
        if !shown.isEmpty { note(String(shown.prefix(4000)), r.ok ? .out : .error) }
        return r
    }

    @discardableResult
    func shell(_ cmd: String, timeout: Double = 30) async -> CmdResult {
        await adb(["shell", cmd], timeout: timeout)
    }

    // MARK: connection
    func refreshDevices() async {
        let r = await adb(["devices", "-l"], device: false)
        var list: [Device] = []
        let states: Set<String> = ["device", "unauthorized", "offline", "authorizing", "no", "connecting", "recovery", "sideload"]
        var inList = false
        for line in r.text.split(separator: "\n") {
            if line.hasPrefix("List of devices") { inList = true; continue }
            guard inList, !line.hasPrefix("*"), !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard parts.count >= 2, states.contains(parts[1]) else { continue }
            let model = parts.first { $0.hasPrefix("model:") }.map { String($0.dropFirst(6)) } ?? ""
            list.append(Device(serial: parts[0], state: parts[1], model: model))
        }
        devices = list
        if selectedSerial == nil || !list.contains(where: { $0.serial == selectedSerial }) {
            selectedSerial = (list.first { $0.usable && $0.isWireless } ?? list.first { $0.usable } ?? list.first)?.serial
        }
        if let d = selectedDevice {
            if d.state == "unauthorized" { note("Headset is unauthorized: put it on and accept the USB debugging prompt.", .error) }
            else if d.usable { await refreshHeadsetInfo() }
        } else {
            gameRunning = nil
            status = list.isEmpty ? "No headset found" : "Headset not ready"
        }
    }

    func refreshHeadsetInfo() async {
        guard connected else { return }
        let pid = await shell("pidof \(Game.package)")
        gameRunning = !pid.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let pkg = await shell("dumpsys package \(Game.package) | grep -E 'versionName=|lastUpdateTime='")
        let lines = pkg.text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        gameVersion = lines.first { $0.hasPrefix("versionName=") }.map { String($0.dropFirst("versionName=".count)) } ?? ""
        gameUpdateTime = lines.first { $0.hasPrefix("lastUpdateTime=") }.map { String($0.dropFirst("lastUpdateTime=".count)) } ?? ""
        if gameVersion.isEmpty { gameVersion = "not installed?" }
        if Game.looksLikeVersion(gameVersion), lastSeenVersion.isEmpty { lastSeenVersion = gameVersion }
        let bat = await shell("dumpsys battery | grep -m1 ' level:'")
        battery = bat.text.components(separatedBy: ":").last.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) + "%" } ?? "–"
        let ls = await shell("ls \(Game.saveRoot)")
        let found = ls.text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.hasPrefix("Profile") }
        if !found.isEmpty { profiles = found; if !found.contains(profile) { profile = found[0] } }
        let files = await shell("ls \(Game.saveDir(profile))")
        headsetFiles = files.ok ? files.text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasSuffix(".json.gz") }.map { String($0.dropLast(".json.gz".count)) }.sorted() : []
        status = "Connected to \(selectedDevice?.title ?? "")"
    }

    /// USB -> Wi-Fi: read the headset's Wi-Fi IP, switch adbd to TCP 5555, connect.
    func enableWireless() async {
        guard let d = selectedDevice, d.usable, !d.isWireless else {
            note("Select the headset's USB connection first.", .error); return
        }
        busy = true; defer { busy = false }
        let ipOut = await shell("ip -f inet addr show wlan0")
        guard let ip = ipOut.text.firstMatch(of: #/inet (\d+\.\d+\.\d+\.\d+)/#)?.1 else {
            note("Couldn't read the headset's Wi-Fi address. Is it on Wi-Fi?", .error); return
        }
        let host = "\(ip):5555"
        await adb(["tcpip", "5555"])
        try? await Task.sleep(for: .seconds(2))
        let r = await adb(["connect", host], device: false, timeout: 15)
        if r.text.contains("connected") {
            lastWifiHost = host
            note("Wireless ADB on \(host). You can unplug the cable now.", .ok)
            await refreshDevices()
            selectedSerial = host
            await refreshHeadsetInfo()
        } else {
            note("Wireless connect failed. Make sure the Mac and headset are on the same network.", .error)
        }
    }

    /// At launch: if a Wi-Fi address worked before and that connection isn't up, try it quietly.
    func autoConnectWifi() async {
        let host = lastWifiHost
        guard autoReconnect, !host.isEmpty, !devices.contains(where: { $0.serial == host && $0.usable }) else { return }
        note("Reconnecting over Wi-Fi to \(host)…")
        let r = await adb(["connect", host], device: false, timeout: 6)
        if r.text.contains("connected to") {
            await refreshDevices()
            if devices.contains(where: { $0.serial == host && $0.usable }) {
                selectedSerial = host
                await refreshHeadsetInfo()
                note("Reconnected over Wi-Fi to \(host)", .ok)
                return
            }
        }
        await adb(["disconnect", host], device: false, timeout: 5)   // don't leave an offline entry behind
        await refreshDevices()
        note(devices.contains(where: \.usable)
             ? "Wi-Fi reconnect didn't work (the headset may have restarted), so using USB. Press Switch to Wi-Fi to turn it back on."
             : "Couldn't reach the headset over Wi-Fi at \(host). If it restarted, plug in USB once and press Switch to Wi-Fi.")
    }

    func connectWireless(_ hostIn: String) async {
        var host = hostIn.trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty else { return }
        if !host.contains(":") { host += ":5555" }
        busy = true; defer { busy = false }
        let r = await adb(["connect", host], device: false, timeout: 15)
        if r.text.contains("connected to") || r.text.contains("already connected") {
            lastWifiHost = host
            await refreshDevices()
            selectedSerial = host
            await refreshHeadsetInfo()
            note("Connected over Wi-Fi to \(host)", .ok)
        } else {
            note("Couldn't connect to \(host). Wireless mode resets when the headset reboots: plug in USB and use \"Enable wireless\" again.", .error)
        }
    }

    func pair(host: String, code: String) async {
        busy = true; defer { busy = false }
        let r = await adb(["pair", host.trimmingCharacters(in: .whitespaces), code.trimmingCharacters(in: .whitespaces)], device: false, timeout: 20)
        note(r.text.contains("Successfully") ? "Paired. Now connect with the IP:port shown under Wireless debugging." : "Pairing failed.",
             r.text.contains("Successfully") ? .ok : .error)
    }

    func disconnectWireless() async {
        guard let d = selectedDevice, d.isWireless else { return }
        await adb(["disconnect", d.serial], device: false)
        selectedSerial = nil
        await refreshDevices()
    }

    // MARK: game control
    func launchGame() async {
        await shell("monkey -p \(Game.package) -c android.intent.category.LAUNCHER 1")
        try? await Task.sleep(for: .seconds(2))
        await refreshHeadsetInfo()
    }

    func stopGame() async {
        await shell("am force-stop \(Game.package)")
        try? await Task.sleep(for: .seconds(1))
        await refreshHeadsetInfo()
        if gameRunning == false { note("Game stopped. It's now safe to write saves.", .ok) }
    }

    // MARK: save file I/O
    func remotePath(_ name: String) -> String { "\(Game.saveDir(profile))/\(name).json.gz" }

    /// Returns nil if the file doesn't exist on the headset.
    func pullRaw(_ name: String) async throws -> Data? {
        let exists = await shell("test -f '\(remotePath(name))' && echo yes")
        if !exists.text.contains("yes") { return nil }
        let r = await adb(["exec-out", "cat '\(remotePath(name))'"], timeout: 60, binaryOut: true)
        guard r.ok, r.out.count > 2 else { throw ToolError.msg("Couldn't read \(name): \(r.err)") }
        return r.out
    }

    func pullJSON(_ name: String) async throws -> [String: Any]? {
        guard let raw = try await pullRaw(name) else { return nil }
        return try GzipJSON.decode(raw)
    }

    func ensureSafeToWrite() async throws {
        guard connected else { throw ToolError.msg("No headset connected.") }
        let pid = await shell("pidof \(Game.package)")
        gameRunning = !pid.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if gameRunning == true {
            throw ToolError.msg("H3VR2 is running on the headset. Close it (or press Stop game) first; otherwise the game overwrites your changes when it saves.")
        }
    }

    func newBackupFolder(_ label: String) throws -> URL {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let url = Self.backupRoot.appendingPathComponent("\(f.string(from: Date()))_\(label)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Pull -> back up -> modify -> validate -> push -> chmod -> read back & compare.
    /// `transform` returns false if nothing changed (then nothing is written).
    func modify(_ name: String, backupTo folder: URL, allowShrink: Bool = false,
                template: [String: Any]? = nil, _ transform: (inout [String: Any]) throws -> Bool) async throws {
        try await ensureSafeToWrite()
        let raw = try await pullRaw(name)
        var root: [String: Any]
        if let raw {
            try raw.write(to: folder.appendingPathComponent("\(name).json.gz"))
            root = try GzipJSON.decode(raw)
        } else if let template {
            root = ["Version": 0, "Data": template]
            note("\(name) doesn't exist yet on the headset; creating it.")
        } else {
            throw ToolError.msg("\(name).json.gz isn't on the headset.")
        }
        guard var data = root["Data"] as? [String: Any] else { throw ToolError.msg("\(name): unexpected format (no Data)") }
        let before = data
        guard try transform(&data) else { note("\(name): already up to date, nothing written."); return }

        // Validation: nothing silently lost.
        if !allowShrink {
            for (k, v) in before {
                guard data[k] != nil else { throw ToolError.msg("\(name): refusing to write, key \(k) would be lost") }
                if let a = v as? [String: Any], let b = data[k] as? [String: Any], b.count < a.count {
                    throw ToolError.msg("\(name): refusing to write, \(k) would shrink from \(a.count) to \(b.count) entries")
                }
            }
        }
        root["Data"] = data
        try await pushJSON(name, root)
    }

    func pushJSON(_ name: String, _ root: [String: Any]) async throws {
        let gz = try GzipJSON.encode(root)
        let check = try GzipJSON.decode(gz)           // local round trip before anything leaves the Mac
        guard NSDictionary(dictionary: check).isEqual(to: root) else { throw ToolError.msg("\(name): local encode check failed") }
        try await pushRawVerified(name, gz, expect: root)
    }

    func pushRawVerified(_ name: String, _ gz: Data, expect: [String: Any]) async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("h3vr2_\(UUID().uuidString)_\(name).json.gz")
        try gz.write(to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let dest = remotePath(name)
        let p = await adb(["push", tmp.path, dest], timeout: 60)
        guard p.ok else { throw ToolError.msg("Push of \(name) failed: \(p.err)") }
        await shell("chmod 666 '\(dest)'")
        guard let back = try await pullJSON(name), NSDictionary(dictionary: back).isEqual(to: expect) else {
            throw ToolError.msg("\(name): read-back didn't match what was written! Restore it from the backup folder.")
        }
        note("\(name) written and verified.", .ok)
    }

    // MARK: high level actions
    func run(_ label: String, _ body: @escaping () async throws -> Void) {
        Task {
            guard !busy else { return }
            busy = true; defer { busy = false }
            do { try await body() } catch { note("\(label): \(error.localizedDescription)", .error) }
            loadBackups()
        }
    }

    func loadSave() async throws {
        guard connected else { throw ToolError.msg("No headset connected.") }
        let eco = try await pullJSON("Economy")?["Data"] as? [String: Any] ?? [:]
        money = eco["Money"] as? Int ?? 0; meat = eco["Meat"] as? Int ?? 0
        metal = eco["Metal"] as? Int ?? 0; mustard = eco["Mustard"] as? Int ?? 0
        xp = (try await pullJSON("Experience")?["Data"] as? [String: Any])?["Experience"] as? Int ?? 0
        let f = (try await pullJSON("Flags")?["Data"] as? [String: Any])?["Flags"] as? [String: Any] ?? [:]
        flags = f.compactMapValues { $0 as? Int }
        original = ([money, meat, metal, mustard], xp, flags)
        try await loadInventorySummary()
        try await loadProgressSummary()
        loaded = true
        note("Save loaded from \(profile).", .ok)
    }

    func saveEdits() async throws {
        let folder = try newBackupFolder("edit")
        if economyDirty {
            let vals = ["Money": money, "Meat": meat, "Metal": metal, "Mustard": mustard]
            try await modify("Economy", backupTo: folder, template: vals) { d in
                for (k, v) in vals { d[k] = v }; return true
            }
        }
        if xpDirty {
            let v = xp
            try await modify("Experience", backupTo: folder, template: ["Experience": v]) { d in d["Experience"] = v; return true }
        }
        if flagsDirty {
            let newFlags = flags
            let removed = Set(original.flags.keys).subtracting(newFlags.keys)
            try await modify("Flags", backupTo: folder, allowShrink: !removed.isEmpty, template: ["Flags": [String: Any]()]) { d in
                var f = d["Flags"] as? [String: Any] ?? [:]
                for k in removed { f.removeValue(forKey: k) }
                for (k, v) in newFlags { f[k] = v }
                d["Flags"] = f; return true
            }
        }
        try await loadSave()
        note("All changes written. Backup: \(folder.lastPathComponent)", .ok)
    }

    /// Money to 999,999 (never lowered), Meat/Metal/Mustard to the 30,000 cap; raises capacity upgrades to 10 if needed so the game doesn't clamp.
    func topOff() async throws {
        let folder = try newBackupFolder("topoff")
        try await modify("Flags", backupTo: folder, template: ["Flags": [String: Any]()], Transforms.topOffFlags)
        try await modify("Economy", backupTo: folder, template: [:], Transforms.topOffEconomy)
        try await loadSave()
        note("Topped off: money \(money.formatted()), meat/metal/mustard \(Game.materialCap.formatted()).", .ok)
    }

    /// Sets every known flag to its max (loadouts, levels, merchants, upgrades). Never lowers a value.
    func unlockEverything() async throws {
        let folder = try newBackupFolder("unlock_all")
        try await modify("Flags", backupTo: folder, template: ["Flags": [String: Any]()], Transforms.unlockAll)
        try await loadSave()
    }

    // MARK: challenges and scans
    func loadProgressSummary() async throws {
        let ch = try await pullJSON("Challenges")?["Data"] as? [String: Any] ?? [:]
        let medals = ch["Medals"] as? [String: Any] ?? [:]
        let ipsc = Set(catalog?.ipscChallenges.map(\.id) ?? [])
        goldCount = ipsc.filter { id in medals.contains { String($0.key.dropLast()) == id && ($0.value as? Int ?? 0) >= 3 } }.count
        let sd = try await pullJSON("ScanData")?["Data"] as? [String: Any] ?? [:]
        let scanned = Set(sd["ScannedScannables"] as? [String] ?? [])
        scannedCount = (catalog?.scannables ?? []).filter(scanned.contains).count
    }

    func goldAllChallenges() async throws {
        guard let defs = catalog?.ipscChallenges, !defs.isEmpty else { throw ToolError.msg("No challenge list in the catalog.") }
        let folder = try newBackupFolder("gold_challenges")
        try await modify("Challenges", backupTo: folder, template: ["Scores": [String: Any](), "Medals": [String: Any]()]) { d in
            Transforms.goldChallenges(&d, defs: defs)
        }
        try await loadProgressSummary()
        note("Gold on all \(defs.count) IPSC challenges.", .ok)
    }

    func scanEverything() async throws {
        guard let all = catalog?.scannables, !all.isEmpty else { throw ToolError.msg("No scannable list in the catalog.") }
        let folder = try newBackupFolder("scan_all")
        try await modify("ScanData", backupTo: folder, template: ["ScannedScannables": [String]()]) { d in
            Transforms.scanAll(&d, all: all)
        }
        try await loadProgressSummary()
        note("Everything scanned: \(scannedCount) of \(all.count).", .ok)
    }

    // MARK: inventory
    func loadInventorySummary() async throws {
        guard let text = try await pullInventoryText()?.text,
              let inv = try JSONSerialization.jsonObject(with: text) as? [String: Any], let data = inv["Data"] as? [String: Any],
              let pages = data["InventoryPages"] as? [[String: Any]] else {
            inventoryPages = 0; inventoryItems = 0; owned = [:]; inventoryText = nil; invItems = []; invRefillPlan = []; invSelection = []
            return
        }
        if text != inventoryText { invSelection = [] }   // positions may have moved
        inventoryText = text
        invItems = InventoryDoc.items(inv, catalog: catalog)
        invRefillPlan = catalog.map { InventoryDoc.refillPlan(inv, catalog: $0) } ?? []
        if invPage >= pages.count { invPage = max(0, pages.count - 1) }
        var counts: [String: Int] = [:]
        var n = 0
        for p in pages {
            for it in p["items"] as? [[String: Any]] ?? [] {
                n += 1
                for o in (it["contents"] as? [String: Any])?["Objects"] as? [[String: Any]] ?? [] {
                    if let d = o["ItemDef"] as? String { counts[d, default: 0] += 1 }
                }
            }
        }
        inventoryPages = pages.count; inventoryItems = n; owned = counts
    }

    /// Raw gzip and decompressed text of the inventory on the headset (nil if there's no inventory file).
    func pullInventoryText() async throws -> (raw: Data, text: Data)? {
        guard let raw = try await pullRaw("Inventory") else { return nil }
        let unz = await Shell.run("/usr/bin/gzip", ["-dc"], stdin: raw)
        guard unz.ok, !unz.out.isEmpty else { throw ToolError.msg("Couldn't decompress Inventory: \(unz.err)") }
        return (raw, unz.out)
    }

    /// Pull → back up → patch in place → validate → push → read back. `build` returns nil when there's nothing to do.
    func patchInventory(label: String, _ build: (Data) throws -> PatchResult?) async throws {
        try await ensureSafeToWrite()
        guard let pulled = try await pullInventoryText() else { throw ToolError.msg("Inventory.json.gz isn't on the headset.") }
        let (raw, text) = pulled
        guard let r = try build(text) else { return }
        let folder = try newBackupFolder(label)
        try raw.write(to: folder.appendingPathComponent("Inventory.json.gz"))
        let gz = await Shell.run("/usr/bin/gzip", ["-9", "-c", "-n"], stdin: r.newText)
        guard gz.ok else { throw ToolError.msg("gzip failed: \(gz.err)") }
        guard NSDictionary(dictionary: try GzipJSON.decode(gz.out)).isEqual(to: r.newRoot) else {
            throw ToolError.msg("Local gzip check failed; nothing written.")
        }
        try await pushRawVerified("Inventory", gz.out, expect: r.newRoot)
        note("\(r.summary). Backup: \(folder.lastPathComponent)", .ok)
        try await loadInventorySummary()
    }

    /// Tops up box mags and ammo boxes; `only` limits it to the selected items.
    func refillAmmo(only: Set<InvRef>? = nil) async throws {
        guard let catalog else { throw ToolError.msg("Item catalog is missing from the app bundle.") }
        let loaded = inventoryText
        try await patchInventory(label: "refill") { text in
            if only != nil, text != loaded {
                throw ToolError.msg("The inventory changed since it was loaded (the game saved?). Press Reload and select again.")
            }
            guard let root = try JSONSerialization.jsonObject(with: text) as? [String: Any] else { throw ToolError.msg("Inventory doesn't parse.") }
            let plan = InventoryDoc.refillPlan(root, catalog: catalog, only: only)
            if plan.isEmpty { note("Nothing to refill: those mags and ammo boxes are already full."); return nil }
            return try InventoryDoc.refill(text, plan: plan, catalog: catalog)
        }
    }

    func removeItems(_ refs: Set<InvRef>) async throws {
        let loaded = inventoryText
        var expect: [InvRef: (def: String, seed: Int?)] = [:]
        for r in refs {
            guard let it = invItems[safe: r.page]?[safe: r.index] else { throw ToolError.msg("Selection is out of date. Press Reload.") }
            expect[r] = (it.main?.def ?? "", it.seed)
        }
        try await patchInventory(label: "remove_items") { text in
            guard text == loaded else {
                throw ToolError.msg("The inventory changed since it was loaded (the game saved?). Press Reload and select again.")
            }
            return try InventoryDoc.remove(text, refs: refs, expect: expect)
        }
        invSelection = []
    }

    var catalogMismatch: Bool {
        guard let c = catalog, gameVersion != "–", !gameVersion.isEmpty else { return false }
        return c.gameVersion != gameVersion
    }

    func addToCart(_ item: CatalogItem) {
        if let i = cart.firstIndex(where: { $0.itemId == item.id && !$0.isAmmoBox }) { cart[i].quantity += 1; return }
        var line = CartLine(itemId: item.id)
        if item.isGun {
            line.extraMags = catalog?.bestMag(for: item) == nil ? 0 : 3
            line.withAmmoBox = catalog?.ammoBoxRound(for: item) != nil
        }
        cart.append(line)
    }

    func addChipToCart() {
        if cart.contains(where: \.isChip) { return }
        cart.insert(CartLine(itemId: Catalog.chipId, isChip: true), at: 0)
    }

    func addAmmoBoxToCart(_ round: CatalogItem) {
        if let i = cart.firstIndex(where: { $0.itemId == round.id && $0.isAmmoBox }) { cart[i].quantity += 1; return }
        cart.append(CartLine(itemId: round.id, isAmmoBox: true))
    }

    func addCartToInventory() async throws {
        guard let catalog else { throw ToolError.msg("Item catalog is missing from the app bundle.") }
        guard !cart.isEmpty else { return }
        try await ensureSafeToWrite()
        guard let raw = try await pullRaw("Inventory") else { throw ToolError.msg("Inventory.json.gz isn't on the headset.") }
        let folder = try newBackupFolder("add_items")
        try raw.write(to: folder.appendingPathComponent("Inventory.json.gz"))
        let unz = Shell.runSync("/usr/bin/gzip", ["-dc"], stdin: raw)
        guard unz.ok else { throw ToolError.msg("Couldn't decompress Inventory: \(unz.err)") }
        let result = try InventoryEditor.add(cart, toInventoryJSON: unz.out, catalog: catalog)
        let gz = Shell.runSync("/usr/bin/gzip", ["-9", "-c", "-n"], stdin: result.newText)
        guard gz.ok else { throw ToolError.msg("gzip failed: \(gz.err)") }
        guard NSDictionary(dictionary: try GzipJSON.decode(gz.out)).isEqual(to: result.newRoot) else {
            throw ToolError.msg("Local gzip check failed; nothing written.")
        }
        try await pushRawVerified("Inventory", gz.out, expect: result.newRoot)
        lastAdded = result.labels
        note("Added \(result.itemsAdded) items on \(result.pagesAdded) new page(s) (pages \(result.pagesBefore + 1)–\(result.pagesBefore + result.pagesAdded)). Backup: \(folder.lastPathComponent)", .ok)
        cart.removeAll()
        try await loadInventorySummary()
    }

    // MARK: backups
    /// Load the save, then keep an automatic snapshot if it changed (used when the app opens and by Load/Refresh).
    func loadAndSnapshot() async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        do { try await loadSave() } catch { note("Load: \(error.localizedDescription)", .error); return }
        loadBackups()
        await autoSnapshotIfChanged()
    }

    func loadBackups() {
        defer { loadSnapshots() }
        let fm = FileManager.default
        let dirs = (try? fm.contentsOfDirectory(at: Self.backupRoot, includingPropertiesForKeys: nil)) ?? []
        // snapshot folders are listed on the Snapshots page instead
        backups = dirs.filter { $0.hasDirectoryPath && !$0.lastPathComponent.contains("_snapshot") && !$0.lastPathComponent.hasSuffix("_full") }.sorted { $0.lastPathComponent > $1.lastPathComponent }.map { dir in
            var files: [BackupFile] = []
            if let e = fm.enumerator(at: dir, includingPropertiesForKeys: nil) {
                for case let u as URL in e where u.lastPathComponent.hasSuffix(".json.gz") { files.append(BackupFile(url: u)) }
            }
            return BackupFolder(url: dir, files: files.sorted { $0.url.lastPathComponent < $1.url.lastPathComponent })
        }
    }

    func restore(_ file: URL) async throws {
        let name = String(file.lastPathComponent.split(separator: ".").first ?? "")
        guard Game.allFiles.contains(name) else { throw ToolError.msg("\(file.lastPathComponent) isn't a known H3VR2 save file.") }
        try await ensureSafeToWrite()
        let gz = try Data(contentsOf: file)
        let obj = try GzipJSON.decode(gz)   // refuse broken files
        let folder = try newBackupFolder("before_restore_\(name)")
        if let current = try await pullRaw(name) { try current.write(to: folder.appendingPathComponent("\(name).json.gz")) }
        try await pushRawVerified(name, gz, expect: obj)
        note("Restored \(name) from \(file.path)", .ok)
        if Game.editableFiles.contains(name) { try await loadSave() }
    }
}

/// Pure save transforms (also used by the offline --selftest).
enum Transforms {
    static func topOffFlags(_ d: inout [String: Any]) -> Bool {
        var f = d["Flags"] as? [String: Any] ?? [:]
        var changed = false
        for c in Game.capacityFlags {
            let k = Game.flagPrefix + c
            if (f[k] as? Int ?? 0) < 10 { f[k] = 10; changed = true }
        }
        d["Flags"] = f; return changed
    }

    static func topOffEconomy(_ d: inout [String: Any]) -> Bool {
        let m = max(d["Money"] as? Int ?? 0, Game.topOffMoney)
        let new: [String: Int] = ["Money": m, "Meat": Game.materialCap, "Metal": Game.materialCap, "Mustard": Game.materialCap]
        let changed = new.contains { d[$0.key] as? Int != $0.value }
        for (k, v) in new { d[k] = v }
        return changed
    }

    /// Gold medal (3) and at least the gold score on every IPSC challenge. Save keys are the challenge name + one digit.
    static func goldChallenges(_ d: inout [String: Any], defs: [ChallengeDef]) -> Bool {
        var scores = d["Scores"] as? [String: Any] ?? [:]
        var medals = d["Medals"] as? [String: Any] ?? [:]
        let byName = Dictionary(defs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var changed = false
        for k in Set(scores.keys).union(medals.keys) {
            guard let def = byName[String(k.dropLast())], let gold = def.gold else { continue }
            if (scores[k] as? Int ?? 0) < gold { scores[k] = gold; changed = true }
            if (medals[k] as? Int ?? 0) < 3 { medals[k] = 3; changed = true }
        }
        for def in defs where !scores.keys.contains(where: { String($0.dropLast()) == def.id }) {
            scores[def.id + "1"] = def.gold ?? 0; medals[def.id + "1"] = 3; changed = true
        }
        d["Scores"] = scores; d["Medals"] = medals
        return changed
    }

    static func scanAll(_ d: inout [String: Any], all: [String]) -> Bool {
        let cur = d["ScannedScannables"] as? [String] ?? []
        let merged = Array(Set(cur).union(all)).sorted()
        guard merged.count > cur.count else { return false }
        d["ScannedScannables"] = cur + all.filter { !cur.contains($0) }.sorted()   // keep the game's order, append new ones
        return true
    }

    static func unlockAll(_ d: inout [String: Any]) -> Bool {
        var f = d["Flags"] as? [String: Any] ?? [:]
        var changed = false
        for k in KnownFlags.all where (f[k.key] as? Int ?? 0) < k.max { f[k.key] = k.max; changed = true }
        d["Flags"] = f; return changed
    }
}
