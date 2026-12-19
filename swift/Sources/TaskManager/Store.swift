import SwiftUI
import AppKit
import Darwin

struct Settings: Codable, Equatable {
    var theme = "system"        // light | dark | system
    var startPage = "processes"
    var speed = "normal"        // high | normal | low | paused
    var onTop = false
    var navExpanded = true
    var lang = "auto"
    var groupByType = true
}

struct SortKey: Equatable { var key: String; var asc: Bool }

struct MItem: Identifiable {
    let id = UUID()
    var label = ""
    var icon: String? = nil      // nil = no icon column, "" = empty slot
    var checked = false
    var disabled = false
    var isSep = false
    var head: String? = nil
    var action: () -> Void = {}
    static let sep = MItem(isSep: true)
}

struct MenuState { var point: CGPoint; var items: [MItem]; var alignRight = false }

struct DButton { let label: String; var accent = false; var action: (String) -> Void = { _ in } }
struct DialogState {
    var title: String
    var body: String
    var input = false
    var adminCheck = false
    var buttons: [DButton]
}

struct AppGroup {
    var id: String { "a:\(pid)" }
    let pid: Int32
    let name: String
    let bundle: String?
    let kids: [ProcInfo]
    let cpu: Double
    let mem: UInt64
    let cputime: Double
    let eff: Bool
    let stopped: Bool
    let me: Bool
}

struct History {
    var cpu: [Double] = [], mem: [Double] = [], disk: [Double] = [], diskR: [Double] = [], diskW: [Double] = []
    var gpu: [Double] = [], gpuR: [Double] = [], gpuT: [Double] = [], gpuF: [Double] = [], gpuM: [Double] = []
    var percpu: [[Double]] = []
    var net: [String: (s: [Double], r: [Double])] = [:]
    static let n = 60
    static func push(_ a: inout [Double], _ v: Double) { a.append(v); if a.count > n { a.removeFirst(a.count - n) } }
}

@MainActor
final class Store: ObservableObject {
    static let pages = ["processes", "performance", "history", "startup", "users", "details", "services"]
    static let pageIcon = ["processes": "processes", "performance": "performance", "history": "history", "startup": "startup",
                           "users": "users", "details": "details", "services": "services", "settings": "settings"]

    @Published var page = "processes"
    @Published var search = ""
    @Published var settings: Settings { didSet { if settings != oldValue { saveSettings() } } }
    @Published var procs: [ProcInfo] = []
    @Published var apps: [AppInfo] = []
    @Published var sys = SysStats()
    @Published var tick = 0
    @Published var sel: [String: Set<String>] = [:]
    @Published var sort: [String: SortKey] = [:]
    @Published var expanded = Set<String>()
    @Published var perfSel = "cpu"
    @Published var cpuView = "overall"
    @Published var services: [ServiceRow]? = nil
    @Published var startup: [StartupRow]? = nil
    @Published var loggedUsers: [String] = []
    @Published var menu: MenuState? = nil
    @Published var dialog: DialogState? = nil
    @Published var systemDark = false
    @Published var staticReady = 0
    var hist = History()

    let stat = StaticInfo()
    private var sampler: SystemSampler!
    private let procSampler = ProcSampler()
    private let queue = DispatchQueue(label: "sampler", qos: .userInitiated)
    private var timer: Timer?
    private var sampling = false
    private var iconCache: [String: NSImage] = [:]
    let selfPid = getpid()
    let started = Date()
    weak var window: NSWindow?

    init() {
        if let d = UserDefaults.standard.data(forKey: "settings"), let s = try? JSONDecoder().decode(Settings.self, from: d) { settings = s }
        else { settings = Settings() }
        applyLang()
        stat.load()
        sampler = SystemSampler(stat: stat)
        page = Store.pages.contains(settings.startPage) ? settings.startPage : "processes"
        let env = ProcessInfo.processInfo.environment
        if let p = env["TM_PAGE"] { page = p; if p == "services" { loadServices() }; if p == "startup" { loadStartup() } }
        if let p = env["TM_PERF"] { perfSel = p }
        if let th = env["TM_THEME"] { settings.theme = th }
        DispatchQueue.global(qos: .utility).async { [stat] in
            stat.loadSlow()
            DispatchQueue.main.async { self.staticReady += 1 }
        }
        refreshUsers()
    }

    var dark: Bool { settings.theme == "dark" || (settings.theme == "system" && systemDark) }
    var pal: Pal { Pal.make(dark: dark) }

    func applyLang() { LANG = settings.lang == "auto" ? systemLang() : settings.lang }

    private func saveSettings() {
        if let d = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(d, forKey: "settings") }
        window?.level = settings.onTop ? .floating : .normal
    }

    // MARK: sampling
    func start() { poll(); schedule() }

    func schedule() {
        timer?.invalidate()
        let iv: Double? = ["high": 0.5, "normal": 1.0, "low": 4.0][settings.speed]
        guard let iv else { return }
        timer = Timer.scheduledTimer(withTimeInterval: iv, repeats: true) { [weak self] _ in Task { @MainActor in self?.poll() } }
    }

    func poll() {
        guard !sampling else { return }
        sampling = true
        let apps = procSampler.runningApps()
        queue.async { [procSampler, sampler] in
            let (ps, threads) = procSampler.sample(apps: apps)
            let s = sampler!.sample(nproc: ps.count, threads: threads)
            DispatchQueue.main.async {
                self.apps = apps; self.procs = ps; self.sys = s
                if ProcessInfo.processInfo.environment["TM_DEBUG"] != nil { print("cpu", s.cpu, "percpu", s.percpu.prefix(4), "mem app", s.mem.app, "wired", s.mem.wired, "comp", s.mem.compressed, "total", s.mem.total, "gpu", s.gpu.freq ?? -1, "cl", s.clusters.mapValues { $0.freq }) }
                var h = self.hist
                History.push(&h.cpu, s.cpu); History.push(&h.mem, s.mem.percent); History.push(&h.disk, s.disk.active)
                History.push(&h.diskR, s.disk.read); History.push(&h.diskW, s.disk.write)
                History.push(&h.gpu, Double(s.gpu.util)); History.push(&h.gpuR, Double(s.gpu.renderer)); History.push(&h.gpuT, Double(s.gpu.tiler))
                let fmax = self.sampler.report?.gpuFreqs.last ?? 0
                History.push(&h.gpuF, (s.gpu.freq ?? 0) > 0 && fmax > 0 ? s.gpu.freq! / fmax * 100 : 0)
                History.push(&h.gpuM, self.stat.memTotal > 0 ? Double(s.gpu.mem) / Double(self.stat.memTotal) * 100 : 0)
                h.percpu.append(s.percpu); if h.percpu.count > History.n { h.percpu.removeFirst() }
                for n in s.nets { var e = h.net[n.nic] ?? ([], []); History.push(&e.s, n.sent); History.push(&e.r, n.recv); h.net[n.nic] = e }
                self.hist = h
                self.tick += 1
                self.sampling = false
            }
        }
    }

    var gpuFreqs: [Double] { sampler.report?.gpuFreqs ?? [] }

    func refreshUsers() {
        var names = Set<String>()
        setutxent()
        while let e = getutxent() {
            if e.pointee.ut_type == USER_PROCESS {
                let n = withUnsafeBytes(of: e.pointee.ut_user) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
                if !n.isEmpty { names.insert(n) }
            }
        }
        endutxent()
        names.insert(NSUserName())
        loggedUsers = names.sorted()
    }

    // MARK: icons
    func icon(forBundle b: String?) -> NSImage? {
        guard let b else { return nil }
        if let i = iconCache[b] { return i }
        let i = NSWorkspace.shared.icon(forFile: b)
        i.size = NSSize(width: 32, height: 32)
        iconCache[b] = i
        return i
    }

    // MARK: navigation / selection
    func go(_ p: String, keepSel: Bool = false) {
        menu = nil
        if !keepSel { sel[p] = [] }
        if p == "services" { services = nil; loadServices() }
        if p == "startup" { startup = nil; loadStartup() }
        if p == "users" { refreshUsers() }
        page = p
    }
    var selection: Set<String> { sel[page] ?? [] }

    func loadServices() {
        DispatchQueue.global().async { let r = Launchd.services(); DispatchQueue.main.async { self.services = r } }
    }
    func loadStartup() {
        DispatchQueue.global().async { let r = Launchd.startup(); DispatchQueue.main.async { self.startup = r } }
    }

    // MARK: process model
    func model() -> (apps: [AppGroup], bg: [ProcInfo], sys: [ProcInfo], byPid: [Int32: ProcInfo]) {
        var byPid: [Int32: ProcInfo] = [:]
        var ps = procs
        for i in ps.indices where ps[i].pid == selfPid { ps[i].name = t("appTitle") }
        for p in ps { byPid[p.pid] = p }
        var kidsBy: [Int32: [ProcInfo]] = [:]
        for p in ps { if let a = p.app { kidsBy[a, default: []].append(p) } }
        let groups: [AppGroup] = apps.compactMap { a in
            guard let kids = kidsBy[a.pid], !kids.isEmpty else { return nil }
            let main = byPid[a.pid]
            let me = a.pid == selfPid
            return AppGroup(pid: a.pid, name: me ? t("appTitle") : a.name, bundle: a.bundle, kids: kids,
                            cpu: kids.reduce(0) { $0 + $1.cpu }, mem: kids.reduce(0) { $0 + $1.mem },
                            cputime: kids.reduce(0) { $0 + $1.cputime },
                            eff: (main?.nice ?? 0) >= 10, stopped: main?.stopped ?? false, me: me)
        }
        return (groups, ps.filter { $0.app == nil && !$0.system }, ps.filter { $0.app == nil && $0.system }, byPid)
    }

    func selectedPids() -> [Int32] {
        let m = model()
        var out: [Int32] = []
        for id in selection {
            if id.hasPrefix("a:"), let g = m.apps.first(where: { $0.id == id }) { out += g.kids.map { $0.pid } }
            else if id.hasPrefix("p:"), let p = Int32(id.dropFirst(2)) { out.append(p) }
        }
        return Array(Set(out))
    }

    func matchQ(_ vals: String...) -> Bool {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty { return true }
        return vals.contains { $0.lowercased().contains(q) }
    }

    // MARK: actions
    func showErrors(_ errs: [String]) {
        guard !errs.isEmpty else { return }
        let msg = errs.map { $0.contains("not permitted") || $0.contains("denied") ? t("accessDenied") + " (\($0))" : $0 }.joined(separator: "\n")
        dialog = DialogState(title: t("errTitle"), body: msg, buttons: [DButton(label: t("ok"), accent: true)])
    }

    func endPids(_ pids: [Int32], tree: Bool = false) {
        let m = model()
        let doIt = {
            let errs = ProcActions.terminate(pids, tree: tree, all: self.procs)
            self.sel[self.page] = []
            self.showErrors(errs)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.poll() }
        }
        if let sp = pids.compactMap({ m.byPid[$0] }).first(where: { $0.system }) {
            dialog = DialogState(title: t("endSysTitle", ["n": sp.name]), body: t("endSysBody"),
                                 buttons: [DButton(label: t("endProc"), accent: true) { _ in doIt() }, DButton(label: t("cancel"))])
        } else { doIt() }
    }

    func endSelected() { let p = selectedPids(); if !p.isEmpty { endPids(p) } }

    func efficiencySelected() {
        let p = selectedPids(); guard !p.isEmpty else { return }
        dialog = DialogState(title: t("effTitle"), body: t("effBody"),
                             buttons: [DButton(label: t("effBtn"), accent: true) { _ in
                                 self.showErrors(ProcActions.efficiency(p))
                                 DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.poll() }
                             }, DButton(label: t("cancel"))])
    }

    func runNewTask() {
        dialog = DialogState(title: t("newTaskTitle"), body: t("newTaskBody"), input: true, adminCheck: true,
                             buttons: [DButton(label: t("ok"), accent: true) { v in self.showErrors(ProcActions.runTask(v)) }, DButton(label: t("cancel"))])
    }
}
