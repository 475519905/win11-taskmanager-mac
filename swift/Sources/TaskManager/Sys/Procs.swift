import Foundation
import AppKit
import Darwin

struct AppInfo: Hashable {
    let pid: Int32
    let name: String
    let bundle: String?
}

struct ProcInfo: Identifiable {
    var id: Int32 { pid }
    let pid: Int32
    let ppid: Int32
    var name: String
    let user: String
    let stopped: Bool
    let cpu: Double          // % of whole machine
    let mem: UInt64          // resident bytes
    let threads: Int
    let exe: String
    let nice: Int32
    let cputime: Double      // seconds
    var app: Int32?          // owning regular app pid
    let bundle: String?      // outermost .app
    var system: Bool
}

final class ProcSampler {
    private var prev: [Int32: (cpu: UInt64, t: Double)] = [:]
    private var userCache: [uid_t: String] = [:]
    private var pathCache: [Int32: String] = [:]
    private let ncpu = Double(ProcessInfo.processInfo.activeProcessorCount)
    let me = NSUserName()

    func runningApps() -> [AppInfo] {
        // NSWorkspace must be read on the main thread to stay current.
        var out: [AppInfo] = []
        let read = {
            out = NSWorkspace.shared.runningApplications
                .filter { $0.activationPolicy == .regular }
                .map { AppInfo(pid: $0.processIdentifier, name: $0.localizedName ?? "", bundle: $0.bundleURL?.path) }
        }
        if Thread.isMainThread { read() } else { DispatchQueue.main.sync(execute: read) }
        return out
    }

    private func user(_ uid: uid_t) -> String {
        if let u = userCache[uid] { return u }
        var name = String(uid)
        if let pw = getpwuid(uid), let n = pw.pointee.pw_name { name = String(cString: n) }
        userCache[uid] = name
        return name
    }

    private func path(_ pid: Int32) -> String {
        if let p = pathCache[pid] { return p }
        var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let n = proc_pidpath(pid, &buf, UInt32(buf.count))
        let s = n > 0 ? String(cString: buf) : ""
        pathCache[pid] = s
        return s
    }

    func sample(apps: [AppInfo]) -> (procs: [ProcInfo], threads: Int) {
        let now = Date().timeIntervalSince1970
        let count = proc_listallpids(nil, 0)
        var pids = [Int32](repeating: 0, count: Int(count) + 64)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<Int32>.size))
        pids = Array(pids.prefix(Int(max(0, n)))).filter { $0 > 0 }

        let appByPid = Dictionary(uniqueKeysWithValues: apps.map { ($0.pid, $0) })
        let prefixes = apps.compactMap { a -> (String, Int32)? in
            guard let b = a.bundle else { return nil }
            return ((b.hasSuffix("/") ? b : b + "/"), a.pid)
        }.sorted { $0.0.count > $1.0.count }

        var out: [ProcInfo] = []
        out.reserveCapacity(pids.count)
        var totalThreads = 0
        var nextPrev: [Int32: (cpu: UInt64, t: Double)] = [:]
        let live = Set(pids)
        pathCache = pathCache.filter { live.contains($0.key) }

        for pid in pids {
            var all = proc_taskallinfo()
            let sz = Int32(MemoryLayout<proc_taskallinfo>.size)
            var ppid: Int32 = 0, uid: uid_t = 0, status: UInt32 = 0, nice: Int32 = 0
            var comm = ""
            var mem: UInt64 = 0, threads = 0, cpuTicks: UInt64 = 0, haveTask = false
            if proc_pidinfo(pid, PROC_PIDTASKALLINFO, 0, &all, sz) == sz {
                haveTask = true
                ppid = Int32(all.pbsd.pbi_ppid); uid = all.pbsd.pbi_uid; status = all.pbsd.pbi_status
                nice = all.pbsd.pbi_nice
                comm = withUnsafeBytes(of: all.pbsd.pbi_name) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
                if comm.isEmpty { comm = withUnsafeBytes(of: all.pbsd.pbi_comm) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) } }
                mem = all.ptinfo.pti_resident_size
                threads = Int(all.ptinfo.pti_threadnum)
                cpuTicks = all.ptinfo.pti_total_user + all.ptinfo.pti_total_system
            } else {
                var sh = proc_bsdshortinfo()
                let ssz = Int32(MemoryLayout<proc_bsdshortinfo>.size)
                guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &sh, ssz) == ssz else { continue }
                ppid = Int32(sh.pbsi_ppid); uid = sh.pbsi_uid; status = sh.pbsi_status
                comm = withUnsafeBytes(of: sh.pbsi_comm) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            }
            let exe = path(pid)
            var name = comm
            if !exe.isEmpty { let last = (exe as NSString).lastPathComponent; if last.count >= name.count { name = last } }
            if name.isEmpty { name = "?" }

            var cpu = 0.0
            let cpuNs = UInt64(Double(cpuTicks) * Sys.timebase)
            if haveTask {
                if let p = prev[pid], now > p.t, cpuNs >= p.cpu {
                    cpu = Double(cpuNs - p.cpu) / 1e9 / (now - p.t) * 100 / ncpu
                }
                nextPrev[pid] = (cpuNs, now)
            }
            totalThreads += threads

            var app: Int32? = appByPid[pid] != nil ? pid : nil
            if app == nil, !exe.isEmpty {
                for (pre, apid) in prefixes where exe.hasPrefix(pre) { app = apid; break }
            }
            var bundle: String? = nil
            if let r = exe.range(of: ".app/") { bundle = String(exe[..<r.lowerBound]) + ".app" }
            let u = user(uid)
            out.append(ProcInfo(pid: pid, ppid: ppid, name: name, user: u, stopped: status == UInt32(SSTOP),
                                cpu: min(cpu, 100), mem: mem, threads: threads, exe: exe, nice: nice,
                                cputime: Double(cpuNs) / 1e9, app: app, bundle: bundle,
                                system: u != me && app == nil))
        }
        prev = nextPrev
        return (out, totalThreads)
    }
}

enum ProcActions {
    static func terminate(_ pids: [Int32], tree: Bool = false, all: [ProcInfo] = []) -> [String] {
        var errs: [String] = []
        var targets = pids
        if tree {
            var frontier = pids
            while let p = frontier.popLast() {
                let kids = all.filter { $0.ppid == p }.map { $0.pid }
                targets.append(contentsOf: kids); frontier.append(contentsOf: kids)
            }
        }
        for pid in Set(targets) where kill(pid, SIGTERM) != 0 && errno != ESRCH {
            errs.append("\(pid): \(String(cString: strerror(errno)))")
        }
        return errs
    }

    static func efficiency(_ pids: [Int32]) -> [String] {
        var errs: [String] = []
        for pid in pids where setpriority(PRIO_PROCESS, id_t(pid), 19) != 0 {
            errs.append("\(pid): \(String(cString: strerror(errno)))")
        }
        return errs
    }

    static func switchTo(_ pid: Int32) {
        if let a = NSRunningApplication(processIdentifier: pid) {
            a.unhide()
            a.activate(options: [.activateAllWindows])
        }
    }

    static func runTask(_ cmd: String) -> [String] {
        let c = cmd.trimmingCharacters(in: .whitespaces)
        guard !c.isEmpty else { return [] }
        let exp = (c as NSString).expandingTildeInPath
        if c.range(of: "^[a-z]+://", options: .regularExpression) != nil, let u = URL(string: c) {
            NSWorkspace.shared.open(u); return []
        }
        if FileManager.default.fileExists(atPath: exp) {
            NSWorkspace.shared.open(URL(fileURLWithPath: exp)); return []
        }
        let r = Sys.run2("/usr/bin/open", ["-a", c])
        if r.code == 0 { return [] }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lc", c]
        do { try p.run() } catch { return ["\(error)"] }
        return []
    }

    static func reveal(_ path: String) {
        guard !path.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    static func searchOnline(_ q: String) {
        let enc = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? q
        if let u = URL(string: "https://www.bing.com/search?q=" + enc) { NSWorkspace.shared.open(u) }
    }
}
