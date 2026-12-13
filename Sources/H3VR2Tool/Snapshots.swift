import Foundation

/// A whole-save snapshot: every file under SaveData, pulled at one moment.
/// Folder layout: `~/H3VR2 Backups/<timestamp>_snapshot[_auto|_before_restore]/SaveData/<Profile>/footlong.base/*.json.gz`
/// plus `snapshot.json`. Older "full" backups have the same layout, so they show up as snapshots too.
struct Snapshot: Identifiable, Hashable {
    let url: URL
    let date: Date?
    let label: String
    let kind: String          // manual, auto, before_restore, full (made by the old "Back up all saves")
    let gameVersion: String?
    var id: URL { url }

    func filesDir(_ profile: String) -> URL {
        url.appendingPathComponent("SaveData").appendingPathComponent(profile).appendingPathComponent("footlong.base")
    }
    func files(_ profile: String) -> [String: URL] {
        let dir = filesDir(profile)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        var out: [String: URL] = [:]
        for n in names where n.hasSuffix(".json.gz") { out[String(n.dropLast(".json.gz".count))] = dir.appendingPathComponent(n) }
        return out
    }
}

struct SnapshotManifest: Codable {
    var label: String
    var kind: String
    var date: Date
    var gameVersion: String
    var profile: String
}

struct SnapshotDiff: Hashable {
    enum Status { case same, changed, onlyInSnapshot, onlyOnHeadset }
    let name: String
    let status: Status
}

extension Model {
    static let snapshotManifestName = "snapshot.json"

    func loadSnapshots() {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        let dirs = ((try? FileManager.default.contentsOfDirectory(at: Self.backupRoot, includingPropertiesForKeys: nil)) ?? [])
            .filter(\.hasDirectoryPath).sorted { $0.lastPathComponent > $1.lastPathComponent }
        snapshots = dirs.compactMap { dir in
            let name = dir.lastPathComponent
            let probe = Snapshot(url: dir, date: nil, label: "", kind: "", gameVersion: nil)
            guard FileManager.default.fileExists(atPath: probe.filesDir(profile).path) else { return nil }
            let m = (try? Data(contentsOf: dir.appendingPathComponent(Self.snapshotManifestName))).flatMap { try? dec.decode(SnapshotManifest.self, from: $0) }
            let date = m?.date ?? f.date(from: String(name.prefix(19)))
            let kind = m?.kind ?? (name.hasSuffix("_full") ? "full" : "manual")
            return Snapshot(url: dir, date: date, label: m?.label ?? "", kind: kind, gameVersion: m?.gameVersion)
        }
    }

    /// Pulls all of SaveData into a new snapshot folder and checks every file decodes.
    @discardableResult
    func takeSnapshot(kind: String = "manual", label: String = "") async throws -> URL {
        guard connected else { throw ToolError.msg("No headset connected.") }
        let folder = try newBackupFolder(kind == "manual" ? "snapshot" : "snapshot_\(kind)")
        let r = await adb(["pull", Game.saveRoot, folder.path], timeout: 120)
        guard r.ok else { throw ToolError.msg("Snapshot failed: \(r.err)") }
        let snap = Snapshot(url: folder, date: Date(), label: label, kind: kind, gameVersion: gameVersion)
        let files = snap.files(profile)
        guard !files.isEmpty else { throw ToolError.msg("Snapshot came back empty; check the Log page.") }
        var bad: [String] = []
        for (name, u) in files { if (try? GzipJSON.decode(Data(contentsOf: u))) == nil { bad.append(name) } }
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601; enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(SnapshotManifest(label: label, kind: kind, date: Date(), gameVersion: gameVersion, profile: profile))
            .write(to: folder.appendingPathComponent(Self.snapshotManifestName))
        loadBackups()
        if !bad.isEmpty { note("Snapshot saved, but these files didn't decode: \(bad.sorted().joined(separator: ", "))", .error) }
        else if kind == "manual" { note("Snapshot saved: \(files.count) files from \(profile).", .ok) }
        return folder
    }

    /// Compares a snapshot with the headset's files right now. Files whose gzip bytes differ but whose JSON is the same count as the same.
    func compareSnapshot(_ s: Snapshot) async throws -> [SnapshotDiff] {
        guard connected else { throw ToolError.msg("No headset connected.") }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("h3vr2_cmp_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let r = await adb(["pull", Game.saveDir(profile), tmp.path], timeout: 120)
        guard r.ok else { throw ToolError.msg("Couldn't read the save to compare: \(r.err)") }
        let curDir = tmp.appendingPathComponent("footlong.base")
        let cur = Set(((try? FileManager.default.contentsOfDirectory(atPath: curDir.path)) ?? [])
            .filter { $0.hasSuffix(".json.gz") }.map { String($0.dropLast(".json.gz".count)) })
        let snap = s.files(profile)
        var out: [SnapshotDiff] = []
        for name in Set(snap.keys).union(cur).sorted() {
            guard let su = snap[name] else { out.append(SnapshotDiff(name: name, status: .onlyOnHeadset)); continue }
            guard cur.contains(name) else { out.append(SnapshotDiff(name: name, status: .onlyInSnapshot)); continue }
            let a = try Data(contentsOf: su), b = try Data(contentsOf: curDir.appendingPathComponent("\(name).json.gz"))
            if a == b { out.append(SnapshotDiff(name: name, status: .same)); continue }
            let same = (try? NSDictionary(dictionary: GzipJSON.decode(a)).isEqual(to: GzipJSON.decode(b))) ?? false
            out.append(SnapshotDiff(name: name, status: same ? .same : .changed))
        }
        snapshotDiffs[s.url] = out
        return out
    }

    /// Puts the whole save back the way it was in a snapshot. Only files that differ are pushed; each push is
    /// checked against the game first and read back byte for byte. Files the snapshot doesn't have are left alone.
    func restoreSnapshot(_ s: Snapshot) async throws {
        try await ensureSafeToWrite()
        let diffs = try await compareSnapshot(s)
        let files = s.files(profile)
        let todo = diffs.filter { $0.status == .changed || $0.status == .onlyInSnapshot }.map(\.name)
        guard !todo.isEmpty else { note("The headset already matches this snapshot; nothing written.", .ok); return }
        for name in todo {
            guard name.wholeMatch(of: #/[A-Za-z0-9_]+/#) != nil, let u = files[name] else { throw ToolError.msg("Odd file name \(name) in snapshot.") }
            _ = try GzipJSON.decode(Data(contentsOf: u))   // refuse broken files before touching anything
        }
        let before = try await takeSnapshot(kind: "before_restore", label: "Before restoring \(s.date?.formatted(date: .abbreviated, time: .shortened) ?? s.url.lastPathComponent)")
        var done: [String] = []
        for name in todo {
            do {
                try await ensureSafeToWrite()            // the rule: check right before every push
                let gz = try Data(contentsOf: files[name]!)
                try await pushRawExact(name, gz)
                done.append(name)
            } catch {
                throw ToolError.msg("Stopped at \(name): \(error.localizedDescription). Already restored: \(done.isEmpty ? "none" : done.joined(separator: ", ")). Your save from just before is in \(before.lastPathComponent).")
            }
        }
        let extra = diffs.filter { $0.status == .onlyOnHeadset }.map(\.name)
        note("Restored \(done.count) file\(done.count == 1 ? "" : "s") (\(done.joined(separator: ", ")))."
             + (extra.isEmpty ? "" : " Left alone, not in the snapshot: \(extra.joined(separator: ", ")).")
             + " Previous save kept in \(before.lastPathComponent).", .ok)
        _ = try? await compareSnapshot(s)
        try await loadSave()
    }

    /// Push, chmod 666, read back and compare raw bytes.
    func pushRawExact(_ name: String, _ gz: Data) async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("h3vr2_\(UUID().uuidString)_\(name).json.gz")
        try gz.write(to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let dest = remotePath(name)
        let p = await adb(["push", tmp.path, dest], timeout: 60)
        guard p.ok else { throw ToolError.msg("Push of \(name) failed: \(p.err)") }
        await shell("chmod 666 '\(dest)'")
        guard let back = try await pullRaw(name), back == gz else {
            throw ToolError.msg("\(name): read-back didn't match what was written")
        }
        note("\(name) restored and verified.", .ok)
    }

    /// At load: if the save differs from the newest snapshot (or there is none), keep a copy. Read-only on the headset.
    func autoSnapshotIfChanged() async {
        guard autoSnapshot, connected, loaded else { return }
        do {
            if let latest = snapshots.first {
                let d = try await compareSnapshot(latest)
                if d.allSatisfy({ $0.status == .same }) { return }
            }
            try await takeSnapshot(kind: "auto", label: "Save as it was when the app loaded it")
            note("Saved an automatic snapshot (the save changed since the last one).", .ok)
        } catch {
            note("Automatic snapshot failed: \(error.localizedDescription)", .error)
        }
    }

    // MARK: game update check

    /// True when the headset has a different game build from the one last acknowledged.
    var gameUpdated: Bool {
        Game.looksLikeVersion(gameVersion) && !lastSeenVersion.isEmpty && gameVersion != lastSeenVersion
    }
    /// Save files on the headset the app doesn't know about (new ones appear after updates).
    var unknownSaveFiles: [String] { headsetFiles.filter { !Game.allFiles.contains($0) } }
    /// Flags in the save that aren't on the Unlocks page, the cheat list or the known-but-left-alone list.
    var unknownFlags: [String] {
        let known = Set(KnownFlags.all.map(\.name) + Game.otherKnownFlags)
        return flags.keys.map { $0.replacingOccurrences(of: Game.flagPrefix, with: "") }
            .filter { !known.contains($0) && !KnownFlags.dangerous.contains($0) }.sorted()
    }
    var cheatFlagsSet: [String] {
        KnownFlags.dangerous.filter { (flags[Game.flagPrefix + $0] ?? 0) != 0 }
    }
    func acknowledgeUpdate() { if Game.looksLikeVersion(gameVersion) { lastSeenVersion = gameVersion } }
}
