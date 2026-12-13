import SwiftUI

// MARK: - Inventory (viewer, refill, remove)

extension InvObject.Kind {
    var color: Color {
        switch self {
        case .gun: Theme.mustard
        case .mag: Theme.khaki
        case .round: Color(hex: 0x6F9A8D)
        case .ammoBox: Theme.meat
        case .attachment: Theme.metal
        case .chip: Theme.okGreen
        case .other: Theme.khakiDim
        }
    }
    var label: String {
        switch self {
        case .gun: "Guns"; case .mag: "Mags"; case .round: "Rounds"; case .ammoBox: "Ammo boxes"
        case .attachment: "Attachments"; case .chip: "CHIP"; case .other: "Other"
        }
    }
}

struct InventoryView: View {
    @Environment(Model.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            PageHeader(title: "Inventory", subtitle: "\(model.invItems.count) pages, \(model.inventoryItems) items, as last read from the headset") {
                HStack {
                    TextField("Find an item", text: $model.invSearch).textFieldStyle(.roundedBorder).frame(width: 200)
                    Button("Reload") { model.run("Reload inventory") { try await model.loadInventorySummary() } }
                        .buttonStyle(SecondaryButtonStyle()).disabled(!model.connected || model.busy)
                }
            }
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    PageStrip()
                    InventoryGrid(items: model.invItems[safe: model.invPage] ?? [])
                    Legend()
                }
                .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        RefillPanel()
                        SelectionPanel()
                    }
                }
                .frame(width: 330)
            }
            .padding(.horizontal, 22).padding(.bottom, 16)
        }
        .overlay { if !model.loaded { NotLoaded() } }
        .confirmationDialog("Remove \(model.invSelection.count) item\(model.invSelection.count == 1 ? "" : "s") from the inventory?",
                            isPresented: $model.confirmRemove) {
            Button("Remove", role: .destructive) {
                let refs = model.invSelection
                model.run("Remove items") { try await model.removeItems(refs) }
            }
        } message: {
            Text("They're deleted from the save for good, along with anything inside them (a gun's mag, attachments). The inventory is backed up first, so you can undo this from Backups.")
        }
        .confirmationDialog(refillTitle, isPresented: Binding(get: { model.confirmRefill != nil }, set: { if !$0 { model.confirmRefill = nil } })) {
            Button("Refill") {
                let only = model.confirmRefill
                model.run("Refill ammo") { try await model.refillAmmo(only: only?.isEmpty == true ? nil : only) }
            }
        } message: {
            Text(refillMessage)
        }
    }

    var refillTargets: [RefillTarget] {
        guard let only = model.confirmRefill else { return [] }
        return only.isEmpty ? model.invRefillPlan : model.invRefillPlan.filter { only.contains($0.ref) }
    }
    var refillTitle: String { "Refill \(InventoryDoc.refillSummary(refillTargets).replacingOccurrences(of: " topped up", with: "").replacingOccurrences(of: " refilled", with: ""))?" }
    var refillMessage: String {
        let lines = refillTargets.prefix(12).map { "Page \($0.page + 1): \($0.label)" }
        let more = refillTargets.count > 12 ? "\n…and \(refillTargets.count - 12) more" : ""
        return lines.joined(separator: "\n") + more + "\n\nMags are topped up with the round already in them. The inventory is backed up first and read back afterwards."
    }
}

struct PageStrip: View {
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) { PageButtons() }
    }
}

struct PageButtons: View {
    @Environment(Model.self) private var model
    var body: some View {
        let q = model.invSearch.trimmingCharacters(in: .whitespaces)
        Group {
            HStack(spacing: 6) {
                ForEach(model.invItems.indices, id: \.self) { i in
                    let hits = q.isEmpty ? 0 : model.invItems[i].filter { $0.matches(q) }.count
                    let sel = model.invSelection.contains { $0.page == i }
                    Button { model.invPage = i } label: {
                        HStack(spacing: 4) {
                            Text("\(i + 1)").font(Theme.number(17))
                            if hits > 0 { Text("\(hits)").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.base)
                                .padding(.horizontal, 4).background(Theme.mustard, in: Capsule()) }
                        }
                        .frame(minWidth: 26)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .foregroundStyle(i == model.invPage ? Theme.base : Theme.khaki)
                        .background(i == model.invPage ? Theme.khaki : Theme.panel, in: RoundedRectangle(cornerRadius: 4))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(sel ? Theme.mustard : Theme.line, lineWidth: sel ? 1.5 : 1))
                        .opacity(q.isEmpty || hits > 0 ? 1 : 0.45)
                    }
                    .buttonStyle(.plain)
                    .help("Page \(i + 1): \(model.invItems[i].count) items")
                }
            }
        }
    }
}

struct InventoryGrid: View {
    @Environment(Model.self) private var model
    let items: [InvItem]
    let cols = InventoryEditor.pageW, rows = InventoryEditor.pageH

    var body: some View {
        let q = model.invSearch.trimmingCharacters(in: .whitespaces)
        GeometryReader { g in
            let cell = floor(min(g.size.width / CGFloat(cols), g.size.height / CGFloat(rows)))
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    for x in 0...cols {
                        var p = Path(); p.move(to: CGPoint(x: CGFloat(x) * cell, y: 0)); p.addLine(to: CGPoint(x: CGFloat(x) * cell, y: CGFloat(rows) * cell))
                        ctx.stroke(p, with: .color(Theme.line.opacity(0.6)), lineWidth: 1)
                    }
                    for y in 0...rows {
                        var p = Path(); p.move(to: CGPoint(x: 0, y: CGFloat(y) * cell)); p.addLine(to: CGPoint(x: CGFloat(cols) * cell, y: CGFloat(y) * cell))
                        ctx.stroke(p, with: .color(Theme.line.opacity(0.6)), lineWidth: 1)
                    }
                }
                .frame(width: cell * CGFloat(cols), height: cell * CGFloat(rows))
                .background(Theme.panel.opacity(0.5))
                ForEach(items) { it in
                    ItemTile(item: it, selected: model.invSelection.contains(it.ref), dimmed: !q.isEmpty && !it.matches(q))
                        .frame(width: CGFloat(it.w) * cell - 3, height: CGFloat(it.h) * cell - 3)
                        .offset(x: CGFloat(it.x) * cell + 1.5, y: CGFloat(it.y) * cell + 1.5)
                        .onTapGesture {
                            if model.invSelection.contains(it.ref) { model.invSelection.remove(it.ref) } else { model.invSelection.insert(it.ref) }
                        }
                }
                if items.isEmpty {
                    Text("This page is empty").font(Theme.display(22)).foregroundStyle(Theme.khakiDim)
                        .frame(width: cell * CGFloat(cols), height: cell * CGFloat(rows))
                }
            }
        }
        .aspectRatio(CGFloat(cols) / CGFloat(rows), contentMode: .fit)
    }
}

struct ItemTile: View {
    let item: InvItem
    let selected: Bool
    let dimmed: Bool

    var body: some View {
        let c = item.kind.color
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 3).fill(c.opacity(selected ? 0.42 : 0.16))
            if let id = item.imageId, let img = ItemImages.image(id) {
                // real-world placeholder photo, with a dark band at the top so the name stays readable
                Image(nsImage: img).resizable().interpolation(.high).scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(EdgeInsets(top: item.h > 1 ? 14 : 3, leading: 3, bottom: 6, trailing: 3))
                    .opacity(selected ? 1 : 0.8)
                LinearGradient(colors: [Theme.base.opacity(0.9), Theme.base.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: item.w == 1 ? 26 : 20).clipShape(RoundedRectangle(cornerRadius: 3))
            }
            RoundedRectangle(cornerRadius: 3).strokeBorder(selected ? Theme.mustard : c.opacity(0.7), lineWidth: selected ? 2.5 : 1)
            Text(item.w == 1 ? item.shortTitle : item.title)
                .font(.system(size: item.w == 1 ? 9 : 10, weight: .semibold))
                .foregroundStyle(Theme.khaki)
                .lineLimit(item.h > 1 ? 4 : (item.w == 1 ? 2 : 1))
                .shadow(color: Theme.base, radius: 1.5)
                .padding(.horizontal, 4).padding(.top, 3)
            if let f = item.fill {
                VStack {
                    Spacer()
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(Theme.base.opacity(0.7))
                            Rectangle().fill(f.have >= f.of ? Theme.okGreen : Theme.mustard)
                                .frame(width: g.size.width * min(1, CGFloat(f.have) / CGFloat(max(f.of, 1))))
                        }
                    }
                    .frame(height: 3).padding(.horizontal, 4).padding(.bottom, 4)
                }
            }
        }
        .contentShape(Rectangle())
        .opacity(dimmed ? 0.25 : 1)
        .help(helpText)
    }

    var helpText: String {
        var parts = [item.title]
        if let f = item.fill { parts.append("\(f.have) of \(f.of)") }
        if item.objects.count > 1, !item.objects.allSatisfy({ $0.kind == .round }) {
            parts.append("with " + item.objects.dropFirst().map(\.name).joined(separator: ", "))
        }
        return parts.joined(separator: "\n")
    }
}

struct Legend: View {
    var body: some View {
        HStack(spacing: 12) {
            ForEach([InvObject.Kind.gun, .mag, .ammoBox, .round, .attachment, .other], id: \.self) { k in
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2).fill(k.color.opacity(0.5)).frame(width: 10, height: 10)
                    Text(k.label).font(.system(size: 11)).foregroundStyle(Theme.khakiDim)
                }
            }
            Spacer()
            Text("Click items to select them").font(.system(size: 11)).foregroundStyle(Theme.khakiDim)
        }
    }
}

struct RefillPanel: View {
    @Environment(Model.self) private var model
    var body: some View {
        let plan = model.invRefillPlan
        let selPlan = plan.filter { model.invSelection.contains($0.ref) }
        VStack(alignment: .leading, spacing: 8) {
            Text("Refill ammo").font(Theme.display(22)).foregroundStyle(Theme.khaki).padding(.bottom, -4)
            if plan.isEmpty {
                Label("Every mag and ammo box is full.", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 12)).foregroundStyle(Theme.okGreen)
            } else {
                Text(InventoryDoc.refillSummary(plan).replacingOccurrences(of: "topped up", with: "not full")
                    .replacingOccurrences(of: "refilled", with: "low"))
                    .font(.system(size: 12)).foregroundStyle(Theme.khaki)
                HStack {
                    Button("Refill everything") { model.confirmRefill = [] }
                        .buttonStyle(PrimaryButtonStyle()).disabled(!model.canWrite)
                    Button("Refill selected") { model.confirmRefill = Set(selPlan.map(\.ref)) }
                        .buttonStyle(SecondaryButtonStyle()).disabled(!model.canWrite || selPlan.isEmpty)
                }
            }
            Text("Box mags are topped up with the round already in them, and ammo boxes go back to 50 (25 for shotgun shells). Tube mags, stripper clips and speedloaders aren't touched.")
                .font(.system(size: 11)).foregroundStyle(Theme.khakiDim)
        }
        .padding(14)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line, lineWidth: 1))
    }
}

struct SelectionPanel: View {
    @Environment(Model.self) private var model
    var body: some View {
        let sel = model.invSelection.sorted().compactMap { model.invItems[safe: $0.page]?[safe: $0.index] }
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Selected").font(Theme.display(22)).foregroundStyle(Theme.khaki)
                Text("\(sel.count)").font(Theme.number(18)).foregroundStyle(Theme.khakiDim)
                Spacer()
                Button("Clear") { model.invSelection = [] }.buttonStyle(SecondaryButtonStyle()).disabled(sel.isEmpty)
            }
            .padding(.bottom, -4)
            if sel.isEmpty {
                Text("Click items on the grid to see what's in them, refill them, or remove them.")
                    .font(.system(size: 12)).foregroundStyle(Theme.khakiDim)
            } else {
                ForEach(sel) { it in
                    HStack(alignment: .top, spacing: 10) {
                    ItemThumb(itemId: it.imageId, size: 54)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(it.title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.khaki).lineLimit(1)
                            Spacer()
                            Text("Page \(it.ref.page + 1)").font(.system(size: 11)).foregroundStyle(Theme.khakiDim)
                        }
                        ForEach(Array(detailLines(it).enumerated()), id: \.offset) { _, l in
                            Text(l).font(.system(size: 11)).foregroundStyle(Theme.khakiDim).lineLimit(1)
                        }
                        PhotoCredit(itemId: it.imageId)
                    }
                    }
                    Divider().overlay(Theme.line)
                }
                Button(role: .destructive) { model.confirmRemove = true } label: {
                    Label("Remove from inventory", systemImage: "trash").frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle(danger: true))
                .disabled(!model.canWrite)
            }
        }
        .padding(14)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line, lineWidth: 1))
    }

    func detailLines(_ it: InvItem) -> [String] {
        if it.objects.count > 1, it.objects.allSatisfy({ $0.kind == .round }) {
            var counts: [(String, Int)] = []
            for o in it.objects { if let i = counts.firstIndex(where: { $0.0 == o.name }) { counts[i].1 += 1 } else { counts.append((o.name, 1)) } }
            return counts.map { "\($0.1) × \($0.0)" }
        }
        return it.objects.enumerated().compactMap { i, o in
            var s = i == 0 ? "" : "+ \(o.name)"
            if let r = o.rounds, let c = o.capacity { s += (s.isEmpty ? "" : ": ") + "\(r) of \(c) rounds" }
            if let q = o.boxQty { s = "\(q) rounds" }
            if let n = o.chipCount { s = "\(n) blueprints" }
            return s.isEmpty ? nil : s
        }
    }
}

/// Small square real-world photo, or an empty placeholder box when there's none.
struct ItemThumb: View {
    let itemId: String?
    var size: CGFloat = 40
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4).fill(Theme.base.opacity(0.6))
            if let id = itemId, let img = ItemImages.image(id) {
                Image(nsImage: img).resizable().interpolation(.high).scaledToFit().padding(2)
            } else {
                Image(systemName: "photo").font(.system(size: size * 0.3)).foregroundStyle(Theme.line)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.line, lineWidth: 1))
    }
}

/// Who took the photo and its licence (required by CC BY / BY-SA), linking to the Commons page.
struct PhotoCredit: View {
    let itemId: String?
    var body: some View {
        if let id = itemId, let c = ItemImages.credit(id), let e = ItemImages.entry(id) {
            let who = c.artist.isEmpty ? "Wikimedia Commons" : c.artist
            let text = (e.tag == "exact" ? "Photo: " : "Similar real item, photo: ") + "\(who), \(c.license)"
            if let u = URL(string: c.page) {
                Link(destination: u) { Text(text).lineLimit(1) }
                    .font(.system(size: 10)).foregroundStyle(Theme.khakiDim.opacity(0.8))
                    .help("Real-world placeholder photo from Wikimedia Commons: \(c.file). Click to open its page.")
            }
        }
    }
}
