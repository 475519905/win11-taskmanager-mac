import SwiftUI
import AppKit

// MARK: - sorting helpers

enum SV: Comparable {
    case s(String), n(Double)
    static func < (a: SV, b: SV) -> Bool {
        switch (a, b) {
        case let (.n(x), .n(y)): return x < y
        case let (.s(x), .s(y)): return x.localizedStandardCompare(y) == .orderedAscending
        case (.n, .s): return true
        case (.s, .n): return false
        }
    }
}

func sorted<T>(_ xs: [T], _ k: SortKey, name: (T) -> String, _ val: (T, String) -> SV) -> [T] {
    xs.sorted { a, b in
        let x = val(a, k.key), y = val(b, k.key)
        if x == y { return name(a).localizedStandardCompare(name(b)) == .orderedAscending }
        return k.asc ? x < y : y < x
    }
}

@MainActor func headTotals(_ s: Store) -> [String: String] {
    let x = s.sys
    var bps = 0.0, cap = 0.0
    for n in x.nets { bps += n.sent + n.recv; cap += Double(n.speed) }
    return ["cpu": "\(Int(x.cpu.rounded()))%", "mem": "\(Int(x.mem.percent.rounded()))%",
            "disk": "\(Int(x.disk.active.rounded()))%", "net": "\(Int((cap > 0 ? bps / cap * 100 : 0).rounded()))%"]
}

@MainActor func procIcon(_ s: Store, bundle: String?, me: Bool) -> RowIcon {
    if me { return .image(Icons.appIcon) }
    if let i = s.icon(forBundle: bundle) { return .image(i) }
    return .named("exe")
}

@MainActor func heatCells(_ s: Store, cpu: Double, mem: UInt64) -> [TCell] {
    let total = Double(max(s.sys.mem.total, 1))
    return [TCell(text: Fmt.pct(cpu), heat: heat(cpu, HEAT_CPU)), TCell(text: Fmt.mb(mem), heat: heat(Double(mem) / total * 100, HEAT_MEM)),
            TCell(text: "0 MB/s", heat: 0), TCell(text: "0 Mbps", heat: 0)]
}

struct Note: View {
    @EnvironmentObject var s: Store
    let text: String
    var body: some View {
        Text(text).font(Fonts.ui(12)).foregroundStyle(s.pal.text2).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.bottom, 12)
    }
}

// MARK: - Processes

struct ProcessesPage: View {
    @EnvironmentObject var s: Store
    static let def = SortKey(key: "name", asc: true)
    var body: some View {
        let _ = s.tick
        let cols = [TCol(id: "name", title: t("name"), width: nil, minWidth: 220), TCol(id: "status", title: t("status"), width: 128),
                    TCol(id: "cpu", title: t("cpu"), width: 84, num: true), TCol(id: "mem", title: t("memory"), width: 108, num: true),
                    TCol(id: "disk", title: t("disk"), width: 84, num: true), TCol(id: "net", title: t("network"), width: 84, num: true)]
        FTable(cols: cols, rows: rows(), headValues: headTotals(s), defaultSort: Self.def,
               onToggle: toggle, onOpen: toggle, onMenu: menu)
    }

    private func toggle(_ id: String) {
        guard id.hasPrefix("a:") else { return }
        if s.expanded.contains(id) { s.expanded.remove(id) } else { s.expanded.insert(id) }
    }

    private func rows() -> [TRow] {
        let m = s.model()
        let k = s.sort["processes"] ?? Self.def
        let pval: (ProcInfo, String) -> SV = { p, key in
            switch key { case "cpu": return .n(p.cpu); case "mem": return .n(Double(p.mem)); case "status": return .s(p.stopped ? t("suspended") : "")
            case "disk", "net": return .n(0); default: return .s(p.name) }
        }
        let aval: (AppGroup, String) -> SV = { a, key in
            switch key { case "cpu": return .n(a.cpu); case "mem": return .n(Double(a.mem)); case "status": return .s(a.stopped ? t("suspended") : "")
            case "disk", "net": return .n(0); default: return .s(a.name) }
        }
        let apps = sorted(m.apps.filter { a in s.matchQ(a.name, "\(a.pid)") || a.kids.contains { s.matchQ($0.name, "\($0.pid)") } }, k, name: { $0.name }, aval)
        let bg = sorted(m.bg.filter { s.matchQ($0.name, "\($0.pid)") }, k, name: { $0.name }, pval)
        let sy = sorted(m.sys.filter { s.matchQ($0.name, "\($0.pid)") }, k, name: { $0.name }, pval)
        var rows: [TRow] = []

        func status(_ stopped: Bool, _ eff: Bool) -> TCell { TCell(text: stopped ? t("suspended") : "", leaf: eff) }
        func procRow(_ p: ProcInfo, _ level: Int) -> TRow {
            TRow(id: "p:\(p.pid)", level: level, icon: procIcon(s, bundle: p.bundle, me: p.pid == s.selfPid),
                 cells: [TCell(text: p.name), status(p.stopped, p.nice >= 10)] + heatCells(s, cpu: p.cpu, mem: p.mem))
        }
        func appRow(_ a: AppGroup) {
            let multi = a.kids.count > 1
            let exp = s.expanded.contains(a.id) || (!s.search.isEmpty && multi && !s.matchQ(a.name))
            rows.append(TRow(id: a.id, expandable: multi, expanded: exp, icon: procIcon(s, bundle: a.bundle, me: a.me),
                             cells: [TCell(text: a.name + (multi ? " (\(a.kids.count))" : "")), status(a.stopped, a.eff)] + heatCells(s, cpu: a.cpu, mem: a.mem)))
            if multi && exp { for kp in sorted(a.kids, k, name: { $0.name }, pval) { rows.append(procRow(kp, 1)) } }
        }
        func header(_ id: String, _ label: String, _ n: Int) {
            rows.append(TRow(id: id, group: true, noChevronSpace: true,
                             cells: [TCell(text: "\(label) (\(n))"), TCell(text: "")] + Array(repeating: TCell(text: "", heat: 0), count: 4)))
        }
        if s.settings.groupByType {
            if !apps.isEmpty { header("g:apps", t("groupApps"), apps.count); apps.forEach(appRow) }
            if !bg.isEmpty { header("g:bg", t("groupBg"), bg.count); bg.forEach { rows.append(procRow($0, 0)) } }
            if !sy.isEmpty { header("g:sys", t("groupSys"), sy.count); sy.forEach { rows.append(procRow($0, 0)) } }
        } else {
            enum E { case a(AppGroup), p(ProcInfo) }
            let all: [E] = apps.map { .a($0) } + (bg + sy).map { .p($0) }
            let srt = sorted(all, k, name: { if case let .a(a) = $0 { return a.name }; if case let .p(p) = $0 { return p.name }; return "" }) { e, key in
                switch e { case let .a(a): return aval(a, key); case let .p(p): return pval(p, key) }
            }
            for e in srt { switch e { case let .a(a): appRow(a); case let .p(p): rows.append(procRow(p, 0)) } }
        }
        return rows
    }

    private func menu(_ id: String, _ pt: CGPoint) {
        let m = s.model()
        let isApp = id.hasPrefix("a:")
        guard let pid = Int32(id.dropFirst(2)) else { return }
        let a = isApp ? m.apps.first { $0.pid == pid } : nil
        let p = m.byPid[pid]
        let name = a?.name ?? p?.name ?? ""
        let path = a?.bundle ?? p?.bundle ?? p?.exe ?? ""
        var items: [MItem] = []
        if let a, a.kids.count > 1 { items.append(MItem(label: s.expanded.contains(id) ? t("collapse") : t("expand"), icon: "", action: { toggle(id) })) }
        if a != nil { items.append(MItem(label: t("switchTo"), icon: "switchTo", action: { ProcActions.switchTo(pid) })) }
        items.append(MItem(label: t("endTask"), icon: "endTask", action: { s.endSelected() }))
        if a == nil { items.append(MItem(label: t("endTree"), icon: "", action: { s.endPids([pid], tree: true) })) }
        items += [.sep, MItem(label: t("efficiency"), icon: "leaf", action: { s.efficiencySelected() }), .sep,
                  MItem(label: t("goDetails"), icon: "details", action: { s.sel["details"] = ["p:\(pid)"]; s.go("details", keepSel: true) }),
                  MItem(label: t("openLocation"), icon: "folder", disabled: path.isEmpty, action: { ProcActions.reveal(path) }),
                  MItem(label: t("searchOnline"), icon: "globe", action: { ProcActions.searchOnline(name) })]
        s.menu = MenuState(point: pt, items: items)
    }
}

// MARK: - Details

struct DetailsPage: View {
    @EnvironmentObject var s: Store
    static let def = SortKey(key: "name", asc: true)
    var body: some View {
        let _ = s.tick
        let cols = [TCol(id: "name", title: t("name"), width: nil, minWidth: 200), TCol(id: "pid", title: t("pid"), width: 72, num: true),
                    TCol(id: "status", title: t("status"), width: 104), TCol(id: "user", title: t("userName"), width: 120),
                    TCol(id: "cpu", title: t("cpu"), width: 64, num: true), TCol(id: "mem", title: t("memPrivate"), width: 150, num: true),
                    TCol(id: "threads", title: t("threads"), width: 72, num: true), TCol(id: "desc", title: t("description"), width: nil, minWidth: 140)]
        FTable(cols: cols, rows: rows(), defaultSort: Self.def, multi: true, onMenu: menu)
    }
    private func rows() -> [TRow] {
        let m = s.model()
        let appName = Dictionary(m.apps.map { ($0.pid, $0.name) }, uniquingKeysWith: { a, _ in a })
        func st(_ p: ProcInfo) -> String { p.stopped ? t("suspended") : p.nice >= 10 ? t("efficiencyOn") : t("running") }
        func desc(_ p: ProcInfo) -> String { p.app.flatMap { appName[$0] } ?? (p.exe as NSString).lastPathComponent }
        let list = sorted(m.byPid.values.filter { s.matchQ($0.name, "\($0.pid)", $0.user) }, s.sort["details"] ?? Self.def, name: { $0.name }) { p, k in
            switch k { case "pid": return .n(Double(p.pid)); case "status": return .s(st(p)); case "user": return .s(p.user)
            case "cpu": return .n(p.cpu); case "mem": return .n(Double(p.mem)); case "threads": return .n(Double(p.threads))
            case "desc": return .s(desc(p)); default: return .s(p.name) }
        }
        return list.map { p in
            TRow(id: "p:\(p.pid)", icon: procIcon(s, bundle: p.bundle, me: p.pid == s.selfPid), noChevronSpace: true,
                 cells: [TCell(text: p.name), TCell(text: "\(p.pid)"), TCell(text: st(p)), TCell(text: p.user),
                         TCell(text: String(format: "%02d", Int(p.cpu.rounded()))), TCell(text: Fmt.int(Double(p.mem) / 1024) + " K"),
                         TCell(text: "\(p.threads)"), TCell(text: desc(p), dim: true)])
        }
    }
    private func menu(_ id: String, _ pt: CGPoint) {
        guard let pid = Int32(id.dropFirst(2)), let p = s.model().byPid[pid] else { return }
        var items: [MItem] = [
            MItem(label: t("endTask"), icon: "endTask", action: { s.endSelected() }),
            MItem(label: t("endTree"), icon: "", action: { s.endPids([pid], tree: true) }), .sep,
            MItem(label: t("efficiency"), icon: "leaf", action: { s.efficiencySelected() }), .sep,
            MItem(label: t("openLocation"), icon: "folder", disabled: p.exe.isEmpty, action: { ProcActions.reveal(p.bundle ?? p.exe) }),
            MItem(label: t("searchOnline"), icon: "globe", action: { ProcActions.searchOnline(p.name) }),
        ]
        if let a = p.app { items.append(MItem(label: t("goProcesses"), icon: "processes", action: { s.sel["processes"] = ["a:\(a)"]; s.go("processes", keepSel: true) })) }
        s.menu = MenuState(point: pt, items: items)
    }
}

// MARK: - Users

struct UsersPage: View {
    @EnvironmentObject var s: Store
    static let def = SortKey(key: "name", asc: true)
    var body: some View {
        let _ = s.tick
        let cols = [TCol(id: "name", title: t("user"), width: nil, minWidth: 220), TCol(id: "status", title: t("status"), width: 128),
                    TCol(id: "cpu", title: t("cpu"), width: 84, num: true), TCol(id: "mem", title: t("memory"), width: 108, num: true),
                    TCol(id: "disk", title: t("disk"), width: 84, num: true), TCol(id: "net", title: t("network"), width: 84, num: true)]
        FTable(cols: cols, rows: rows(), headValues: headTotals(s), defaultSort: Self.def, onToggle: toggle, onOpen: toggle, onMenu: menu)
    }
    private func toggle(_ id: String) { guard id.hasPrefix("u:") else { return }; if s.expanded.contains(id) { s.expanded.remove(id) } else { s.expanded.insert(id) } }
    private func rows() -> [TRow] {
        let logged = Set(s.loggedUsers)
        var by: [String: [ProcInfo]] = [:]
        for p in s.procs where logged.contains(p.user) { by[p.user, default: []].append(p) }
        let k = s.sort["users"] ?? Self.def
        struct U { let name: String; let ps: [ProcInfo]; let cpu: Double; let mem: UInt64 }
        let users = sorted(by.map { U(name: $0.key, ps: $0.value, cpu: $0.value.reduce(0) { $0 + $1.cpu }, mem: $0.value.reduce(0) { $0 + $1.mem }) }
            .filter { u in s.matchQ(u.name) || u.ps.contains { s.matchQ($0.name) } }, k, name: { $0.name }) { u, key in
            key == "cpu" ? .n(u.cpu) : key == "mem" ? .n(Double(u.mem)) : key == "name" ? .s(u.name) : .n(0)
        }
        var rows: [TRow] = []
        for u in users {
            let id = "u:" + u.name, exp = s.expanded.contains(id)
            rows.append(TRow(id: id, expandable: true, expanded: exp, icon: .named("user1"),
                             cells: [TCell(text: "\(u.name) (\(u.ps.count))"), TCell(text: t("active"), dim: true)] + heatCells(s, cpu: u.cpu, mem: u.mem)))
            if exp {
                for p in sorted(u.ps, k, name: { $0.name }, { p, key in key == "cpu" ? .n(p.cpu) : key == "mem" ? .n(Double(p.mem)) : key == "name" ? .s(p.name) : .n(0) }) {
                    rows.append(TRow(id: "p:\(p.pid)", level: 1, icon: procIcon(s, bundle: p.bundle, me: p.pid == s.selfPid),
                                     cells: [TCell(text: p.pid == s.selfPid ? t("appTitle") : p.name), TCell(text: p.stopped ? t("suspended") : "", dim: true)] + heatCells(s, cpu: p.cpu, mem: p.mem)))
                }
            }
        }
        return rows
    }
    private func menu(_ id: String, _ pt: CGPoint) {
        if id.hasPrefix("u:") { s.menu = MenuState(point: pt, items: [MItem(label: s.expanded.contains(id) ? t("collapse") : t("expand"), icon: "", action: { toggle(id) })]); return }
        guard let pid = Int32(id.dropFirst(2)) else { return }
        s.menu = MenuState(point: pt, items: [MItem(label: t("endTask"), icon: "endTask", action: { s.endPids([pid]) }),
                                              MItem(label: t("goDetails"), icon: "details", action: { s.sel["details"] = ["p:\(pid)"]; s.go("details", keepSel: true) })])
    }
}

// MARK: - App history

struct HistoryPage: View {
    @EnvironmentObject var s: Store
    static let def = SortKey(key: "cputime", asc: false)
    var body: some View {
        let _ = s.tick
        let df = DateFormatter()
        let _ = { df.dateStyle = .short; df.locale = Locale(identifier: LANG == "zh" ? "zh_CN" : "en_US") }()
        VStack(spacing: 0) {
            Note(text: t("historyNote", ["d": df.string(from: s.started)]))
            FTable(cols: [TCol(id: "name", title: t("name"), width: nil, minWidth: 260), TCol(id: "cputime", title: t("cpuTime"), width: 140, num: true),
                          TCol(id: "mem", title: t("memory"), width: 140, num: true)],
                   rows: rows(), defaultSort: Self.def, onMenu: menu)
        }
    }
    private func rows() -> [TRow] {
        let list = sorted(s.model().apps.filter { s.matchQ($0.name) }, s.sort["history"] ?? Self.def, name: { $0.name }) { a, k in
            k == "cputime" ? .n(a.cputime) : k == "mem" ? .n(Double(a.mem)) : .s(a.name)
        }
        return list.map { a in TRow(id: a.id, icon: procIcon(s, bundle: a.bundle, me: a.me), noChevronSpace: true,
                                    cells: [TCell(text: a.name), TCell(text: Fmt.dur(a.cputime, days: false)), TCell(text: Fmt.mb(a.mem))]) }
    }
    private func menu(_ id: String, _ pt: CGPoint) {
        guard let pid = Int32(id.dropFirst(2)) else { return }
        s.menu = MenuState(point: pt, items: [MItem(label: t("switchTo"), icon: "switchTo", action: { ProcActions.switchTo(pid) }),
                                              MItem(label: t("goDetails"), icon: "details", action: { s.sel["details"] = ["p:\(pid)"]; s.go("details", keepSel: true) })])
    }
}

// MARK: - Startup apps

struct StartupPage: View {
    @EnvironmentObject var s: Store
    static let def = SortKey(key: "name", asc: true)
    var body: some View {
        VStack(spacing: 0) {
            Note(text: t("startupNote"))
            FTable(cols: [TCol(id: "name", title: t("name"), width: nil, minWidth: 240), TCol(id: "publisher", title: t("publisher"), width: 200),
                          TCol(id: "status", title: t("status"), width: 120), TCol(id: "impact", title: t("impact"), width: 140)],
                   rows: rows(), defaultSort: Self.def, onOpen: { _ in if let c = cur() { toggleStartup(s, !c.enabled) } }, onMenu: menu)
        }
    }
    private func cur() -> StartupRow? { s.startup?.first { s.selection.contains("st:" + $0.label) } }
    private func rows() -> [TRow] {
        let list = sorted((s.startup ?? []).filter { s.matchQ($0.name, $0.publisher, $0.label) }, s.sort["startup"] ?? Self.def, name: { $0.name }) { r, k in
            k == "publisher" ? .s(r.publisher) : k == "status" ? .s(r.enabled ? "a" : "b") : k == "impact" ? .n(0) : .s(r.name)
        }
        return list.map { r in
            TRow(id: "st:" + r.label, icon: r.bundle.flatMap { s.icon(forBundle: $0) }.map { .image($0) } ?? .named("exe"), noChevronSpace: true,
                 cells: [TCell(text: r.name), TCell(text: r.publisher), TCell(text: r.enabled ? t("enabled") : t("disabled")), TCell(text: t("notMeasured"))])
        }
    }
    private func menu(_ id: String, _ pt: CGPoint) {
        guard let c = cur() else { return }
        s.menu = MenuState(point: pt, items: [
            MItem(label: c.enabled ? t("disable") : t("enable"), icon: c.enabled ? "endTask" : "enable", action: { toggleStartup(s, !c.enabled) }),
            MItem(label: t("openLocation"), icon: "folder", action: { ProcActions.reveal(c.file) }),
            MItem(label: t("searchOnline"), icon: "globe", action: { ProcActions.searchOnline(c.name) }),
            MItem(label: t("properties"), icon: "info", action: { ProcActions.reveal(c.program.isEmpty ? c.file : c.program) }),
        ])
    }
}

// MARK: - Services

struct ServicesPage: View {
    @EnvironmentObject var s: Store
    static let def = SortKey(key: "name", asc: true)
    var body: some View {
        FTable(cols: [TCol(id: "name", title: t("name"), width: nil, minWidth: 260), TCol(id: "pid", title: t("pid"), width: 72, num: true),
                      TCol(id: "desc", title: t("description"), width: nil, minWidth: 160), TCol(id: "status", title: t("status"), width: 110),
                      TCol(id: "group", title: t("group"), width: 150)],
               rows: rows(), defaultSort: Self.def, onMenu: menu)
    }
    private func rows() -> [TRow] {
        let list = sorted((s.services ?? []).filter { s.matchQ($0.name, $0.pid.map { "\($0)" } ?? "", $0.desc) }, s.sort["services"] ?? Self.def, name: { $0.name }) { r, k in
            switch k { case "pid": return .n(Double(r.pid ?? -1)); case "desc": return .s(r.desc); case "status": return .s(r.running ? "a" : "b")
            case "group": return .s(r.group); default: return .s(r.name) }
        }
        return list.map { r in
            TRow(id: "s:" + r.name, icon: .named("gear2"), noChevronSpace: true,
                 cells: [TCell(text: r.name), TCell(text: r.pid.map { "\($0)" } ?? ""), TCell(text: r.desc), TCell(text: r.running ? t("running") : t("stopped")), TCell(text: r.group, dim: true)])
        }
    }
    private func menu(_ id: String, _ pt: CGPoint) {
        guard let c = s.services?.first(where: { "s:" + $0.name == id }) else { return }
        s.menu = MenuState(point: pt, items: [
            MItem(label: t("start"), icon: "play", disabled: c.running, action: { serviceAct(s, "start") }),
            MItem(label: t("stop"), icon: "stop", disabled: !c.running, action: { serviceAct(s, "stop") }),
            MItem(label: t("restart"), icon: "restart", disabled: !c.running, action: { serviceAct(s, "restart") }), .sep,
            MItem(label: t("searchOnline"), icon: "globe", action: { ProcActions.searchOnline(c.name) }),
            MItem(label: t("goDetails"), icon: "details", disabled: c.pid == nil, action: { s.sel["details"] = ["p:\(c.pid ?? 0)"]; s.go("details", keepSel: true) }),
        ])
    }
}

// MARK: - Settings

struct SettingsPage: View {
    @EnvironmentObject var s: Store
    var body: some View {
        let p = s.pal
        let st = s.settings
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                h(t("defaultStart")); FCombo(value: st.startPage, options: Store.pages.map { ($0, t($0)) }) { s.settings.startPage = $0 }
                h(t("updateSpeed")); FCombo(value: st.speed, options: [("high", t("sHigh")), ("normal", t("sNormal")), ("low", t("sLow")), ("paused", t("sPaused"))]) { s.settings.speed = $0; s.schedule() }
                h(t("windowMgmt")); FCheck(on: st.onTop, label: t("alwaysOnTop")) { s.settings.onTop.toggle() }
                h(t("otherOptions")); FCheck(on: st.groupByType, label: t("groupByType")) { s.settings.groupByType.toggle() }
                h(t("appTheme"))
                FRadio(on: st.theme == "light", label: t("light")) { s.settings.theme = "light" }
                FRadio(on: st.theme == "dark", label: t("dark")) { s.settings.theme = "dark" }
                FRadio(on: st.theme == "system", label: t("useSystem")) { s.settings.theme = "system" }
                h(t("language")); FCombo(value: st.lang, options: [("auto", t("langAuto")), ("zh", "中文(简体)"), ("en", "English")]) { s.settings.lang = $0; s.applyLang() }
                h(t("about"))
                Text("\(t("aboutText"))\n\(s.stat.model) · macOS \(s.stat.osVersion)").font(Fonts.ui(14)).foregroundStyle(p.text2).lineSpacing(4)
            }
            .padding(.horizontal, 24).padding(.bottom, 24).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private func h(_ x: String) -> some View {
        Text(x).font(Fonts.ui(14, .semibold)).foregroundStyle(s.pal.text1).padding(.top, 20).padding(.bottom, 8)
    }
}
