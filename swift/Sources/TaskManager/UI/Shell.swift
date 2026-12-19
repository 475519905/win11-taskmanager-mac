import SwiftUI
import AppKit

struct RootView: View {
    @EnvironmentObject var s: Store
    var body: some View {
        let p = s.pal
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                TitleBar()
                HStack(spacing: 0) {
                    NavPane()
                    ContentLayer()
                }
            }
            .background(p.mica)
            if let m = s.menu { MenuOverlay(m: m) }
            if let d = s.dialog { DialogOverlay(d: d) }
        }
        .coordinateSpace(name: "root")
        .environment(\.colorScheme, p.dark ? .dark : .light)
        .ignoresSafeArea()
        .background(KeyHandler())
    }
}

struct TitleBar: View {
    @EnvironmentObject var s: Store
    @FocusState private var focus: Bool
    var body: some View {
        let p = s.pal
        ZStack {
            WindowDragArea()
            HStack(spacing: 12) {
                Image(nsImage: Icons.appIcon).resizable().frame(width: 16, height: 16).allowsHitTesting(false)
                Text(t("appTitle")).font(Fonts.ui(12)).foregroundStyle(p.text1).allowsHitTesting(false)
                Spacer()
                CaptionButtons()
            }.padding(.leading, 16)
            searchBox.frame(width: 468)
        }
        .frame(height: 48)
    }

    private var searchBox: some View {
        let p = s.pal
        return HStack(spacing: 0) {
            FIcon(name: "search", color: p.text2).padding(.leading, 12).padding(.trailing, 12)
            ZStack(alignment: .leading) {
                if s.search.isEmpty { Text(t("searchPh")).font(Fonts.ui(14)).foregroundStyle(p.text2).allowsHitTesting(false) }
                TextField("", text: $s.search).textFieldStyle(.plain).font(Fonts.ui(14)).foregroundStyle(p.text1)
                    .focused($focus).focusEffectDisabled()
                    .onExitCommand { s.search = ""; focus = false }
            }
            .padding(.trailing, 12)
        }
        .frame(height: 32)
        .background(RoundedRectangle(cornerRadius: 4).fill(focus ? p.layer : p.control))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(p.controlStroke))
        .overlay(alignment: .bottom) { Rectangle().fill(focus ? p.accent : p.controlStrokeBottom).frame(height: focus ? 2 : 1).padding(.horizontal, 1) }
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .onReceive(NotificationCenter.default.publisher(for: .focusSearch)) { _ in focus = true }
    }
}

extension Notification.Name { static let focusSearch = Notification.Name("focusSearch") }

struct CaptionButtons: View {
    @EnvironmentObject var s: Store
    var body: some View {
        HStack(spacing: 0) {
            CapButton(icon: "capMin") { s.window?.miniaturize(nil) }
            CapButton(icon: (s.window?.isZoomed ?? false) ? "capRestore" : "capMax") { s.window?.zoom(nil); s.objectWillChange.send() }
            CapButton(icon: "capClose", close: true) { NSApp.terminate(nil) }
        }
    }
}

struct CapButton: View {
    @EnvironmentObject var s: Store
    let icon: String
    var close = false
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        let p = s.pal
        FIcon(name: icon, size: 13, color: close && hover ? .white : p.text1)
            .frame(width: 46, height: 48)
            .background(hover ? (close ? p.close : p.subtleHover) : .clear)
            .contentShape(Rectangle()).onHover { hover = $0 }.onTapGesture(perform: action)
    }
}

struct NavPane: View {
    @EnvironmentObject var s: Store
    var body: some View {
        let exp = s.settings.navExpanded
        VStack(alignment: .leading, spacing: 0) {
            NavItem(icon: "menu", label: "", selected: false, compact: true) {
                withAnimation(.timingCurve(0.1, 0.9, 0.2, 1, duration: 0.2)) { s.settings.navExpanded.toggle() }
            }.help(exp ? t("closeNav") : t("openNav")).padding(.bottom, 4)
            ForEach(Store.pages, id: \.self) { pg in
                NavItem(icon: Store.pageIcon[pg]!, label: t(pg), selected: s.page == pg) { if s.page != pg { s.go(pg) } }
            }
            Spacer()
            NavItem(icon: "settings", label: t("settings"), selected: s.page == "settings") { s.go("settings") }.padding(.bottom, 4)
        }
        .frame(width: exp ? 240 : 48, alignment: .leading)
        .clipped()
    }
}

struct NavItem: View {
    @EnvironmentObject var s: Store
    let icon: String
    let label: String
    let selected: Bool
    var compact = false
    let action: () -> Void
    var body: some View {
        let p = s.pal
        let exp = !compact && s.settings.navExpanded
        Hoverable(selected: selected, action: action) { pressed in
            HStack(spacing: 16) {
                FIcon(name: icon, color: p.text1)
                if !compact && !label.isEmpty {
                    Text(label).font(Fonts.ui(14)).foregroundStyle(pressed ? p.text2 : p.text1).lineLimit(1).fixedSize()
                        .opacity(exp ? 1 : 0)
                        .animation(.linear(duration: 0.1), value: exp)
                }
            }
            .padding(.horizontal, 12).frame(height: 36)
            .frame(width: exp ? 232 : 40, alignment: .leading)
            .clipped()
        }
        .overlay(alignment: .leading) { if selected { RoundedRectangle(cornerRadius: 1.5).fill(p.accent).frame(width: 3, height: 16) } }
        .padding(.horizontal, 4).padding(.vertical, 2)
        .help(label)
    }
}

struct ContentLayer: View {
    @EnvironmentObject var s: Store
    var body: some View {
        let p = s.pal
        let shape = UnevenRoundedRectangle(topLeadingRadius: 8)
        VStack(spacing: 0) {
            PageHeader()
            Group {
                switch s.page {
                case "processes": ProcessesPage()
                case "performance": PerformancePage()
                case "history": HistoryPage()
                case "startup": StartupPage()
                case "users": UsersPage()
                case "details": DetailsPage()
                case "services": ServicesPage()
                default: SettingsPage()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(shape.fill(p.dark ? Color.rgba(58, 58, 58, 0.3) : p.layer))
        .overlay(shape.stroke(p.layerStroke, lineWidth: 1))
        .clipShape(shape)
    }
}

struct Cmd { var label = ""; var icon = ""; var disabled = false; var chevron = false; var sep = false; var action: (CGRect) -> Void = { _ in } }

struct PageHeader: View {
    @EnvironmentObject var s: Store
    var body: some View {
        let p = s.pal
        HStack(spacing: 4) {
            Text(t(s.page)).font(Fonts.ui(20, .semibold)).foregroundStyle(p.text1).fixedSize().padding(.trailing, 8)
            Spacer(minLength: 0)
            ForEach(Array(commands().enumerated()), id: \.offset) { _, c in
                if c.sep { Rectangle().fill(p.divider).frame(width: 1, height: 20).padding(.horizontal, 4) }
                else { CmdButton(label: c.label, icon: c.icon, disabled: c.disabled, chevron: c.chevron, action: c.action) }
            }
        }
        .padding(.leading, 24).padding(.trailing, 12).frame(height: 68)
    }

    private func commands() -> [Cmd] {
        let run = Cmd(label: t("runTask"), icon: "runTask") { _ in s.runNewTask() }
        let none = s.selection.isEmpty
        switch s.page {
        case "processes":
            return [run, Cmd(sep: true),
                    Cmd(label: t("endTask"), icon: "endTask", disabled: none) { _ in s.endSelected() },
                    Cmd(label: t("efficiency"), icon: "leaf", disabled: none) { _ in s.efficiencySelected() },
                    Cmd(label: t("view"), icon: "view", chevron: true) { f in viewMenu(f) }]
        case "details":
            return [run, Cmd(sep: true),
                    Cmd(label: t("endTask"), icon: "endTask", disabled: none) { _ in s.endSelected() },
                    Cmd(label: t("efficiency"), icon: "leaf", disabled: none) { _ in s.efficiencySelected() }]
        case "performance":
            return [run, Cmd(label: "", icon: "more") { f in
                s.menu = MenuState(point: CGPoint(x: f.maxX, y: f.maxY + 4), items: [MItem(label: "Copy", icon: "", action: copyPerf)], alignRight: true)
            }]
        case "startup":
            let c = s.startup?.first { s.selection.contains("st:" + $0.label) }
            return [run, Cmd(sep: true),
                    Cmd(label: t("enable"), icon: "enable", disabled: c == nil || c!.enabled) { _ in toggleStartup(s, true) },
                    Cmd(label: t("disable"), icon: "endTask", disabled: c == nil || !c!.enabled) { _ in toggleStartup(s, false) }]
        case "services":
            let c = s.services?.first { s.selection.contains("s:" + $0.name) }
            return [run, Cmd(sep: true),
                    Cmd(label: t("start"), icon: "play", disabled: c == nil || c!.running) { _ in serviceAct(s, "start") },
                    Cmd(label: t("stop"), icon: "stop", disabled: c == nil || !c!.running) { _ in serviceAct(s, "stop") },
                    Cmd(label: t("restart"), icon: "restart", disabled: c == nil || !c!.running) { _ in serviceAct(s, "restart") }]
        case "settings": return []
        default: return [run]
        }
    }

    private func viewMenu(_ f: CGRect) {
        let m = s.model()
        s.menu = MenuState(point: CGPoint(x: f.minX, y: f.maxY + 4), items: [
            MItem(label: t("groupByType"), icon: s.settings.groupByType ? "check" : "", action: { s.settings.groupByType.toggle() }),
            .sep,
            MItem(label: t("expand"), icon: "", action: { m.apps.forEach { s.expanded.insert($0.id) } }),
            MItem(label: t("collapse"), icon: "", action: { s.expanded.removeAll() }),
        ])
    }

    private func copyPerf() {
        let x = s.sys, st = s.stat
        let txt = "CPU\n\t\(st.cpuName)\n\t\(t("utilization"))\t\(Int(x.cpu))%\n\t\(t("speed"))\t\(x.freq.map { String(format: "%.2f GHz", $0) } ?? "—")\n\(t("memory"))\n\t\(Fmt.g1(x.mem.used))/\(Fmt.g1(x.mem.total)) GB\nGPU\n\t\(st.gpuName)\t\(x.gpu.util)%"
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(txt, forType: .string)
    }
}

@MainActor func toggleStartup(_ s: Store, _ on: Bool) {
    guard let c = s.startup?.first(where: { s.selection.contains("st:" + $0.label) }) else { return }
    s.showErrors(Launchd.toggle(c, enable: on)); s.loadStartup()
}

@MainActor func serviceAct(_ s: Store, _ a: String) {
    guard let c = s.services?.first(where: { s.selection.contains("s:" + $0.name) }) else { return }
    s.showErrors(Launchd.serviceAction(c.name, a))
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { s.loadServices() }
}

/// Window-level keyboard shortcuts (Delete = End task, ⌘F = search, Esc = close menu, F5 = refresh).
struct KeyHandler: NSViewRepresentable {
    @EnvironmentObject var s: Store
    final class V: NSView {
        var monitor: Any?
        weak var store: Store?
        override func viewDidMoveToWindow() {
            if monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
                    guard let s = self?.store else { return e }
                    let editing = (e.window?.firstResponder as? NSTextView) != nil
                    if e.keyCode == 53, s.menu != nil { MainActor.assumeIsolated { s.menu = nil }; return nil }
                    if e.keyCode == 53, s.dialog != nil { MainActor.assumeIsolated { s.dialog = nil }; return nil }
                    if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers == "f" { NotificationCenter.default.post(name: .focusSearch, object: nil); return nil }
                    if e.keyCode == 96 { MainActor.assumeIsolated { s.poll() }; return nil }
                    if !editing, e.keyCode == 51 || e.keyCode == 117, s.dialog == nil {
                        MainActor.assumeIsolated { if s.page == "processes" || s.page == "details" { s.endSelected() } }
                        return nil
                    }
                    return e
                }
            }
        }
    }
    func makeNSView(context: Context) -> V { let v = V(); v.store = s; return v }
    func updateNSView(_ v: V, context: Context) { v.store = s }
}
