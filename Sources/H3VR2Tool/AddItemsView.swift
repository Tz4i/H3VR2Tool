import SwiftUI

struct AddItemsView: View {
    @Environment(Model.self) private var model

    var body: some View {
        if let catalog = model.catalog {
            VStack(spacing: 0) {
                PageHeader(title: "Add items", subtitle: "Put guns, mags, ammo and gear straight into your inventory")
                HSplitView {
                    CatalogBrowser(catalog: catalog).frame(minWidth: 380)
                    CartPanel(catalog: catalog).frame(minWidth: 340, idealWidth: 390)
                }
            }
            .overlay { if !model.loaded { NotLoaded() } }
        } else {
            ContentUnavailableView("Item catalog missing", systemImage: "shippingbox",
                                   description: Text("catalog.json isn't in the app bundle. Rebuild with build.sh."))
        }
    }
}

struct CatalogBrowser: View {
    @Environment(Model.self) private var model
    let catalog: Catalog

    var body: some View {
        @Bindable var model = model
        let q = model.itemSearch.trimmingCharacters(in: .whitespaces)
        let list = catalog.spawnable.filter { item in
            (model.itemCategory == "All" || item.category == model.itemCategory || item.category.hasPrefix(model.itemCategory + "/"))
            && (q.isEmpty || item.name.localizedCaseInsensitiveContains(q) || item.shortId.localizedCaseInsensitiveContains(q))
        }
        let topLevel = Array(Set(catalog.categories.map { String($0.split(separator: "/").first ?? "") })).sorted()
        VStack(spacing: 0) {
            HStack {
                Picker("", selection: $model.itemCategory) {
                    Text("All").tag("All")
                    Divider()
                    ForEach(topLevel, id: \.self) { top in
                        Text(top).tag(top)
                        ForEach(catalog.categories.filter { $0.hasPrefix(top + "/") }, id: \.self) { sub in
                            Text("   " + sub.dropFirst(top.count + 1)).tag(sub)
                        }
                    }
                }
                .labelsHidden().frame(maxWidth: 200)
                TextField("Search items", text: $model.itemSearch).textFieldStyle(.roundedBorder)
            }
            .padding(10)
            List(list) { item in
                CatalogRow(item: item, catalog: catalog).listRowBackground(Theme.base)
            }
            .themedScroll()
            Text("\(list.count) items").font(.caption).foregroundStyle(Theme.khakiDim).padding(6)
        }
    }
}

struct CatalogRow: View {
    @Environment(Model.self) private var model
    let item: CatalogItem
    let catalog: Catalog

    var body: some View {
        HStack(spacing: 8) {
            ItemThumb(itemId: item.id, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).foregroundStyle(Theme.khaki)
                HStack(spacing: 8) {
                    Text(item.category.replacingOccurrences(of: "/", with: " › ")).foregroundStyle(Theme.khakiDim)
                    Text("\(item.w)×\(item.h) slots").foregroundStyle(Theme.khakiDim.opacity(0.7))
                    if let cap = item.capacity, item.isContainer, cap > 0 { Text("\(cap) rounds").foregroundStyle(Theme.khakiDim.opacity(0.7)) }
                }
                .font(.system(size: 11))
            }
            Spacer()
            if let n = model.owned[item.id], n > 0 {
                Badge(text: "you have \(n)", color: Theme.okGreen)
            } else if item.isGun {
                Badge(text: "not owned", color: Theme.mustard)
            }
            if item.isRound {
                Button("+ Box") { model.addAmmoBoxToCart(item) }.buttonStyle(SecondaryButtonStyle()).help("Ammo box with \(item.id.contains("GA_") ? 25 : 50) of this round")
            } else {
                Button { model.addToCart(item) } label: { Image(systemName: "plus").frame(width: 14, height: 14) }
                    .buttonStyle(SecondaryButtonStyle()).help("Add to the list")
            }
        }
        .controlSize(.small)
    }
}

struct CartPanel: View {
    @Environment(Model.self) private var model
    let catalog: Catalog

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("To add").font(Theme.display(24)).foregroundStyle(Theme.khaki).padding(.bottom, -4)
                Text("Your inventory has \(model.inventoryPages) pages and \(model.inventoryItems) items. New items go on new pages after page \(model.inventoryPages).")
                    .font(.system(size: 11.5)).foregroundStyle(Theme.khakiDim)
                Button { model.addChipToCart() } label: {
                    Label("Add a blueprint CHIP (\(catalog.blueprintIds.count) items)", systemImage: "memorychip")
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(model.cart.contains(where: \.isChip))
                .help("Insert it in the hub to unlock every spawner item in SpawnR. Use it after a game update to get the new items.")
                .padding(.top, 4)
                if model.catalogMismatch {
                    Label("Catalog is from game \(catalog.gameVersion), headset has \(model.gameVersion). Items added since then won't be listed; existing ones still work.", systemImage: "exclamationmark.triangle")
                        .font(.system(size: 11.5)).foregroundStyle(Theme.mustard)
                }
            }
            .padding(14)
            Divider().overlay(Theme.line)
            if model.cart.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "shippingbox").font(.system(size: 30, weight: .light)).foregroundStyle(Theme.khakiDim)
                    Text("Nothing on the list yet").font(Theme.display(22)).foregroundStyle(Theme.khaki)
                    Text("Press + next to an item. Guns come with 3 loaded mags and a box of their ammo unless you change it.")
                        .font(.callout).foregroundStyle(Theme.khakiDim).multilineTextAlignment(.center).frame(maxWidth: 280)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach($model.cart) { $line in CartRow(line: $line, catalog: catalog).listRowBackground(Theme.panel) }
                }
                .themedScroll()
            }
            Divider().overlay(Theme.line)
            VStack(spacing: 8) {
                let count = (try? InventoryEditor.entries(model.cart, catalog: catalog).count) ?? 0
                HStack {
                    Text(count == 1 ? "1 item" : "\(count) items").font(Theme.number(20)).foregroundStyle(Theme.khaki)
                    Spacer()
                    Button("Clear list") { model.cart.removeAll() }.buttonStyle(SecondaryButtonStyle()).disabled(model.cart.isEmpty)
                }
                Button {
                    model.run("Add items") { try await model.addCartToInventory() }
                } label: { Label("Add to inventory", systemImage: "tray.and.arrow.down.fill").frame(maxWidth: .infinity) }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.cart.isEmpty || !model.canWrite)
                Text("Close the game first. Your inventory is backed up, existing items are left exactly as they are, and the result is read back to check it.")
                    .font(.system(size: 11)).foregroundStyle(Theme.khakiDim)
                if !model.lastAdded.isEmpty {
                    Text("Added: " + summary(model.lastAdded)).font(.system(size: 11)).foregroundStyle(Theme.okGreen).lineLimit(3)
                }
            }
            .padding(14)
        }
        .background(Theme.panel)
    }

    func summary(_ labels: [String]) -> String {
        var counts: [(String, Int)] = []
        for l in labels { if let i = counts.firstIndex(where: { $0.0 == l }) { counts[i].1 += 1 } else { counts.append((l, 1)) } }
        return counts.map { $0.1 > 1 ? "\($0.1)× \($0.0)" : $0.0 }.joined(separator: ", ")
    }
}

struct CartRow: View {
    @Environment(Model.self) private var model
    @Binding var line: CartLine
    let catalog: Catalog

    var body: some View {
        let item = catalog.byId[line.itemId]
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(line.isChip ? "Blueprint CHIP" : line.isAmmoBox ? "Ammo box: \(item?.name ?? line.itemId)" : (item?.name ?? line.itemId))
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.khaki).lineLimit(1)
                Spacer()
                Stepper("× \(line.quantity)", value: $line.quantity, in: 1...50).fixedSize()
                Button(role: .destructive) { model.cart.removeAll { $0.id == line.id } } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless).foregroundStyle(Theme.khakiDim).help("Remove from the list")
            }
            if line.isChip {
                Text("Holds \(catalog.blueprintIds.count) blueprints. Take it out in the hub and insert it to upload them to SpawnR.")
                    .font(.caption).foregroundStyle(Theme.khakiDim)
            } else if let item, item.isGun {
                if let mag = catalog.bestMag(for: item) {
                    Stepper("+ \(line.extraMags) \(mag.loadableComponent != nil ? "loaded" : "empty") \(mag.name) each", value: $line.extraMags, in: 0...10).font(.caption)
                } else {
                    Text("Internal magazine – load it from an ammo box").font(.caption).foregroundStyle(Theme.khakiDim)
                }
                if let r = catalog.ammoBoxRound(for: item) {
                    Toggle("+ ammo box of \(r.name)", isOn: $line.withAmmoBox).font(.caption)
                }
            } else if let item, item.isContainer {
                if item.loadableComponent != nil {
                    Toggle("Loaded with \(item.capacity ?? 0) × \(catalog.byId[item.defaultRound ?? ""]?.name ?? "default round")", isOn: $line.loaded).font(.caption)
                } else {
                    Text("Added empty (this type's save format isn't known)").font(.caption).foregroundStyle(Theme.khakiDim)
                }
            }
        }
        .controlSize(.small)
        .padding(.vertical, 2)
    }
}
