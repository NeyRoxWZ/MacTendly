import AppKit
import MacTendlyKit
import SwiftUI

/// Gestionnaire détaillé en trois colonnes :
/// catégories | groupes | éléments. Barre du haut : Retour, titre, recherche, tri.
/// Barre du bas : total sélectionné, bouton Nettoyer.
struct CleanupManager: View {
    @ObservedObject var model: CleanupModel
    let onClean: () -> Void
    @EnvironmentObject private var exclusions: ExclusionStore
    @State private var group: String?
    @State private var query = ""
    @State private var sortBySize = true

    private var categoryItems: [CleanupItem] { model.items(model.managerCategory) }

    private var groups: [(String, [CleanupItem])] {
        Dictionary(grouping: categoryItems, by: \.rule.group)
            .map { ($0.key, $0.value) }
            .sorted { size($0.1) > size($1.1) }
    }

    private var visibleItems: [CleanupItem] {
        let g = group ?? groups.first?.0
        var items = categoryItems.filter { $0.rule.group == g }
        if !query.isEmpty {
            items = items.filter { CleanupModel.displayName($0).localizedCaseInsensitiveContains(query) || $0.id.localizedCaseInsensitiveContains(query) }
        }
        return sortBySize ? items.sorted { $0.finding.allocatedBytes > $1.finding.allocatedBytes }
                          : items.sorted { CleanupModel.displayName($0).localizedStandardCompare(CleanupModel.displayName($1)) == .orderedAscending }
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            HStack(spacing: 0) {
                categoryColumn.frame(width: 224)
                Divider()
                groupColumn.frame(width: 262)
                Divider()
                itemColumn
            }
            Divider()
            bottomBar
        }
        .managerPanel()
        .onChange(of: model.managerCategory) { group = nil }
    }

    // MARK: Barres

    private var topBar: some View {
        HStack {
            Button("Retour", systemImage: "chevron.left") { model.showManager = false }.buttonStyle(.borderless)
            Spacer()
            Text("Gestionnaire Nettoyage").font(Theme.Typo.section)
            Spacer()
            TextField("Rechercher", text: $query).searchSurface().frame(width: 160)
            Picker("Trier par", selection: $sortBySize) {
                Text("Taille").tag(true)
                Text("Nom").tag(false)
            }
            .buttonStyle(.borderless).menuSurface()
        }
        .padding(.horizontal, Theme.Spacing.l).padding(.vertical, Theme.Spacing.m)
    }

    private var bottomBar: some View {
        HStack {
            Spacer()
            Text("\(model.selected.count) éléments sélectionnés").font(Theme.Typo.body)
            Text("|").foregroundStyle(.tertiary)
            Text(Bytes.string(model.selectedBytes(model.scan.items))).font(Theme.Typo.body.monospacedDigit())
            Spacer()
            Button("Nettoyer", action: onClean).primaryAction().disabled(model.selected.isEmpty)
        }
        .padding(.horizontal, Theme.Spacing.l).padding(.vertical, Theme.Spacing.s)
    }

    // MARK: Colonnes

    private var categoryColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(model.scope, id: \.self) { c in
                    SelectableRow(isSelected: model.managerCategory == c) { model.managerCategory = c } label: {
                        Text(CleanupModel.title(c)).font(Theme.Typo.body)
                        Spacer()
                        Text(Bytes.string(model.scan.bytes(in: c))).font(Theme.Typo.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(Theme.Spacing.s)
        }
    }

    private var groupColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                Text(CleanupModel.title(model.managerCategory)).font(Theme.Typo.section).padding(Theme.Spacing.s)
                ForEach(groups, id: \.0) { g, items in
                    SelectableRow(isSelected: (group ?? groups.first?.0) == g) { group = g } label: {
                        GlyphBadge(symbol: CleanupModel.groupSymbol(g))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(CleanupModel.groupTitle(g)).font(Theme.Typo.body.weight(.medium))
                            Text(Bytes.string(size(items))).font(Theme.Typo.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        let sel = model.selectedBytes(items)
                        if sel > 0 {
                            Text(Bytes.string(sel)).font(Theme.Typo.caption.weight(.semibold).monospacedDigit()).foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Theme.action, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                    }
                }
            }
            .padding(Theme.Spacing.s)
        }
    }

    private var itemColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                if let first = visibleItems.first {
                    Text(CleanupModel.groupTitle(first.rule.group)).font(Theme.Typo.section)
                    Text(first.rule.explanation.current).font(Theme.Typo.caption).foregroundStyle(.secondary)
                    HStack {
                        Text("Sélectionner :").font(Theme.Typo.caption).foregroundStyle(.secondary)
                        Button("Tout") { model.selected.formUnion(visibleItems.map(\.id)) }.buttonStyle(.plain).foregroundStyle(Theme.link)
                        Button("Rien") { model.selected.subtract(visibleItems.map(\.id)) }.buttonStyle(.plain).foregroundStyle(Theme.link)
                    }
                }
                ForEach(visibleItems) { item in
                    ItemLine(item: item, isOn: model.selected.contains(item.id)) { model.toggle(item) }
                        .filePreview(item.finding.url) {
                            Button("Ajouter à la liste d'exclusion") {
                                exclusions.add(item.finding.url)
                                model.selected.remove(item.id)
                            }
                        }
                }
            }
            .padding(Theme.Spacing.l)
        }
    }

    private func size(_ items: [CleanupItem]) -> Int64 { items.reduce(0) { $0 + $1.finding.allocatedBytes } }
}

/// Ligne sélectionnable sans `List(selection:)` (qui perturbe la barre latérale).
struct SelectableRow<Label: View>: View {
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder var label: Label

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.s) { label }
                .padding(.horizontal, Theme.Spacing.s).padding(.vertical, 7)
                .background(isSelected ? Theme.action.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Ligne d'élément : case, icône, nom, explication, taille.
private struct ItemLine: View {
    let item: CleanupItem
    let isOn: Bool
    let toggle: () -> Void
    @State private var info = false

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            Toggle("", isOn: Binding(get: { isOn }, set: { _ in toggle() })).toggleStyle(Checkbox(showsLabel: false))
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.finding.url.path))
                .resizable().frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(CleanupModel.displayName(item)).font(Theme.Typo.body).lineLimit(1)
                Text(item.finding.url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .font(Theme.Typo.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if item.finding.risk != .safe { RiskTag(level: item.finding.risk == .caution ? .caution : .manual).fixedSize() }
            Button { info.toggle() } label: { Image(systemName: "info.circle") }
                .buttonStyle(.borderless)
                .help("Pourquoi cet élément ?")
                .popover(isPresented: $info) { RuleInfo(item: item) }
            Text(Bytes.string(item.finding.allocatedBytes)).font(Theme.Typo.body.monospacedDigit()).foregroundStyle(.secondary)
                .frame(width: 64, alignment: .trailing)
        }
        .padding(.vertical, 4)
    }
}

/// Explication déterministe d'un élément (base de connaissances), sources comprises.
private struct RuleInfo: View {
    let item: CleanupItem

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text(item.rule.title.current).font(Theme.Typo.section)
            Text(item.rule.explanation.current).font(Theme.Typo.body)
            Label(item.rule.consequence.current, systemImage: "arrow.uturn.backward.circle").font(Theme.Typo.body)
            Divider()
            Text(item.finding.mode == .delete ? "Suppression directe (recréé automatiquement)" : "Mis à la Corbeille (restaurable)")
                .font(Theme.Typo.caption)
            Text("Source : \(item.rule.source)").font(Theme.Typo.caption).foregroundStyle(.secondary)
        }
        .padding(Theme.Spacing.l)
        .frame(width: 340, alignment: .leading)
    }
}
