import AppKit
import MacTendlyKit
import SwiftUI

private struct StorageListReveal: Equatable {
    let path: String
    let request = UUID()
}

/// Carte du stockage : liste des fichiers et visualisation liée au dossier courant.
struct StorageMapView: View {
    @ObservedObject var model: StorageMapModel
    @State private var reviewing = false
    @State private var showsBubbles = true
    @State private var reveal: StorageListReveal?

    var body: some View {
        ZStack(alignment: .bottom) {
            switch model.phase {
            case .start, .scanning: stage
            case .results: results
            }
            switch model.phase {
            case .start: RoundActionButton(title: "Analyser") { model.startScan() }
            case .scanning: RoundActionButton(title: "Stop", progress: nil, prominent: false) { model.stop() }
            case .results: EmptyView()
            }
        }
        .restartBar(model.phase == .results) { model.restart() }
        .sheet(isPresented: $reviewing) { ReviewSheet(model: model) }
    }

    // MARK: Accueil

    private var stage: some View {
        ModuleStage(art: .storageMap,
                    title: model.phase == .scanning ? "Analyse du stockage…" : "Carte du stockage",
                    subtitle: "Voyez ce qui occupe votre disque et faites de la place en quelques clics.",
                    capabilities: [Capability(symbol: "chart.pie", title: "Carte de votre stockage"),
                                   Capability(symbol: "eye", title: "Fichiers cachés inclus"),
                                   Capability(symbol: "folder", title: "Vue des dossiers volumineux")]) {
            if model.phase == .scanning {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(model.scannedCount) éléments parcourus").font(Theme.Typo.caption.monospacedDigit())
                    Text(model.currentPath).font(Theme.Typo.caption).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                }
            } else {
                Menu {
                    Picker("Disque ou dossier", selection: $model.target) {
                        ForEach(model.volumes) { v in Label(v.name, systemImage: "internaldrive").tag(v.path) }
                        if !model.volumes.contains(where: { $0.path == model.target }) {
                            Label(model.targetName, systemImage: "folder").tag(model.target)
                        }
                    }
                    Divider()
                    Button("Dossier…", systemImage: "folder") { model.chooseFolder() }
                } label: {
                    LocationLabel(name: model.targetName, symbol: model.volumes.contains { $0.path == model.target } ? "internaldrive" : "folder")
                }
                .menuStyle(.button).buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
            }
        }
    }

    // MARK: Carte

    private var results: some View {
        VStack(spacing: Theme.Spacing.m) {
            navigationBar
            if model.fullDiskAccess != .granted { FullDiskAccessBanner() }
            HStack(alignment: .top, spacing: Theme.Spacing.l) {
                StorageList(model: model, reveal: reveal).frame(width: 360)
                if let current = model.current {
                    VStack {
                        Picker("Vue de la carte", selection: $showsBubbles) {
                            Text("Bulles").tag(true)
                            Text("Anneaux").tag(false)
                        }
                        .pickerStyle(.segmented).fixedSize()
                        if showsBubbles {
                            StorageBubbleView(node: current, revision: model.version, hovered: $model.hovered) { child in
                                if let child, child.isDirectory { model.open(child) }
                                else { reveal = StorageListReveal(path: child?.id ?? StorageBubbles.remainderID) }
                            }
                            .id(current.id)
                        } else {
                            StorageRings(node: current, hovered: $model.hovered) { model.open($0) }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            HStack {
                if let r = model.lastReport, !r.trashed.isEmpty {
                    Label("\(Bytes.string(r.trashedBytes)) mis à la Corbeille", systemImage: "trash")
                        .font(Theme.Typo.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(model.selected.count) éléments sélectionnés").font(Theme.Typo.body)
                Text("|").foregroundStyle(.tertiary)
                Text(Bytes.string(model.selectedBytes)).font(Theme.Typo.body.monospacedDigit())
                Button("Examiner et supprimer") { reviewing = true }
                    .primaryAction().disabled(model.selected.isEmpty)
            }
        }
        .padding(Theme.Spacing.l)
        .onChange(of: model.current?.id) { model.hovered = nil; reveal = nil }
        .onChange(of: showsBubbles) { model.hovered = nil; reveal = nil }
    }

    private var navigationBar: some View {
        HStack(spacing: Theme.Spacing.s) {
            Button { model.goBack() } label: { Image(systemName: "chevron.left") }.disabled(!model.canGoBack)
            Button { model.goForward() } label: { Image(systemName: "chevron.right") }.disabled(!model.canGoForward)
            Spacer()
            ForEach(Array(model.breadcrumb.enumerated()), id: \.offset) { i, node in
                if i > 0 { Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary) }
                Button(i == 0 ? model.targetName : node.name) { model.jump(to: node) }
                    .buttonStyle(.plain).font(Theme.Typo.body.weight(i == model.breadcrumb.count - 1 ? .semibold : .regular))
            }
            Spacer()
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, Theme.Spacing.m).padding(.vertical, Theme.Spacing.s)
        .background(Theme.cardFill, in: Capsule())
    }
}

// MARK: - Liste de gauche

private struct StorageList: View {
    @ObservedObject var model: StorageMapModel
    let reveal: StorageListReveal?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if let node = model.current {
                HStack(spacing: Theme.Spacing.m) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: node.path)).resizable().frame(width: 36, height: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(node.parent == nil ? model.targetName : node.name).font(Theme.Typo.section)
                        Text("\(Bytes.string(node.size)) | \(node.itemCount) éléments").font(Theme.Typo.caption).foregroundStyle(.secondary)
                    }
                }
                Menu("Sélectionner") {
                    Button("Aucun") { model.selected = [:] }
                    Button("Tout ce qui est sélectionnable") {
                        for c in node.children where model.isSelectable(c) { model.selected[c.path] = c }
                    }
                }
                .menuStyle(.borderlessButton).menuSurface().font(Theme.Typo.caption)
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(node.children) { child in row(child).id(child.id) }
                            if node.otherCount > 0 {
                                HStack {
                                    Image(systemName: "ellipsis.circle").foregroundStyle(.secondary).frame(width: 22)
                                    Text("Autres éléments (\(node.otherCount))").font(Theme.Typo.body).foregroundStyle(.secondary)
                                    Spacer()
                                    Text(Bytes.string(node.otherSize)).font(Theme.Typo.caption.monospacedDigit()).foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 6).padding(.horizontal, Theme.Spacing.s)
                                .background(model.hovered == StorageBubbles.remainderID || reveal?.path == StorageBubbles.remainderID ? Theme.cardHover : .clear,
                                            in: RoundedRectangle(cornerRadius: Theme.Radius.row))
                                .onHover { model.hovered = $0 ? StorageBubbles.remainderID : nil }
                                .id(StorageBubbles.remainderID)
                            }
                        }
                    }
                    .onChange(of: reveal) {
                        guard let reveal = reveal?.path else { return }
                        if reveal == StorageBubbles.remainderID, node.otherCount == 0 {
                            let groupedIDs = StorageBubbles(node: node).groupedNodeIDs
                            if let grouped = node.children.first(where: { groupedIDs.contains($0.id) }) {
                                proxy.scrollTo(grouped.id, anchor: .center)
                            }
                        } else { proxy.scrollTo(reveal, anchor: .center) }
                    }
                }
                if let scan = model.scan, scan.unreadable > 0 {
                    Label("\(scan.unreadable) dossiers illisibles sans accès complet au disque", systemImage: "lock")
                        .font(Theme.Typo.caption).foregroundStyle(.secondary)
                }
                if let v = model.targetVolume, let capacity = v.capacity, capacity.total > 0 {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(v.name).font(Theme.Typo.caption.weight(.semibold))
                            Spacer()
                            Text(Bytes.string(capacity.total)).font(Theme.Typo.caption).foregroundStyle(.secondary)
                        }
                        if let used = capacity.used {
                            ProgressView(value: Double(used), total: Double(capacity.total))
                                .accessibilityLabel("Espace occupé")
                            Text("\(Bytes.string(used)) utilisés sur \(Bytes.string(capacity.total))")
                        }
                        if let free = capacity.free {
                            Text("\(Bytes.string(free)) libres maintenant")
                        }
                        if let available = capacity.availableForImportantUsage {
                            Text("\(Bytes.string(available)) disponibles selon macOS")
                        }
                        if let reclaimable = capacity.potentiallyReclaimable, reclaimable > 0 {
                            Text("Dont \(Bytes.string(reclaimable)) récupérables selon l’estimation de macOS.")
                                .help("macOS peut libérer ces données quand il a besoin de place.")
                        }
                    }
                    .font(Theme.Typo.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(Theme.Spacing.m)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.hairline))
    }

    private func row(_ child: StorageNode) -> some View {
        let selectable = model.isSelectable(child)
        return HStack(spacing: Theme.Spacing.s) {
            Toggle("", isOn: Binding(get: { model.selected[child.path] != nil }, set: { _ in model.toggle(child) }))
                .toggleStyle(Checkbox(showsLabel: false)).disabled(!selectable)
                .help(selectable ? "" : String(localized: "Élément système protégé"))
            Image(nsImage: NSWorkspace.shared.icon(forFile: child.path)).resizable().frame(width: 20, height: 20)
            Text(child.name).font(Theme.Typo.body).lineLimit(1)
            Spacer()
            Text(Bytes.string(child.size)).font(Theme.Typo.caption.monospacedDigit()).foregroundStyle(.secondary)
            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(child.isDirectory ? .tertiary : .quinary)
        }
        .padding(.vertical, 5).padding(.horizontal, Theme.Spacing.s)
        .background(model.hovered == child.path || reveal?.path == child.path ? Theme.cardHover : .clear,
                    in: RoundedRectangle(cornerRadius: Theme.Radius.row))
        .contentShape(Rectangle())
        .onHover { model.hovered = $0 ? child.path : nil }
        .onTapGesture(count: 2) { model.open(child) }
        .onTapGesture { if child.isDirectory { model.open(child) } }
        .filePreview(URL(fileURLWithPath: child.path)) {
            if child.isDirectory { Button("Ouvrir") { model.open(child) } }
        }
    }
}

// MARK: - Anneaux

/// Visualisation propre à MacTendly : deux anneaux (enfants, puis petits-enfants).
private struct StorageRings: View {
    let node: StorageNode
    @Binding var hovered: String?
    let open: (StorageNode) -> Void

    private var segments: [(StorageNode?, Double, Int)] {
        let total = Double(max(node.size, 1))
        var segs: [(StorageNode?, Double, Int)] = []
        var shown: Int64 = 0
        for (i, c) in node.children.prefix(14).enumerated() where Double(c.size) / total > 0.004 {
            segs.append((c, Double(c.size) / total, i))
            shown += c.size
        }
        let rest = node.size - shown
        if rest > 0 { segs.append((nil, Double(rest) / total, 99)) }
        return segs
    }

    var body: some View {
        GeometryReader { geo in
            let r = min(geo.size.width, geo.size.height) / 2 - 8
            let c = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            ZStack {
                Canvas { ctx, _ in
                    var start = -90.0
                    for (child, frac, i) in segments {
                        let end = start + frac * 360
                        let color = child == nil ? Color.secondary.opacity(0.25)
                            : Theme.accent.opacity(max(0.25, 1 - Double(i) * 0.06) * (child?.isDirectory == true ? 1 : 0.6))
                        let lifted = child != nil && hovered == child?.path
                        arc(ctx, c, r * 0.46, r * (lifted ? 0.80 : 0.76), start, end, color)
                        if let child, child.isDirectory, child.size > 0 {
                            var s2 = start
                            for g in child.children.prefix(8) {
                                let e2 = s2 + (end - start) * Double(g.size) / Double(child.size)
                                if e2 - s2 > 1 { arc(ctx, c, r * 0.79, r * 0.98, s2, e2, color.opacity(0.55)) }
                                s2 = e2
                            }
                        }
                        start = end
                    }
                }
                .contentShape(Circle())
                .onContinuousHover { phase in
                    if case .active(let p) = phase { hovered = hit(p, c, r)?.path } else { hovered = nil }
                }
                .onTapGesture { location in if let n = hit(location, c, r) { open(n) } }
                VStack(spacing: 2) {
                    let h = node.children.first { $0.path == hovered }
                    Text(h?.name ?? (node.parent == nil ? "" : node.name)).font(Theme.Typo.caption).foregroundStyle(.secondary).lineLimit(1)
                    Text(Bytes.string(h?.size ?? node.size)).font(Theme.Typo.figure)
                        .lineLimit(1).minimumScaleFactor(0.5)
                }
                .frame(width: r * 0.8)
                .allowsHitTesting(false)
            }
        }
    }

    private func hit(_ p: CGPoint, _ c: CGPoint, _ r: Double) -> StorageNode? {
        let dx = p.x - c.x, dy = p.y - c.y
        let dist = (dx * dx + dy * dy).squareRoot()
        guard dist > r * 0.46, dist < r * 0.98 else { return nil }
        var angle = atan2(dy, dx) * 180 / .pi + 90
        if angle < 0 { angle += 360 }
        var start = 0.0
        for (child, frac, _) in segments {
            if angle < start + frac * 360 { return child }
            start += frac * 360
        }
        return nil
    }

    private func arc(_ ctx: GraphicsContext, _ c: CGPoint, _ inner: Double, _ outer: Double, _ from: Double, _ to: Double, _ color: Color) {
        guard to - from > 0.3 else { return }
        var p = Path()
        p.addArc(center: c, radius: outer, startAngle: .degrees(from + 0.3), endAngle: .degrees(to - 0.3), clockwise: false)
        p.addArc(center: c, radius: inner, startAngle: .degrees(to - 0.3), endAngle: .degrees(from + 0.3), clockwise: true)
        p.closeSubpath()
        ctx.fill(p, with: .color(color))
    }
}

// MARK: - Revue avant Corbeille

private struct ReviewSheet: View {
    @ObservedObject var model: StorageMapModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirm = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text("Examiner et supprimer").font(Theme.Typo.section)
            Text("Ces éléments iront dans la Corbeille. Ils resteront récupérables jusqu'à ce que vous la vidiez.")
                .font(Theme.Typo.caption).foregroundStyle(.secondary)
            List {
                ForEach(model.selected.values.sorted { $0.size > $1.size }) { node in
                    HStack {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: node.path)).resizable().frame(width: 20, height: 20)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(node.name)
                            Text(node.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                .font(Theme.Typo.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        Text(Bytes.string(node.size)).monospacedDigit().foregroundStyle(.secondary)
                        Button { model.selected[node.path] = nil } label: { Image(systemName: "xmark.circle") }.buttonStyle(.borderless)
                    }
                    .filePreview(URL(fileURLWithPath: node.path))
                }
            }
            .frame(minHeight: 220)
            HStack {
                Spacer()
                Button("Annuler") { dismiss() }
                Button("Mettre à la Corbeille") { confirm = true }.primaryAction().disabled(model.selected.isEmpty)
            }
        }
        .padding(Theme.Spacing.l)
        .frame(width: 560)
        .confirmationDialog("Mettre \(Bytes.string(model.selectedBytes)) à la Corbeille ?", isPresented: $confirm) {
            Button("Mettre à la Corbeille", role: .destructive) {
                model.moveSelectionToTrash()
                dismiss()
            }
        } message: {
            Text("L'espace sera libéré quand vous viderez la Corbeille.")
        }
    }
}
