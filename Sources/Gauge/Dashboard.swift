import SwiftUI

// MARK: - Native neutrals, with separate colors for each resource

func tone(_ light: UInt32, _ dark: UInt32) -> Color {
    Color(nsColor: NSColor(name: nil) { appearance in
        let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        return NSColor(srgbRed: CGFloat(hex >> 16 & 0xff) / 255, green: CGFloat(hex >> 8 & 0xff) / 255, blue: CGFloat(hex & 0xff) / 255, alpha: 1)
    })
}

enum Palette {
    static let surface = tone(0xfcfcfb, 0x1a1a19), hover = tone(0xf3f2ef, 0x262624)
    static let well = tone(0xefeee9, 0x242422), thumb = tone(0xffffff, 0x3a3a36)
    static let ink = tone(0x252522, 0xf0efec), ink2 = tone(0x52514e, 0xc3c2b7), ink3 = tone(0x73716b, 0xaaa69f)
    static let track = tone(0xe8e7e2, 0x353530)
    static let apps = tone(0x087d6b, 0x75d0b1), wired = tone(0x9460bf, 0xc5a2e5)
    static let compressed = tone(0xb08329, 0xe4bb62), storage = tone(0xba6038, 0xe5a57b)
    static let cpu = tone(0x2568a6, 0x72b4f0), system = tone(0xc25450, 0xeb8682)
    static let good = tone(0x237548, 0x74cda4), warning = tone(0x916300, 0xe4bb62), critical = tone(0xb53030, 0xf08080)
}

extension View {
    /// Keyboard focus only, so a click doesn't select the row. macOS 13 can't separate the two, so there a click selects it too.
    @ViewBuilder func rowFocus() -> some View {
        if #available(macOS 14, *) { focusable(interactions: .activate) } else { focusable() }
    }
    /// macOS 13 has no key handlers in SwiftUI; there the arrows do nothing and Tab still moves between the panels.
    @ViewBuilder func arrowKeys(left: @escaping () -> Void, right: @escaping () -> Void) -> some View {
        if #available(macOS 14, *) {
            onKeyPress(.leftArrow) { left(); return .handled }.onKeyPress(.rightArrow) { right(); return .handled }
        } else { self }
    }
}

/// A scrolling list that reaches into the window's 8 pt side margins, so the scroll bar sits in the margin instead of over the numbers.
struct Rows<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView { VStack(spacing: 0) { content }.padding(.horizontal, 8) }.padding(.horizontal, -8)
    }
}

struct Dashboard: View {
    enum Resource: CaseIterable { case memory, storage, cpu, battery, network }
    @ObservedObject var model: Model
    @State private var resource: Resource = .memory
    @State private var hoveredSample: Sample?

    var available: [Resource] {
        model.bat == nil ? [.memory, .storage, .cpu, .network] : Resource.allCases
    }

    func select(_ next: Resource) {
        hoveredSample = nil
        resource = next
        model.trackNetwork = (next == .network)
        if next == .network { model.sampleNetworkProcs() }
    }

    func step(_ delta: Int) {
        let all = available
        if let i = all.firstIndex(of: resource), all.indices.contains(i + delta) { select(all[i + delta]) }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    panel(.memory, hint: "Show top apps by memory") { MemoryPanel(model: model) }
                    panel(.storage, hint: "Show largest items") { DiskPanel(model: model) }
                    panel(.cpu, hint: "Show top apps by CPU") { CPUPanel(model: model) }
                }
                HStack(spacing: 4) {
                    if model.bat != nil {
                        strip(.battery, hint: "Show battery and top energy apps") { BatteryStrip(model: model) }
                        Rectangle().fill(Palette.track).frame(width: 1, height: 14)
                            .opacity(resource == .battery || resource == .network ? 0 : 0.8)
                    }
                    strip(.network, hint: "Show live network speed and top apps") { NetworkStrip(model: model) }
                }
            }
            .padding(6)
            .arrowKeys(left: { step(-1) }, right: { step(1) })
            Divider()
            SwiftUI.Group {
                switch resource {
                case .memory:
                    MetricList(title: "Top apps",
                               meta: hoveredText(format: { bytes(Int64($0.rounded()), .memory) })
                                    ?? (model.mem.swap > 500_000_000 ? "\(bytes(model.mem.swap, .memory)) swap" : ""),
                               samples: model.memHistory, minSpan: Double(max(model.mem.total, 1)) * 0.18, zeroFloor: false,
                               color: Palette.apps, hovered: $hoveredSample, rows: model.rows, model: model)
                case .storage:
                    Explorer(model: model)
                case .cpu:
                    MetricList(title: "Top apps",
                               meta: hoveredText(format: pct) ?? "User \(pct(model.cpu.user)) · System \(pct(model.cpu.system))",
                               samples: model.cpuHistory, minSpan: 0.30, zeroFloor: true,
                               color: Palette.cpu, hovered: $hoveredSample, rows: model.cpuRows, model: model)
                case .battery:
                    MetricList(title: "Top energy apps",
                               meta: hoveredText(format: watts) ?? batteryMeta,
                               samples: model.batHistory, minSpan: 8, zeroFloor: false,
                               color: batteryTint, hovered: $hoveredSample, rows: model.energyRows, model: model)
                case .network:
                    MetricList(title: "Top network apps",
                               meta: hoveredText(format: rate) ?? "↓ \(rate(model.net.down)) · ↑ \(rate(model.net.up))",
                               samples: model.netHistory, minSpan: 100_000, zeroFloor: true,
                               color: Palette.cpu, hovered: $hoveredSample, rows: model.netRows, model: model,
                               emptyText: "No active transfers")
                }
            }
            .padding(.horizontal, 8).padding(.top, 4).padding(.bottom, 10)
            // Same height on every tab; the lists scroll inside it. 384 cuts both lists mid-row (36 pt app rows, 44 pt storage rows), which shows they scroll
            .frame(height: 384, alignment: .top)
        }
        .frame(width: 432)
        .foregroundStyle(Palette.ink)
        .tint(Palette.ink)
        .background(Palette.surface)
    }

    private func panel<Content: View>(_ target: Resource, hint: String, @ViewBuilder content: () -> Content) -> some View {
        Button { select(target) } label: { content() }
            .buttonStyle(.plain)
            .background(RoundedRectangle(cornerRadius: 10).fill(resource == target ? Palette.hover : .clear))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(resource == target ? Palette.track : .clear))
            .accessibilityAddTraits(resource == target ? .isSelected : [])
            .accessibilityHint(hint)
    }

    private func strip<Content: View>(_ target: Resource, hint: String, @ViewBuilder content: () -> Content) -> some View {
        Button { select(target) } label: { content() }
            .buttonStyle(.plain)
            .background(RoundedRectangle(cornerRadius: 8).fill(resource == target ? Palette.hover : .clear))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(resource == target ? Palette.track : .clear))
            .accessibilityAddTraits(resource == target ? .isSelected : [])
            .accessibilityHint(hint)
    }

    private func hoveredText(format: (Double) -> String) -> String? {
        guard let s = hoveredSample else { return nil }
        let secs = max(0, Int(Date.now.timeIntervalSince(s.at).rounded()))
        let ago = secs < 2 ? "now" : secs < 60 ? "\(secs)s ago" : "\(secs / 60)m \(secs % 60)s ago"
        return "\(format(s.value)) · \(ago)"
    }

    private var batteryTint: Color {
        guard let b = model.bat else { return Palette.good }
        if !b.plugged && !b.charging {
            if b.percent <= 10 { return Palette.critical }
            if b.percent <= 20 { return Palette.warning }
        }
        return Palette.good
    }

    private var batteryMeta: String {
        guard let b = model.bat else { return "" }
        var parts: [String] = []
        if let mins = b.minutesLeft { parts.append(durationText(mins) + (b.charging ? " to full" : " left")) }
        else if b.charging { parts.append("Charging") }
        else if b.plugged { parts.append("Plugged in") }
        if let h = b.health { parts.append("\(h)% health") }
        if b.cycles > 0 { parts.append("\(b.cycles) cycles") }
        return parts.joined(separator: " · ")
    }
}

struct BatteryStrip: View {
    @ObservedObject var model: Model

    var body: some View {
        let b = model.bat ?? Battery()
        let tint: Color = b.charging ? Palette.good : (!b.plugged && b.percent <= 10 ? Palette.critical : !b.plugged && b.percent <= 20 ? Palette.warning : Palette.ink)
        HStack(spacing: 6) {
            Text("Battery").font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.ink2)
            Spacer(minLength: 4)
            HStack(spacing: 4) {
                if b.charging {
                    Image(systemName: "bolt.fill").font(.system(size: 9)).foregroundStyle(Palette.good)
                }
                Text("\(b.percent)%").font(.system(size: 11, weight: .semibold)).foregroundStyle(tint)
                if b.watts >= 0.1 {
                    Text("·").foregroundStyle(Palette.ink3)
                    Text(watts(b.watts)).font(.system(size: 10)).foregroundStyle(Palette.ink3)
                }
            }
            .monospacedDigit().lineLimit(1)
        }
        .padding(.horizontal, 10).frame(maxWidth: .infinity).frame(height: 30)
        .contentShape(Rectangle())
        .help("\(b.percent)% · \(watts(b.watts))" + (b.health.map { " · \($0)% health" } ?? "") + (b.cycles > 0 ? " · \(b.cycles) cycles" : ""))
        .accessibilityElement(children: .combine)
    }
}

struct NetworkStrip: View {
    @ObservedObject var model: Model

    var body: some View {
        let n = model.net
        HStack(spacing: 6) {
            Text("Network").font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.ink2)
            Spacer(minLength: 4)
            HStack(spacing: 6) {
                Text("↓ \(rate(n.down))").font(.system(size: 10.5, weight: n.down >= 1000 ? .medium : .regular))
                    .foregroundStyle(n.down >= 1000 ? Palette.ink : Palette.ink3)
                Text("↑ \(rate(n.up))").font(.system(size: 10)).foregroundStyle(Palette.ink3)
            }
            .monospacedDigit().lineLimit(1)
        }
        .padding(.horizontal, 10).frame(maxWidth: .infinity).frame(height: 30)
        .contentShape(Rectangle())
        .help("Download \(rate(n.down)) · Upload \(rate(n.up))")
        .accessibilityElement(children: .combine)
    }
}

struct MetricList: View {
    let title: String, meta: String, samples: [Sample], minSpan: Double, zeroFloor: Bool, color: Color
    @Binding var hovered: Sample?
    let rows: [AppRow]
    @ObservedObject var model: Model
    var emptyText: String? = nil

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(title).fontWeight(.medium)
                Spacer(minLength: 4)
                if !meta.isEmpty { Text(meta).monospacedDigit().lineLimit(1).truncationMode(.tail) }
            }
            .font(.system(size: 11)).foregroundStyle(Palette.ink2)
            .padding(.horizontal, 8).frame(height: 28)
            Sparkline(samples: samples, minSpan: minSpan, zeroFloor: zeroFloor, color: color, hovered: $hovered)
            if rows.isEmpty, let emptyText {
                Text(emptyText).font(.system(size: 12)).foregroundStyle(Palette.ink3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Rows { ForEach(rows) { AppRowView(row: $0, model: model) } }
            }
        }
    }
}

struct Sparkline: View {
    let samples: [Sample], minSpan: Double, zeroFloor: Bool, color: Color
    @Binding var hovered: Sample?

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let loVal = samples.map(\.value).min() ?? 0
            let hiVal = samples.map(\.value).max() ?? 0
            let (low, span): (Double, Double) = {
                if zeroFloor { return (0, max(minSpan, hiVal * 1.15, 1e-6)) }
                let range = hiVal - loVal
                let s = max(minSpan, range * 1.4, 1e-6)
                let mid = (loVal + hiVal) / 2
                return (max(0, mid - s / 2), s)
            }()
            let pts: [CGPoint] = {
                guard samples.count >= 2 else {
                    let y = h - 4 - CGFloat(min(1, max(0, ((samples.last?.value ?? 0) - low) / span))) * (h - 8)
                    return [CGPoint(x: 0, y: y), CGPoint(x: w, y: y)]
                }
                return samples.enumerated().map { i, s in
                    let x = w * CGFloat(i) / CGFloat(samples.count - 1)
                    let y = h - 4 - CGFloat(min(1, max(0, (s.value - low) / span))) * (h - 8)
                    return CGPoint(x: x, y: y)
                }
            }()
            ZStack {
                Path { p in
                    guard let first = pts.first, let last = pts.last else { return }
                    p.move(to: CGPoint(x: first.x, y: h))
                    pts.forEach { p.addLine(to: $0) }
                    p.addLine(to: CGPoint(x: last.x, y: h))
                    p.closeSubpath()
                }
                .fill(LinearGradient(colors: [color.opacity(0.14), color.opacity(0)], startPoint: .top, endPoint: .bottom))

                Path { p in
                    guard let first = pts.first else { return }
                    p.move(to: first)
                    pts.dropFirst().forEach { p.addLine(to: $0) }
                }
                .stroke(color.opacity(0.85), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))

                if let hovered, let idx = samples.firstIndex(of: hovered), pts.indices.contains(idx) {
                    let pt = pts[idx]
                    Path { p in p.move(to: CGPoint(x: pt.x, y: 2)); p.addLine(to: CGPoint(x: pt.x, y: h)) }
                        .stroke(Palette.track, lineWidth: 1)
                    Circle().fill(color).frame(width: 5, height: 5).position(pt)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let loc):
                    guard samples.count >= 2, w > 0 else { hovered = samples.last; return }
                    let i = min(samples.count - 1, max(0, Int((loc.x / w * CGFloat(samples.count - 1)).rounded())))
                    hovered = samples[i]
                case .ended:
                    hovered = nil
                }
            }
        }
        .frame(height: 32)
        .padding(.horizontal, 8)
        .padding(.bottom, 4)
        .accessibilityHidden(true)
    }
}

struct MemoryPanel: View {
    @ObservedObject var model: Model

    var body: some View {
        let m = model.mem
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Memory").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ink2)
                Spacer(minLength: 4)
                Pressure(level: m.pressure)
            }
            .frame(height: 14)
            Figure(value: bytes(m.used, .memory), caption: "used")
            Text("of \(bytes(m.total, .memory))").font(.system(size: 10)).foregroundStyle(Palette.ink3)
            StackedBar(parts: [(m.app, Palette.apps), (m.wired, Palette.wired), (m.compressed, Palette.compressed)], total: m.total, track: Palette.track)
                .padding(.top, 4)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .help("Apps \(bytes(m.app, .memory)) · Wired \(bytes(m.wired, .memory)) · Compressed \(bytes(m.compressed, .memory))")
        .accessibilityElement(children: .combine)
    }
}

struct DiskPanel: View {
    @ObservedObject var model: Model

    var body: some View {
        let s = model.space, used = max(0, s.total - s.free)
        VStack(alignment: .leading, spacing: 8) {
            Text("Storage").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ink2)
                .frame(height: 14)
            Figure(value: bytes(s.free), caption: "free")
            Text("of \(bytes(s.total))").font(.system(size: 10)).foregroundStyle(Palette.ink3)
            StackedBar(parts: [(used, Double(used) / Double(max(s.total, 1)) > 0.9 ? Palette.critical : Palette.storage)], total: s.total, track: Palette.track)
                .padding(.top, 4)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .help("\(bytes(used)) used · \(bytes(s.free)) available")
        .accessibilityElement(children: .combine)
    }
}

struct CPUPanel: View {
    @ObservedObject var model: Model

    var body: some View {
        let c = model.cpu, g = model.gpuUsed
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("CPU").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ink2)
                Spacer(minLength: 4)
                Text("GPU \(pct(g))").font(.system(size: 10)).monospacedDigit().foregroundStyle(g > 0.9 ? Palette.warning : Palette.ink3)
            }
            .frame(height: 14)
            Figure(value: "\(Int((c.used * 100).rounded())) %", caption: "used")
            Text("\(ProcessInfo.processInfo.activeProcessorCount) cores").font(.system(size: 10)).foregroundStyle(Palette.ink3)
            StackedBar(parts: [(Int64((c.user * 1000).rounded()), Palette.cpu), (Int64((c.system * 1000).rounded()), Palette.system)], total: 1000, track: Palette.track)
                .padding(.top, 4)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .help("User \(pct(c.user)) · System \(pct(c.system)) · GPU \(pct(g))")
        .accessibilityElement(children: .combine)
    }
}

struct Pressure: View {
    let level: Int32

    var body: some View {
        let (label, icon, color) = level >= 4 ? ("Critical", "exclamationmark.octagon.fill", Palette.critical)
            : level >= 2 ? ("Elevated", "exclamationmark.triangle.fill", Palette.warning)
            : ("Normal", "checkmark.circle.fill", Palette.good)
        Label(label, systemImage: icon).font(.system(size: 10)).lineLimit(1).fixedSize().foregroundStyle(color)
            .accessibilityLabel("\(label) memory pressure")
    }
}

struct Figure: View {
    let value: String, caption: String

    var body: some View {
        let parts = value.split(separator: " ", maxSplits: 1)
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(parts.first ?? "0").font(.system(size: 26, weight: .semibold)).tracking(-1)
            if parts.count == 2 { Text(parts[1]).font(.system(size: 14, weight: .medium)) }
            Text(caption).font(.system(size: 11)).foregroundStyle(Palette.ink2)
        }
        .monospacedDigit().fixedSize()
    }
}

struct StackedBar: View {
    let parts: [(Int64, Color)], total: Int64, track: Color

    var body: some View {
        GeometryReader { g in
            let room = max(0, g.size.width - 2 * CGFloat(parts.count))
            HStack(spacing: 2) {
                ForEach(parts.indices, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1).fill(parts[i].1)
                        .frame(width: max(0, room * CGFloat(parts[i].0) / CGFloat(max(total, 1))))
                }
                RoundedRectangle(cornerRadius: 1).fill(track)
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

struct ConfirmButton: View {
    let title: String, confirm: String, action: () -> Void
    @State private var armed = false

    var body: some View {
        Button(armed ? confirm : title) {
            if armed { action(); armed = false } else { armed = true }
        }
        .buttonStyle(.bordered).controlSize(.small).tint(armed ? .red : nil)
        .task(id: armed) {
            guard armed else { return }
            do { try await Task.sleep(for: .seconds(3)); armed = false } catch { }
        }
    }
}

struct AppRowView: View {
    let row: AppRow
    @ObservedObject var model: Model
    @State private var hover = false
    @FocusState private var focused: Bool

    var body: some View {
        let quitting = model.quitting.contains(row.id)
        HStack(spacing: 9) {
            if let icon = row.icon {
                Image(nsImage: icon).resizable().frame(width: 23, height: 23)
            } else {
                Image(systemName: row.quit == nil ? "lock.fill" : "terminal")
                    .font(.system(size: 14)).foregroundStyle(Palette.ink2)
                    .frame(width: 23, height: 23).background(Palette.track, in: RoundedRectangle(cornerRadius: 5))
            }
            Text(row.name).lineLimit(1).truncationMode(.middle)
                .foregroundStyle(row.quit == nil || quitting ? Palette.ink3 : Palette.ink)
            Spacer(minLength: 6)
            ZStack(alignment: .trailing) {
                if quitting {
                    Text("Quitting…").foregroundStyle(Palette.ink3)
                } else {
                    Text(row.value).monospacedDigit().foregroundStyle(Palette.ink2)
                        .opacity((hover || focused) && row.quit != nil ? 0 : 1)
                    if hover || focused, row.quit != nil {
                        Button("Quit") { model.quit(row, force: false) }.buttonStyle(.bordered).controlSize(.small)
                    }
                }
            }
            .frame(width: 72, alignment: .trailing)
        }
        .font(.system(size: 12)).frame(height: 36).padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 6).fill(hover || focused ? Palette.hover : .clear))
        .contentShape(Rectangle()).rowFocus().focused($focused)
        .onTapGesture { row.open?() }
        .onHover { hover = $0 }.help(row.detail)
        .contextMenu {
            if let open = row.open { Button("Switch to \(row.name)") { open() } }
            if row.quit != nil {
                Button("Quit") { model.quit(row, force: false) }
                Button("Force Quit") { model.quit(row, force: true) }
            }
            if row.open != nil || row.quit != nil { Divider() }
            Button("Open Activity Monitor") { NSWorkspace.shared.open(activityMonitor) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(row.name), \(quitting ? "quitting" : row.value)")
        .accessibilityActions {
            if let open = row.open { Button("Switch to \(row.name)") { open() } }
            if row.quit != nil {
                Button("Quit") { model.quit(row, force: false) }
                Button("Force Quit") { model.quit(row, force: true) }
            }
        }
    }
}

struct Explorer: View {
    enum Filter: Hashable, CaseIterable {
        case all, kind(Big.Kind), cleanups
        static let allCases: [Filter] = [.all] + Big.Kind.allCases.map(Filter.kind) + [.cleanups]
        var label: String { switch self { case .all: "All items" case .kind(let k): k.rawValue case .cleanups: "Safe to clear" } }
        var heading: String { switch self { case .all: "Largest items" case .kind(let k): "Largest \(k.rawValue.lowercased())" case .cleanups: "Safe to clear" } }
        var icon: String { switch self { case .all: "line.3.horizontal" case .kind(let k): k.icon case .cleanups: "eraser" } }
        func matches(_ item: Big) -> Bool { switch self { case .all: true case .kind(let k): item.kind == k case .cleanups: false } }
    }

    @ObservedObject var model: Model
    @State private var filter: Filter = .all
    @State private var trail: [String] = []

    var body: some View {
        let _ = model.treeRevision  // re-evaluate drilled folder after trashing
        let shown = model.big.filter(filter.matches)
        VStack(spacing: 0) {
            if let folder = trail.last {
                HStack(spacing: 6) {
                    Button { trail.removeLast() } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold))
                            Text((folder as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
                        }
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.ink)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Back")
                    Spacer(minLength: 4)
                    if let sz = model.folderSize(folder) {
                        Text(bytes(sz)).font(.system(size: 10)).monospacedDigit().foregroundStyle(Palette.ink3)
                    }
                    Button("Show in Finder", systemImage: "arrow.up.right.square") { reveal(folder) }
                        .labelStyle(.iconOnly).buttonStyle(.borderless).controlSize(.small)
                        .foregroundStyle(Palette.ink2)
                        .help("Show in Finder")
                }
                .padding(.horizontal, 8).frame(height: 32)
                let kids = model.children(of: folder)
                if kids.isEmpty {
                    VStack(spacing: 8) {
                        Text("No items over 1 MB inside").font(.system(size: 12)).foregroundStyle(Palette.ink3)
                        Button("Show in Finder") { reveal(folder) }.buttonStyle(.bordered).controlSize(.small)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Rows {
                        ForEach(kids) { kid in
                            BigRow(item: kid, model: model, showPlace: false, onOpen: kid.kind == .folder ? { trail.append(kid.path) } : nil)
                        }
                    }
                }
            } else {
                HStack(spacing: 8) {
                    Text(filter.heading).font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.ink2)
                    Spacer(minLength: 4)
                    FilterSwitch(selection: $filter)
                    if let start = model.scanStart {
                        TimelineView(.periodic(from: start, by: 1)) { t in
                            Text("\(Int(t.date.timeIntervalSince(start)))s").font(.system(size: 10)).foregroundStyle(Palette.ink3)
                        }
                        .help("Scanning storage")
                    } else {
                        Button("Rescan storage", systemImage: "arrow.clockwise") { model.scan() }
                            .labelStyle(.iconOnly).buttonStyle(.borderless).controlSize(.small)
                            .foregroundStyle(Palette.ink2)
                            .help(model.scannedAt.map { "Scanned \($0.formatted(.relative(presentation: .named))). Rescan takes about a minute." } ?? "Scan storage")
                    }
                }
                .padding(.horizontal, 8).frame(height: 32)
                if model.scannedAt != nil {
                    if filter == .cleanups {
                        if model.cleanupRows.isEmpty {
                            Text("All clean").font(.system(size: 12)).foregroundStyle(Palette.ink3)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            Rows { ForEach(model.cleanupRows) { CleanupRow(item: $0, model: model) } }
                        }
                    } else {
                        Rows {
                            ForEach(shown) { item in
                                BigRow(item: item, model: model, onOpen: item.kind == .folder ? { trail.append(item.path) } : nil)
                            }
                        }
                        if shown.isEmpty { Text("Nothing over 500 MB").font(.system(size: 12)).foregroundStyle(Palette.ink3).padding(24) }
                    }
                } else if model.scanStart != nil {
                    ProgressView("Scanning storage…").controlSize(.small).frame(maxWidth: .infinity).frame(height: 200)
                } else if !model.fullDiskAccess {
                    AccessCard(model: model)
                } else {
                    Button("Find what’s using space", systemImage: "magnifyingglass") { model.scan() }
                        .buttonStyle(.borderless).frame(maxWidth: .infinity).frame(height: 200)
                }
                if !model.fullDiskAccess && model.scannedAt != nil {
                    Button("Allow Full Disk Access for a complete scan…") { NSWorkspace.shared.open(fullDiskAccessSettings) }
                        .buttonStyle(.link).font(.system(size: 11)).padding(.top, 8)
                }
            }
        }
        .onAppear { model.rebuild() }  // drop anything deleted since, e.g. from Finder
    }
}

struct CleanupRow: View {
    let item: CleanupItem, model: Model
    @State private var hover = false
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "archivebox")
                .font(.system(size: 12)).foregroundStyle(Palette.ink2)
                .frame(width: 23, height: 23).background(Palette.track, in: RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name).lineLimit(1).truncationMode(.middle)
                Text(item.note).font(.system(size: 10)).foregroundStyle(Palette.ink3).lineLimit(1).truncationMode(.tail)
            }
            Spacer(minLength: 6)
            ZStack(alignment: .trailing) {
                Text(bytes(item.bytes)).monospacedDigit().foregroundStyle(Palette.ink2)
                    .opacity(hover || focused ? 0 : 1)
                if hover || focused {
                    HStack(spacing: 4) {
                        if let first = item.paths.first {
                            Button("Show") { reveal(first) }.buttonStyle(.bordered).controlSize(.small)
                        }
                        ConfirmButton(title: "Clear", confirm: "Sure?") { model.trashAll(item.paths) }
                    }
                }
            }
            .frame(width: 98, alignment: .trailing)
        }
        .font(.system(size: 12)).frame(height: 44).padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 6).fill(hover || focused ? Palette.hover : .clear))
        .contentShape(Rectangle()).rowFocus().focused($focused)
        .onHover { hover = $0 }
        .help(item.paths.map { (String($0.dropFirst(dataRoot.count)) as NSString).abbreviatingWithTildeInPath }.joined(separator: "\n"))
        .contextMenu {
            if let first = item.paths.first { Button("Show in Finder") { reveal(first) } }
            Button("Move to Trash") { model.trashAll(item.paths) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(item.name), \(bytes(item.bytes))")
    }
}

struct FilterSwitch: View {
    @Binding var selection: Explorer.Filter
    @Namespace private var thumb
    @State private var hovered: Explorer.Filter?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 1) {
            ForEach(Explorer.Filter.allCases, id: \.self) { option in
                let active = selection == option
                Button { select(option) } label: {
                    Image(systemName: option.icon)
                        .font(.system(size: 11, weight: active ? .medium : .regular))
                        .foregroundStyle(active ? Palette.ink : hovered == option ? Palette.ink2 : Palette.ink3)
                        .frame(width: 24, height: 20)
                        .background {
                            if active {
                                Capsule().fill(Palette.thumb)
                                    .overlay(Capsule().strokeBorder(scheme == .dark ? .white.opacity(0.08) : .black.opacity(0.05), lineWidth: 0.5))
                                    .shadow(color: .black.opacity(scheme == .dark ? 0.3 : 0.08), radius: 1.5, y: 0.5)
                                    .matchedGeometryEffect(id: "thumb", in: thumb)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .onHover { hovered = $0 ? option : (hovered == option ? nil : hovered) }
                .help(option.label)
                .accessibilityLabel(option.label)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Capsule().fill(Palette.well))
        .arrowKeys(left: { step(-1) }, right: { step(1) })
    }

    func select(_ option: Explorer.Filter) {
        if reduceMotion { selection = option } else { withAnimation(.easeOut(duration: 0.16)) { selection = option } }
    }

    func step(_ delta: Int) {
        let all = Explorer.Filter.allCases
        if let i = all.firstIndex(of: selection), all.indices.contains(i + delta) { select(all[i + delta]) }
    }
}

/// Before the first scan without Full Disk Access: why it helps and how to give it. Memory and CPU need nothing.
struct AccessCard: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                // Not every Mac lists gauge in Full Disk Access until it's added: the icon drags straight into the list
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 40, height: 40)
                    .onDrag { NSItemProvider(contentsOf: Bundle.main.bundleURL) ?? NSItemProvider() }
                    .help("Drag into the Full Disk Access list")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Let gauge see your whole disk").font(.system(size: 13, weight: .medium))
                    Text("Only the storage scan needs this").font(.system(size: 11)).foregroundStyle(Palette.ink3)
                }
            }
            Text("macOS keeps some folders private, like Mail, Messages and other apps’ data. Without Full Disk Access gauge can’t count them, so big things go missing from the list. It only reads sizes and dates, never what’s inside your files, and none of it leaves your Mac.")
                .foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                Text("1. Open Full Disk Access in System Settings")
                Text("2. Turn on gauge. Not in the list? Drag the icon above into it")
                Text("3. That’s it, the scan starts on its own")
            }
            HStack(spacing: 8) {
                Button("Open System Settings") { NSWorkspace.shared.open(fullDiskAccessSettings) }.buttonStyle(.bordered)
                Button("Scan without it") { model.scan() }.buttonStyle(.borderless).foregroundStyle(Palette.ink2)
            }
            .controlSize(.small)
        }
        .font(.system(size: 12))
        .padding(.horizontal, 8).padding(.vertical, 12)
    }
}

struct BigRow: View {
    let item: Big, model: Model
    var showPlace = true
    var onOpen: (() -> Void)? = nil
    @State private var hover = false
    @FocusState private var focused: Bool
    @State private var confirmingTrash = false

    var body: some View {
        let name = (item.path as NSString).lastPathComponent
        let place = ((String(item.path.dropFirst(dataRoot.count)) as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
        let age = item.date.map { $0.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)) } ?? ""
        let stale = item.date.map { $0 < Date.now.addingTimeInterval(-180 * 86_400) } ?? false
        HStack(spacing: 9) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: userPath(item.path))).resizable().frame(width: 23, height: 23)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(item.kind == .app ? String(name.dropLast(4)) : name).lineLimit(1).truncationMode(.middle)
                    if onOpen != nil {
                        Image(systemName: "chevron.right").font(.system(size: 8.5, weight: .semibold)).foregroundStyle(Palette.ink3)
                    }
                }
                if showPlace {
                    Text(place).font(.system(size: 10)).foregroundStyle(Palette.ink3).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: 6)
            ZStack(alignment: .trailing) {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(bytes(item.bytes)).monospacedDigit().foregroundStyle(Palette.ink2)
                    if !age.isEmpty {
                        Text(age).font(.system(size: 9)).fontWeight(stale ? .semibold : .regular).foregroundStyle(stale ? Palette.ink2 : Palette.ink3)
                    }
                }
                .opacity((hover || focused || confirmingTrash) && trashable(item.path) ? 0 : 1)
                if (hover || focused || confirmingTrash) && trashable(item.path) {
                    HStack(spacing: 4) {
                        Button("Show") { reveal(item.path) }.buttonStyle(.bordered).controlSize(.small)
                        ConfirmButton(title: "Trash", confirm: "Sure?") { moveToTrash() }
                    }
                }
            }
            .frame(width: 98, alignment: .trailing)
        }
        .font(.system(size: 12)).frame(height: showPlace ? 44 : 38).padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 6).fill(hover || focused || confirmingTrash ? Palette.hover : .clear))
        .contentShape(Rectangle()).rowFocus().focused($focused)
        .onTapGesture { onOpen?() }
        .onHover { hover = $0 }
        .help((String(item.path.dropFirst(dataRoot.count)) as NSString).abbreviatingWithTildeInPath
              + (onOpen != nil ? "\nClick to open inside gauge" : "")
              + (item.date.map { "\n" + (item.opened ? "Last opened " : "Last changed ") + $0.formatted(date: .abbreviated, time: .omitted) } ?? ""))
        .contextMenu {
            if let onOpen { Button("Open Folder") { onOpen() } }
            Button("Show in Finder") { reveal(item.path) }
            if trashable(item.path) { Button("Move to Trash") { confirmingTrash = true } }
        }
        .confirmationDialog("Move \(name) to Trash?", isPresented: $confirmingTrash) {
            Button("Move to Trash", role: .destructive) { moveToTrash() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(name), \(bytes(item.bytes)), \(age)")
        .accessibilityActions {
            if let onOpen { Button("Open Folder") { onOpen() } }
            Button("Show in Finder") { reveal(item.path) }
            if trashable(item.path) { Button("Move to Trash") { confirmingTrash = true } }
        }
    }

    func moveToTrash() { if trashable(item.path), !model.trash(item.path) { reveal(item.path) } }
}
