import SwiftUI
import AppKit

// MARK: - Snapshots

struct SnapshotsView: View {
    @Environment(Model.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            PageHeader(title: "Snapshots", subtitle: "Your whole save at a moment in time, to go back to later") {
                HStack {
                    TextField("Name (optional)", text: $model.snapshotLabel).textFieldStyle(.roundedBorder).frame(width: 190)
                    Button("Take snapshot") {
                        let label = model.snapshotLabel.trimmingCharacters(in: .whitespaces)
                        model.run("Snapshot") { try await model.takeSnapshot(label: label); model.snapshotLabel = "" }
                    }
                    .buttonStyle(PrimaryButtonStyle()).disabled(!model.connected || model.busy)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Toggle("Take a snapshot automatically when the save has changed since the last one (checked each time the save loads)",
                       isOn: $model.autoSnapshot)
                    .font(.system(size: 12))
                Text("Snapshots hold every save file the Mac can reach. SpawnR blueprints and the game's cheat marker are kept in private storage, so a snapshot can't bring those back.")
                    .font(.system(size: 11)).foregroundStyle(Theme.khakiDim)
            }
            .padding(.horizontal, 22).padding(.bottom, 10)
            if model.snapshots.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "camera.aperture").font(.system(size: 30, weight: .light)).foregroundStyle(Theme.khakiDim)
                    Text("No snapshots yet").font(Theme.display(24)).foregroundStyle(Theme.khaki)
                    Text("Take one before you try something risky in the game.").foregroundStyle(Theme.khakiDim)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(model.snapshots) { s in
                    SnapshotRow(snap: s).listRowBackground(Theme.panel)
                }
                .themedScroll()
            }
        }
        .onAppear { model.loadBackups() }
        .confirmationDialog(restoreTitle, isPresented: Binding(get: { model.confirmSnapshotRestore != nil },
                                                               set: { if !$0 { model.confirmSnapshotRestore = nil } })) {
            Button("Restore whole save", role: .destructive) {
                if let s = model.confirmSnapshotRestore { model.run("Restore snapshot") { try await model.restoreSnapshot(s) } }
                model.confirmSnapshotRestore = nil
            }
        } message: {
            Text(restoreMessage)
        }
    }

    var restoreTitle: String {
        "Put the whole save back to \(model.confirmSnapshotRestore?.date?.formatted(date: .abbreviated, time: .shortened) ?? "this snapshot")?"
    }
    var restoreMessage: String {
        guard let s = model.confirmSnapshotRestore else { return "" }
        let d = model.snapshotDiffs[s.url] ?? []
        let changing = d.filter { $0.status == .changed || $0.status == .onlyInSnapshot }.map(\.name)
        let extra = d.filter { $0.status == .onlyOnHeadset }.map(\.name)
        var t = changing.isEmpty ? "Every file that differs is replaced"
                                 : "These files will be replaced: \(changing.joined(separator: ", "))"
        t += ". That includes progress like money, inventory and quests made since then."
        if !extra.isEmpty { t += " Not in the snapshot, so left as they are: \(extra.joined(separator: ", "))." }
        t += " Your current save is snapshotted first."
        return t
    }
}

struct SnapshotRow: View {
    @Environment(Model.self) private var model
    let snap: Snapshot

    var body: some View {
        let diffs = model.snapshotDiffs[snap.url]
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(snap.date?.formatted(date: .abbreviated, time: .shortened) ?? snap.url.lastPathComponent)
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.khaki)
                Badge(text: kindLabel, color: snap.kind == "manual" ? Theme.mustard : Theme.khakiDim)
                if let v = snap.gameVersion, !v.isEmpty { Text("game \(v)").font(.system(size: 11)).foregroundStyle(Theme.khakiDim) }
                Spacer()
                Button("Compare") { model.run("Compare") { _ = try await model.compareSnapshot(snap) } }
                    .buttonStyle(SecondaryButtonStyle()).disabled(!model.connected || model.busy)
                Button("Restore…") {
                    model.run("Compare") { _ = try await model.compareSnapshot(snap); model.confirmSnapshotRestore = snap }
                }
                .buttonStyle(SecondaryButtonStyle(danger: true)).disabled(!model.canWrite)
                Button { NSWorkspace.shared.activateFileViewerSelecting([snap.url]) } label: { Image(systemName: "folder") }
                    .buttonStyle(SecondaryButtonStyle()).help("Show in Finder")
            }
            if !snap.label.isEmpty { Text(snap.label).font(.system(size: 12)).foregroundStyle(Theme.khaki) }
            if let diffs { Text(diffText(diffs)).font(.system(size: 11.5)).foregroundStyle(diffs.allSatisfy { $0.status == .same } ? Theme.okGreen : Theme.mustard) }
        }
        .padding(.vertical, 4)
    }

    var kindLabel: String {
        switch snap.kind {
        case "auto": "automatic"; case "before_restore": "before a restore"; case "full": "full backup"; default: "snapshot"
        }
    }

    func diffText(_ d: [SnapshotDiff]) -> String {
        if d.allSatisfy({ $0.status == .same }) { return "Same as the headset right now" }
        var parts: [String] = []
        let changed = d.filter { $0.status == .changed }.map(\.name)
        let missing = d.filter { $0.status == .onlyInSnapshot }.map(\.name)
        let extra = d.filter { $0.status == .onlyOnHeadset }.map(\.name)
        if !changed.isEmpty { parts.append("Different now: \(changed.joined(separator: ", "))") }
        if !missing.isEmpty { parts.append("gone from the headset: \(missing.joined(separator: ", "))") }
        if !extra.isEmpty { parts.append("new since: \(extra.joined(separator: ", "))") }
        return parts.joined(separator: "; ")
    }
}

// MARK: - Game update check

struct GameUpdatedBanner: View {
    @Environment(Model.self) private var model
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "sparkles").foregroundStyle(Theme.mustard).padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text("H3VR2 updated: \(model.lastSeenVersion) → \(model.gameVersion)")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.khaki)
                Text(UpdateFindings.summary(model)).font(.callout).foregroundStyle(Theme.khakiDim)
            }
            Spacer()
            Button("Details") { model.page = .connection }.buttonStyle(SecondaryButtonStyle())
            Button("Got it") { model.acknowledgeUpdate() }.buttonStyle(SecondaryButtonStyle())
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Theme.mustard.opacity(0.16))
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.mustard.opacity(0.5)).frame(height: 1) }
    }
}

enum UpdateFindings {
    @MainActor static func summary(_ m: Model) -> String {
        var s: [String] = []
        if m.catalogMismatch { s.append("New guns and items won't be on Add Items until the catalog is rebuilt for this version.") }
        if !m.unknownFlags.isEmpty { s.append("\(m.unknownFlags.count) new flag\(m.unknownFlags.count == 1 ? "" : "s") in your save.") }
        if !m.unknownSaveFiles.isEmpty { s.append("New save file\(m.unknownSaveFiles.count == 1 ? "" : "s"): \(m.unknownSaveFiles.joined(separator: ", ")).") }
        if s.isEmpty { s.append("Nothing new found in your save yet.") }
        s.append("Ask Claude to \"check the new update\" to scan the game for new loadouts, levels and items.")
        return s.joined(separator: " ")
    }
}

/// Connection page section: what the app knows about the installed game.
struct GameUpdateSection: View {
    @Environment(Model.self) private var model
    var body: some View {
        Section {
            LabeledContent("Installed", value: model.gameVersion)
            if !model.gameUpdateTime.isEmpty { LabeledContent("Last updated", value: model.gameUpdateTime) }
            LabeledContent("Item catalog built for", value: model.catalog?.gameVersion ?? "missing")
            if model.catalogMismatch {
                Text("The catalog is for an older build. Items it knows still work; new ones won't be listed until it's rebuilt.")
                    .font(.caption).foregroundStyle(Theme.mustard)
            }
            if !model.cheatFlagsSet.isEmpty {
                Text("The cheat marker is set in this save: \(model.cheatFlagsSet.joined(separator: ", ")).")
                    .font(.caption).foregroundStyle(Theme.ketchup)
            }
            LabeledContent("New flags in your save") {
                Text(model.loaded ? (model.unknownFlags.isEmpty ? "None" : model.unknownFlags.joined(separator: "\n")) : "Load the save to check")
                    .font(.system(size: 12, design: model.unknownFlags.isEmpty ? .default : .monospaced))
                    .multilineTextAlignment(.trailing).textSelection(.enabled)
            }
            LabeledContent("New save files", value: model.unknownSaveFiles.isEmpty ? "None" : model.unknownSaveFiles.joined(separator: ", "))
            if model.gameUpdated {
                Button("Mark \(model.gameVersion) as seen") { model.acknowledgeUpdate() }.buttonStyle(SecondaryButtonStyle())
            }
        } header: {
            Text("Game updates")
        } footer: {
            Text("New flags are left off Unlock everything until it's known what they do. After an update, take a snapshot, then ask Claude to check the new version.")
                .font(.caption).foregroundStyle(Theme.khakiDim)
        }
    }
}
