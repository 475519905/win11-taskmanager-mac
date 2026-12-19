import SwiftUI
import AppKit

// MARK: - Mouse plumbing

/// Transparent NSView that reports clicks with click count, modifiers and window-space location (top-left origin).
struct MouseCatcher: NSViewRepresentable {
    var onLeft: (_ clicks: Int, _ flags: NSEvent.ModifierFlags, _ local: CGPoint, _ win: CGPoint) -> Void = { _, _, _, _ in }
    var onRight: (_ local: CGPoint, _ win: CGPoint) -> Void = { _, _ in }

    final class V: NSView {
        var onLeft: (Int, NSEvent.ModifierFlags, CGPoint, CGPoint) -> Void = { _, _, _, _ in }
        var onRight: (CGPoint, CGPoint) -> Void = { _, _ in }
        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        private func pts(_ e: NSEvent) -> (CGPoint, CGPoint) {
            let local = convert(e.locationInWindow, from: nil)
            let h = window?.contentView?.bounds.height ?? 0
            return (local, CGPoint(x: e.locationInWindow.x, y: h - e.locationInWindow.y))
        }
        override func mouseDown(with e: NSEvent) { let (l, w) = pts(e); onLeft(e.clickCount, e.modifierFlags, l, w) }
        override func rightMouseDown(with e: NSEvent) { let (l, w) = pts(e); onRight(l, w) }
    }
    func makeNSView(context: Context) -> V { let v = V(); v.onLeft = onLeft; v.onRight = onRight; return v }
    func updateNSView(_ v: V, context: Context) { v.onLeft = onLeft; v.onRight = onRight }
}

/// Drag the window from custom title-bar areas; double-click zooms like a real title bar.
struct WindowDragArea: NSViewRepresentable {
    final class V: NSView {
        override func mouseDown(with e: NSEvent) {
            if e.clickCount == 2 { window?.zoom(nil) } else { window?.performDrag(with: e) }
        }
    }
    func makeNSView(context: Context) -> V { V() }
    func updateNSView(_ v: V, context: Context) {}
}

// MARK: - Basic controls

struct Hoverable<Content: View>: View {
    @EnvironmentObject var s: Store
    var radius: CGFloat = 4
    var selected = false
    var disabled = false
    var action: () -> Void
    @ViewBuilder var content: (Bool) -> Content
    @State private var hover = false
    var body: some View {
        Button(action: { if !disabled { action() } }) { EmptyView() }
            .buttonStyle(HoverStyle(pal: s.pal, radius: radius, selected: selected, disabled: disabled, hover: hover, content: content))
            .onHover { hover = $0 }
    }
}

struct HoverStyle<Content: View>: ButtonStyle {
    let pal: Pal
    let radius: CGFloat
    let selected: Bool
    let disabled: Bool
    let hover: Bool
    let content: (Bool) -> Content
    func makeBody(configuration: Configuration) -> some View {
        let press = configuration.isPressed && !disabled
        return content(press)
            .background(RoundedRectangle(cornerRadius: radius).fill(disabled ? Color.clear : (press ? pal.subtlePress : (hover || selected ? pal.subtleHover : .clear))))
            .contentShape(Rectangle())
    }
}

struct CmdButton: View {
    @EnvironmentObject var s: Store
    let label: String
    let icon: String
    var disabled = false
    var chevron = false
    var action: (CGRect) -> Void
    @State private var frame: CGRect = .zero
    var body: some View {
        let p = s.pal
        let col = disabled ? p.textDis : p.text1
        Hoverable(disabled: disabled, action: { action(frame) }) { pressed in
            HStack(spacing: 8) {
                FIcon(name: icon, color: col)
                if !label.isEmpty { Text(label).font(Fonts.ui(14)).foregroundStyle(pressed ? p.text2 : col) }
                if chevron { FIcon(name: "chevronDown", size: 12, color: col) }
            }
            .padding(.horizontal, label.isEmpty ? 10 : 11).frame(height: 36)
        }
        .background(GeometryReader { g in Color.clear.onAppear { frame = g.frame(in: .named("root")) }.onChange(of: g.frame(in: .named("root"))) { _, f in frame = f } })
    }
}

struct FButton: View {
    @EnvironmentObject var s: Store
    let label: String
    var accent = false
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        let p = s.pal
        Text(label).font(Fonts.ui(14)).foregroundStyle(accent ? p.onAccent : p.text1)
            .frame(maxWidth: .infinity).frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 4).fill(accent ? (hover ? p.accentHover : p.accent) : (hover ? p.controlHover : p.control)))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(accent ? Color.white.opacity(0.08) : p.controlStroke))
            .contentShape(Rectangle()).onHover { hover = $0 }.onTapGesture(perform: action)
    }
}

struct FCheck: View {
    @EnvironmentObject var s: Store
    let on: Bool
    let label: String
    var disabled = false
    var action: () -> Void = {}
    var body: some View {
        let p = s.pal
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 4).fill(on ? p.accent : p.control)
                RoundedRectangle(cornerRadius: 4).strokeBorder(on ? p.accent : p.inputBottom)
                if on { FIcon(name: "check", size: 12, color: p.onAccent) }
            }.frame(width: 20, height: 20)
            Text(label).font(Fonts.ui(14)).foregroundStyle(disabled ? p.textDis : p.text1)
        }.frame(minHeight: 32).contentShape(Rectangle()).onTapGesture { if !disabled { action() } }
    }
}

struct FRadio: View {
    @EnvironmentObject var s: Store
    let on: Bool
    let label: String
    var action: () -> Void
    var body: some View {
        let p = s.pal
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(on ? p.accent : p.control)
                if on { Circle().fill(p.onAccent).frame(width: 10, height: 10) } else { Circle().strokeBorder(p.inputBottom) }
            }.frame(width: 20, height: 20)
            Text(label).font(Fonts.ui(14)).foregroundStyle(p.text1)
        }.frame(minHeight: 32).contentShape(Rectangle()).onTapGesture(perform: action)
    }
}

struct FCombo: View {
    @EnvironmentObject var s: Store
    let value: String
    let options: [(String, String)]
    var onPick: (String) -> Void
    @State private var frame: CGRect = .zero
    var body: some View {
        let p = s.pal
        HStack {
            Text(options.first { $0.0 == value }?.1 ?? options.first?.1 ?? "").font(Fonts.ui(14)).foregroundStyle(p.text1)
            Spacer(minLength: 12)
            FIcon(name: "chevronDown", size: 12, color: p.text2)
        }
        .padding(.horizontal, 11).frame(width: 220, height: 32)
        .background(RoundedRectangle(cornerRadius: 4).fill(p.control))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(p.controlStroke))
        .background(GeometryReader { g in Color.clear.onAppear { frame = g.frame(in: .named("root")) } })
        .contentShape(Rectangle())
        .onTapGesture {
            s.menu = MenuState(point: CGPoint(x: frame.minX - 4, y: frame.maxY + 4),
                               items: options.map { o in MItem(label: o.1, checked: o.0 == value, action: { onPick(o.0) }) })
        }
    }
}

// MARK: - Flyout menu & dialog overlays

struct MenuOverlay: View {
    @EnvironmentObject var s: Store
    let m: MenuState
    var body: some View {
        let p = s.pal
        GeometryReader { geo in
            let w: CGFloat = 230
            let h = CGFloat(m.items.reduce(8) { $0 + ($1.isSep ? 9 : $1.head != nil ? 24 : 36) })
            var x = m.alignRight ? m.point.x - w : m.point.x
            var y = m.point.y
            let _ = { x = max(4, min(x, geo.size.width - w - 4)); if y + h > geo.size.height - 4 { y = max(4, y - h) } }()
            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.001).onTapGesture { s.menu = nil }
                    .simultaneousGesture(TapGesture(count: 1).onEnded { s.menu = nil })
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(m.items) { it in
                        if it.isSep { Rectangle().fill(p.divider).frame(height: 1).padding(.vertical, 4) }
                        else if let hd = it.head { Text(hd).font(Fonts.ui(12)).foregroundStyle(p.text2).padding(.horizontal, 16).frame(height: 24, alignment: .bottom) }
                        else { MenuRow(it: it) }
                    }
                }
                .padding(.vertical, 4).frame(width: w)
                .background(RoundedRectangle(cornerRadius: 8).fill(p.flyout))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(p.flyoutStroke))
                .shadow(color: .black.opacity(p.dark ? 0.26 : 0.14), radius: 8, y: 8)
                .offset(x: x, y: y)
            }
        }
    }
}

struct MenuRow: View {
    @EnvironmentObject var s: Store
    let it: MItem
    @State private var hover = false
    var body: some View {
        let p = s.pal
        let col = it.disabled ? p.textDis : p.text1
        HStack(spacing: 12) {
            if let ic = it.icon { Group { if ic.isEmpty { Color.clear } else { FIcon(name: ic, color: col) } }.frame(width: 16, height: 16) }
            Text(it.label).font(Fonts.ui(14)).foregroundStyle(col)
            Spacer()
        }
        .padding(.horizontal, 12).frame(height: 32)
        .background(RoundedRectangle(cornerRadius: 4).fill(hover && !it.disabled ? p.subtleHover : .clear))
        .overlay(alignment: .leading) { if it.checked { RoundedRectangle(cornerRadius: 1.5).fill(p.accent).frame(width: 3, height: 16) } }
        .padding(.horizontal, 4).padding(.vertical, 2)
        .contentShape(Rectangle()).onHover { hover = $0 }
        .onTapGesture { if !it.disabled { s.menu = nil; it.action() } }
    }
}

struct DialogOverlay: View {
    @EnvironmentObject var s: Store
    let d: DialogState
    @State private var text = ""
    @FocusState private var focus: Bool
    var body: some View {
        let p = s.pal
        ZStack {
            p.smoke.ignoresSafeArea().onTapGesture {}
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(d.title).font(Fonts.ui(20, .semibold)).foregroundStyle(p.text1).padding(.bottom, 12)
                    Text(d.body).font(Fonts.ui(14)).foregroundStyle(p.text1).fixedSize(horizontal: false, vertical: true).padding(.bottom, 16)
                    if d.input {
                        Text(t("open")).font(Fonts.ui(14)).foregroundStyle(p.text1).padding(.bottom, 8)
                        TextField("", text: $text).textFieldStyle(.plain).font(Fonts.ui(14)).foregroundStyle(p.text1)
                            .focused($focus).padding(.horizontal, 11).frame(height: 32)
                            .background(RoundedRectangle(cornerRadius: 4).fill(focus ? p.dialog : p.control))
                            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(p.controlStroke))
                            .overlay(alignment: .bottom) { Rectangle().fill(focus ? p.accent : p.inputBottom).frame(height: focus ? 2 : 1).padding(.horizontal, 1) }
                            .onSubmit { fire(d.buttons.first { $0.accent }) }
                    }
                    if d.adminCheck { FCheck(on: false, label: t("admin"), disabled: true).padding(.top, 12) }
                }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 8) { ForEach(Array(d.buttons.enumerated()), id: \.offset) { _, b in FButton(label: b.label, accent: b.accent) { fire(b) } } }
                    .padding(24).background(p.dialogFooter)
                    .overlay(alignment: .top) { Rectangle().fill(p.layerStroke).frame(height: 1) }
            }
            .frame(width: 448)
            .background(p.dialog)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(p.flyoutStroke))
            .shadow(color: .black.opacity(0.19), radius: 32, y: 32)
        }
        .onAppear { if d.input { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focus = true } } }
        .onExitCommand { s.dialog = nil }
    }
    private func fire(_ b: DButton?) { let v = text; s.dialog = nil; b?.action(v) }
}

// MARK: - Chart

struct LineChart: View {
    let series: [[Double]]
    let color: ChartColor
    var max: Double = 100
    var rows = 10, cols = 10
    var grid = true
    var fill = true
    var tick = 0
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height, n = History.n
            let W = w - 1, H = h - 1
            if grid {
                var g = Path()
                for i in 1..<rows { let y = (H * CGFloat(i) / CGFloat(rows)).rounded() + 0.5; g.move(to: CGPoint(x: 0, y: y)); g.addLine(to: CGPoint(x: w, y: y)) }
                let step = W / CGFloat(cols)
                let per = Double(n) / Double(cols)
                let off = CGFloat(Double(tick).truncatingRemainder(dividingBy: per) / per) * step
                var x = W - off
                while x > 0 { let xx = x.rounded() + 0.5; g.move(to: CGPoint(x: xx, y: 0)); g.addLine(to: CGPoint(x: xx, y: h)); x -= step }
                ctx.stroke(g, with: .color(color.grid), lineWidth: 1)
            }
            for (si, sv) in series.enumerated() where !sv.isEmpty {
                let pts = Array(sv.suffix(n))
                let start = n - pts.count
                func X(_ i: Int) -> CGFloat { CGFloat(start + i) / CGFloat(n - 1) * W }
                func Y(_ v: Double) -> CGFloat { H - CGFloat(Swift.min(1, Swift.max(0, v / max))) * (H - 1) + 0.5 }
                var line = Path()
                for (i, v) in pts.enumerated() { i == 0 ? line.move(to: CGPoint(x: X(i), y: Y(v))) : line.addLine(to: CGPoint(x: X(i), y: Y(v))) }
                if si == 0 && fill {
                    var a = line
                    a.addLine(to: CGPoint(x: X(pts.count - 1), y: h)); a.addLine(to: CGPoint(x: X(0), y: h)); a.closeSubpath()
                    ctx.fill(a, with: .color(color.fill))
                }
                ctx.stroke(line, with: .color(color.line), style: StrokeStyle(lineWidth: 1, dash: si == 1 ? [4, 3] : []))
            }
            ctx.stroke(Path(CGRect(x: 0.5, y: 0.5, width: w - 1, height: h - 1)), with: .color(color.line), lineWidth: 1)
        }
    }
}

struct ChartLabels: View {
    @EnvironmentObject var s: Store
    let l: String, r: String
    var body: some View {
        HStack { Text(l); Spacer(); Text(r) }.font(Fonts.ui(12)).foregroundStyle(s.pal.text2)
    }
}

struct StatItem: View {
    @EnvironmentObject var s: Store
    let label: String
    let value: String
    var legend: (Color, Bool)? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                if let (c, dashed) = legend {
                    Path { p in p.move(to: CGPoint(x: 0, y: 1)); p.addLine(to: CGPoint(x: 16, y: 1)) }
                        .stroke(c, style: StrokeStyle(lineWidth: 2, dash: dashed ? [3, 2] : [])).frame(width: 16, height: 2)
                }
                Text(label).font(Fonts.ui(12)).foregroundStyle(s.pal.text2)
            }
            Text(value).font(Fonts.ui(20)).foregroundStyle(s.pal.text1).monospacedDigit().lineLimit(1).fixedSize()
        }
    }
}

struct KVList: View {
    @EnvironmentObject var s: Store
    let rows: [(String, String)]
    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 2) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                GridRow {
                    Text(r.0).foregroundStyle(s.pal.text2)
                    Text(r.1).foregroundStyle(s.pal.text1).lineLimit(1)
                }
            }
        }.font(Fonts.ui(12)).fixedSize()
    }
}
