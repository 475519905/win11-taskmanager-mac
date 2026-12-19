import Foundation
import Darwin
import IOKit
import SystemConfiguration

// MARK: - Snapshot types

struct MemStats {
    var total: UInt64 = 0, app: UInt64 = 0, wired: UInt64 = 0, compressed: UInt64 = 0
    var cachedFiles: UInt64 = 0, free: UInt64 = 0
    var swapUsed: UInt64 = 0, swapTotal: UInt64 = 0
    var pressure: Int? = nil
    var pageins = 0.0, pageouts = 0.0, swapins = 0.0, swapouts = 0.0
    var used: UInt64 { app + wired + compressed }
    var available: UInt64 { cachedFiles + free }
    var percent: Double { total > 0 ? Double(used) / Double(total) * 100 : 0 }
}

struct DiskStats {
    var read = 0.0, write = 0.0, active = 0.0, resp = 0.0, riops = 0.0, wiops = 0.0
    var used: UInt64 = 0, free: UInt64 = 0
}

struct NetStats: Identifiable {
    var id: String { nic }
    let nic: String
    var port: String
    var wifi: Bool
    var sent = 0.0, recv = 0.0          // bits/s
    var pin = 0.0, pout = 0.0
    var totSent: UInt64 = 0, totRecv: UInt64 = 0
    var errs: UInt64 = 0
    var v4: [String] = [], v6: [String] = []
    var speed: UInt64 = 0               // bits/s
    var mtu: UInt32 = 0
    var mac = ""
    var gateway = ""
    var duplex = ""
}

struct GpuStats {
    var util = 0, renderer = 0, tiler = 0
    var mem: UInt64 = 0, alloc: UInt64 = 0
    var freq: Double? = nil, active: Double? = nil, power: Double? = nil
}

struct ClusterFreq { var freq: Double; var active: Double; var max: Double }

struct SysStats {
    var cpu = 0.0
    var percpu: [Double] = []
    var freq: Double? = nil     // GHz
    var clusters: [String: ClusterFreq] = [:]
    var nproc = 0, threads = 0
    var uptime = 0.0
    var mem = MemStats()
    var disk = DiskStats()
    var nets: [NetStats] = []
    var gpu = GpuStats()
}

// MARK: - Static info

final class StaticInfo {
    var cpuName = "CPU", model = "", osVersion = ""
    var cores = 0, logical = 0, pcores = 0, ecores = 0
    var pname = "Performance", ename = "Efficiency"
    var l1 = 0, l2 = 0, l3 = 0
    var baseGHz: Double? = nil
    var virtualization = false
    var memTotal: UInt64 = 0
    var memType = "", memMaker = "", memSpeed = "", memFreq = ""
    var diskName = "Disk", diskSSD = true, diskFS = "", diskTotal: UInt64 = 0
    var diskProtocol = "", diskSmart = "", diskLocation = "", volName = "", fileVault = ""
    var ports: [String: (name: String, wifi: Bool, mac: String)] = [:]
    var hostname = "", dns: [String] = []
    var gpuName = "GPU", gpuCores: Int? = nil, gpuDriver = "", metal = "", displays: [String] = []
    var gpuFreqs: [Double] = []

    func load() {
        cpuName = Sys.sysctlString("machdep.cpu.brand_string")
        logical = ProcessInfo.processInfo.processorCount
        cores = Int(Sys.sysctlInt("hw.physicalcpu") ?? Int64(logical))
        pcores = Int(Sys.sysctlInt("hw.perflevel0.physicalcpu") ?? 0)
        ecores = Int(Sys.sysctlInt("hw.perflevel1.physicalcpu") ?? 0)
        let pn = Sys.sysctlString("hw.perflevel0.name"); if !pn.isEmpty { pname = pn }
        let en = Sys.sysctlString("hw.perflevel1.name"); if !en.isEmpty { ename = en }
        l1 = Int(Sys.sysctlInt("hw.l1dcachesize") ?? 0)
        l2 = Int(Sys.sysctlInt("hw.perflevel0.l2cachesize") ?? Sys.sysctlInt("hw.l2cachesize") ?? 0)
        l3 = Int(Sys.sysctlInt("hw.l3cachesize") ?? 0)
        model = Sys.sysctlString("hw.model")
        if let hz = Sys.sysctlInt("hw.cpufrequency"), hz > 0 { baseGHz = Double(hz) / 1e9 }
        virtualization = Sys.sysctlInt("kern.hv_support") == 1
        memTotal = UInt64(Sys.sysctlInt("hw.memsize") ?? 0)
        let v = ProcessInfo.processInfo.operatingSystemVersion
        osVersion = "\(v.majorVersion).\(v.minorVersion)" + (v.patchVersion > 0 ? ".\(v.patchVersion)" : "") + " (\(Sys.run("/usr/bin/sw_vers", ["-buildVersion"]).trimmingCharacters(in: .whitespacesAndNewlines)))"

        let du = Sys.run("/usr/sbin/diskutil", ["info", "/"])
        let d0 = Sys.run("/usr/sbin/diskutil", ["info", "disk0"])
        diskName = Sys.firstMatch("Device / Media Name:\\s*(.+)$", du) ?? Sys.firstMatch("Device / Media Name:\\s*(.+)$", d0) ?? "Disk"
        diskSSD = (Sys.firstMatch("Solid State:\\s*(.+)$", d0) ?? "Yes") == "Yes"
        diskFS = Sys.firstMatch("File System Personality:\\s*(.+)$", du) ?? ""
        diskProtocol = Sys.firstMatch("Protocol:\\s*(.+)$", d0) ?? ""
        diskSmart = Sys.firstMatch("SMART Status:\\s*(.+)$", d0) ?? ""
        diskLocation = Sys.firstMatch("Device Location:\\s*(.+)$", d0) ?? ""
        volName = Sys.firstMatch("Volume Name:\\s*(.+)$", du) ?? ""
        fileVault = Sys.firstMatch("FileVault:\\s*(.+)$", du) ?? ""
        var st = statfs()
        if statfs("/System/Volumes/Data", &st) == 0 { diskTotal = UInt64(st.f_blocks) * UInt64(st.f_bsize) }

        if let ifs = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] {
            for i in ifs {
                guard let bsd = SCNetworkInterfaceGetBSDName(i) as String? else { continue }
                let name = (SCNetworkInterfaceGetLocalizedDisplayName(i) as String?) ?? bsd
                let type = (SCNetworkInterfaceGetInterfaceType(i) as String?) ?? ""
                let mac = (SCNetworkInterfaceGetHardwareAddressString(i) as String?) ?? ""
                ports[bsd] = (name, type == (kSCNetworkInterfaceTypeIEEE80211 as String), mac)
            }
        }
        hostname = (SCDynamicStoreCopyLocalHostName(nil) as String?) ?? Host.current().localizedName ?? ""
        var seen = Set<String>()
        dns = Sys.allMatches("nameserver\\[\\d+\\] : (\\S+)", Sys.run("/usr/sbin/scutil", ["--dns"])).map { $0[1] }
            .filter { !$0.hasPrefix("fe80:") && seen.insert($0).inserted }.prefix(3).map { $0 }

        if let acc = IOKitHelpers.firstService("IOAccelerator"), let props = IOKitHelpers.properties(acc) {
            gpuName = props["model"] as? String ?? "GPU"
            gpuCores = props["gpu-core-count"] as? Int
            gpuDriver = props["MetalPluginName"] as? String ?? ""
            IOObjectRelease(acc)
        }
        (memSpeed, memFreq) = MemSpec.lookup(chip: cpuName, gpuCores: gpuCores)
    }

    /// Slow sources (system_profiler) – call off the main thread.
    func loadSlow() {
        let mem = Sys.run("/usr/sbin/system_profiler", ["SPMemoryDataType"], timeout: 15)
        memType = Sys.firstMatch("Type:\\s*(.+)$", mem) ?? ""
        memMaker = Sys.firstMatch("Manufacturer:\\s*(.+)$", mem) ?? ""
        let js = Sys.run("/usr/sbin/system_profiler", ["SPDisplaysDataType", "-json"], timeout: 15)
        if let d = try? JSONSerialization.jsonObject(with: Data(js.utf8)) as? [String: Any],
           let g0 = (d["SPDisplaysDataType"] as? [[String: Any]])?.first {
            metal = (g0["spdisplays_mtlgpufamilysupport"] as? String ?? "").replacingOccurrences(of: "spdisplays_metal", with: "Metal ")
            displays = (g0["spdisplays_ndrvs"] as? [[String: Any]] ?? []).compactMap { $0["_name"] as? String }
        }
    }
}

enum MemSpec {
    // Apple published unified-memory bandwidth (GB/s, MT/s)
    static let table: [String: [(Int, Double, Int?)]] = [
        "Apple M1": [(0, 68.25, 4266)], "Apple M1 Pro": [(0, 200, 6400)], "Apple M1 Max": [(0, 400, 6400)], "Apple M1 Ultra": [(0, 800, 6400)],
        "Apple M2": [(0, 100, 6400)], "Apple M2 Pro": [(0, 200, 6400)], "Apple M2 Max": [(0, 400, 6400)], "Apple M2 Ultra": [(0, 800, 6400)],
        "Apple M3": [(0, 100, 6400)], "Apple M3 Pro": [(0, 150, 6400)], "Apple M3 Max": [(0, 300, 6400), (40, 400, 6400)], "Apple M3 Ultra": [(0, 819, 6400)],
        "Apple M4": [(0, 120, 7500)], "Apple M4 Pro": [(0, 273, 8533)], "Apple M4 Max": [(0, 410, 8533), (40, 546, 8533)],
        "Apple M5": [(0, 153, 9600)], "Apple M5 Ultra": [(0, 1228.8, 9600)],
    ]
    /// (bandwidth, memory clock). LPDDR is double data rate: clock MHz = MT/s ÷ 2 (9600 MT/s → 4800 MHz).
    static func lookup(chip: String, gpuCores: Int?) -> (String, String) {
        guard let rows = table[chip] else { return ("", "") }
        let r = rows.filter { (gpuCores ?? 0) >= $0.0 }.last ?? rows[0]
        let bw = r.1 >= 1000 ? String(format: "%.1f TB/s", r.1 / 1000) : (r.1.rounded() == r.1 ? "\(Int(r.1)) GB/s" : "\(r.1) GB/s")
        return (bw, r.2.map { "\($0 / 2) MHz" } ?? "")
    }
}

enum IOKitHelpers {
    static func firstService(_ cls: String) -> io_service_t? {
        let s = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(cls))
        return s == 0 ? nil : s
    }
    static func properties(_ entry: io_registry_entry_t) -> [String: Any]? {
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(entry, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let d = props?.takeRetainedValue() as? [String: Any] else { return nil }
        return d
    }
    static func each(_ cls: String, _ body: (io_registry_entry_t) -> Void) {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(cls), &it) == KERN_SUCCESS else { return }
        while case let e = IOIteratorNext(it), e != 0 { body(e); IOObjectRelease(e) }
        IOObjectRelease(it)
    }
}

// MARK: - Sampler

final class SystemSampler {
    let stat: StaticInfo
    private var prevCPU: [(user: UInt64, sys: UInt64, idle: UInt64, nice: UInt64)] = []
    private var prevDisk: (t: Double, br: UInt64, bw: UInt64, or: UInt64, ow: UInt64, tr: UInt64, tw: UInt64)? = nil
    private var prevNet: (t: Double, d: [String: if_data64])? = nil
    private var prevVM: (t: Double, pi: UInt64, po: UInt64, si: UInt64, so: UInt64)? = nil
    private var gwT = 0.0, gw: [String: String] = [:], duplex: [String: String] = [:]
    let report = IOReportSampler()

    init(stat: StaticInfo) { self.stat = stat }

    func sample(nproc: Int, threads: Int) -> SysStats {
        let now = Date().timeIntervalSince1970
        var s = SysStats()
        (s.cpu, s.percpu) = cpu()
        s.nproc = nproc; s.threads = threads
        var bt = timeval(); var sz = MemoryLayout<timeval>.size
        if sysctlbyname("kern.boottime", &bt, &sz, nil, 0) == 0 { s.uptime = now - Double(bt.tv_sec) }
        s.mem = memory(now)
        s.disk = disk(now)
        s.nets = network(now)
        s.gpu = gpu()
        if let r = report?.sample() {
            s.gpu.freq = r.gpuFreq; s.gpu.active = r.gpuActive; s.gpu.power = r.gpuPower
            s.clusters = r.clusters
            if let avg = r.cpuAvg, avg > 0 { s.freq = avg / 1000 }
        }
        return s
    }

    private func cpu() -> (Double, [Double]) {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var msg: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &msg) == KERN_SUCCESS, let info else { return (0, []) }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(msg) * MemoryLayout<integer_t>.size)) }
        var cur: [(UInt64, UInt64, UInt64, UInt64)] = []
        for i in 0..<Int(count) {
            let b = i * Int(CPU_STATE_MAX)
            cur.append((UInt64(UInt32(bitPattern: info[b + Int(CPU_STATE_USER)])), UInt64(UInt32(bitPattern: info[b + Int(CPU_STATE_SYSTEM)])),
                        UInt64(UInt32(bitPattern: info[b + Int(CPU_STATE_IDLE)])), UInt64(UInt32(bitPattern: info[b + Int(CPU_STATE_NICE)]))))
        }
        var per: [Double] = []
        var tb = 0.0, tt = 0.0
        if prevCPU.count == cur.count {
            for (c, p) in zip(cur, prevCPU) {
                let busy = Double((c.0 &- p.user) &+ (c.1 &- p.sys) &+ (c.3 &- p.nice))
                let tot = busy + Double(c.2 &- p.idle)
                per.append(tot > 0 ? busy / tot * 100 : 0)
                tb += busy; tt += tot
            }
        } else { per = Array(repeating: 0, count: cur.count) }
        prevCPU = cur.map { (user: $0.0, sys: $0.1, idle: $0.2, nice: $0.3) }
        return (tt > 0 ? tb / tt * 100 : 0, per)
    }

    private func memory(_ now: Double) -> MemStats {
        var m = MemStats()
        m.total = stat.memTotal
        var vm = vm_statistics64()
        var cnt = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(cnt)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &cnt) }
        }
        if kr == KERN_SUCCESS {
            let ps = UInt64(vm_kernel_page_size)
            m.app = (UInt64(vm.internal_page_count) &- UInt64(vm.purgeable_count)) * ps
            m.wired = UInt64(vm.wire_count) * ps
            m.compressed = UInt64(vm.compressor_page_count) * ps
            m.cachedFiles = (UInt64(vm.external_page_count) + UInt64(vm.purgeable_count)) * ps
            m.free = (UInt64(vm.free_count) + UInt64(vm.speculative_count)) * ps
            if let p = prevVM, now > p.t {
                let dt = now - p.t
                m.pageins = Double(vm.pageins &- p.pi) * Double(ps) / dt
                m.pageouts = Double(vm.pageouts &- p.po) * Double(ps) / dt
                m.swapins = Double(vm.swapins &- p.si) * Double(ps) / dt
                m.swapouts = Double(vm.swapouts &- p.so) * Double(ps) / dt
            }
            prevVM = (now, vm.pageins, vm.pageouts, vm.swapins, vm.swapouts)
        }
        var xsw = xsw_usage(); var sz = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &xsw, &sz, nil, 0) == 0 { m.swapUsed = xsw.xsu_used; m.swapTotal = xsw.xsu_total }
        if let lvl = Sys.sysctlInt("kern.memorystatus_level") { m.pressure = 100 - Int(lvl) }
        return m
    }

    private func disk(_ now: Double) -> DiskStats {
        var d = DiskStats()
        var br: UInt64 = 0, bw: UInt64 = 0, or: UInt64 = 0, ow: UInt64 = 0, tr: UInt64 = 0, tw: UInt64 = 0
        IOKitHelpers.each("IOBlockStorageDriver") { e in
            guard let p = IOKitHelpers.properties(e), let st = p["Statistics"] as? [String: Any] else { return }
            func v(_ k: String) -> UInt64 { (st[k] as? NSNumber)?.uint64Value ?? 0 }
            br += v("Bytes (Read)"); bw += v("Bytes (Write)"); or += v("Operations (Read)"); ow += v("Operations (Write)")
            tr += v("Total Time (Read)"); tw += v("Total Time (Write)")
        }
        if let p = prevDisk, now > p.t {
            let dt = now - p.t
            d.read = Double(br &- p.br) / dt; d.write = Double(bw &- p.bw) / dt
            let busyNs = Double((tr &- p.tr) &+ (tw &- p.tw))
            d.active = min(100, busyNs / (dt * 1e9) * 100)
            let ops = Double((or &- p.or) &+ (ow &- p.ow))
            d.resp = ops > 0 ? busyNs / 1e6 / ops : 0
            d.riops = Double(or &- p.or) / dt; d.wiops = Double(ow &- p.ow) / dt
        }
        prevDisk = (now, br, bw, or, ow, tr, tw)
        var st = statfs()
        if statfs("/System/Volumes/Data", &st) == 0 {
            let bs = UInt64(st.f_bsize)
            d.free = UInt64(st.f_bavail) * bs
            d.used = (UInt64(st.f_blocks) - UInt64(st.f_bfree)) * bs
        }
        return d
    }

    private func ifData64() -> [String: (if_data64, Int32)] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var len = 0
        guard sysctl(&mib, 6, nil, &len, nil, 0) == 0 else { return [:] }
        var buf = [UInt8](repeating: 0, count: len)
        guard sysctl(&mib, 6, &buf, &len, nil, 0) == 0 else { return [:] }
        var out: [String: (if_data64, Int32)] = [:]
        var off = 0
        buf.withUnsafeBytes { raw in
            while off + MemoryLayout<if_msghdr>.size <= len {
                let hdr = raw.load(fromByteOffset: off, as: if_msghdr.self)
                if hdr.ifm_msglen == 0 { break }
                if Int32(hdr.ifm_type) == RTM_IFINFO2 {
                    let h2 = raw.loadUnaligned(fromByteOffset: off, as: if_msghdr2.self)
                    var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    if if_indextoname(UInt32(h2.ifm_index), &name) != nil {
                        out[String(cString: name)] = (h2.ifm_data, h2.ifm_flags)
                    }
                }
                off += Int(hdr.ifm_msglen)
            }
        }
        return out
    }

    private func network(_ now: Double) -> [NetStats] {
        if now - gwT > 10 {
            gwT = now
            let r = Sys.run("/sbin/route", ["-n", "get", "default"], timeout: 2)
            gw = [:]
            if let g = Sys.firstMatch("gateway: (\\S+)", r), let i = Sys.firstMatch("interface: (\\S+)", r) { gw[i] = g }
            let ifc = Sys.run("/sbin/ifconfig", [], timeout: 2)
            duplex = [:]
            var cur = ""
            for line in ifc.split(separator: "\n") {
                if !line.hasPrefix("\t"), let c = line.firstIndex(of: ":") { cur = String(line[..<c]) }
                else if line.contains("media:") {
                    if line.contains("full-duplex") { duplex[cur] = "full" } else if line.contains("half-duplex") { duplex[cur] = "half" }
                }
            }
        }
        var v4: [String: [String]] = [:], v6: [String: [String]] = [:]
        var ifap: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&ifap) == 0 {
            var p = ifap
            while let a = p {
                let name = String(cString: a.pointee.ifa_name)
                if let sa = a.pointee.ifa_addr {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    let fam = Int32(sa.pointee.sa_family)
                    if fam == AF_INET || fam == AF_INET6,
                       getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                        let s = String(cString: host).components(separatedBy: "%")[0]
                        if fam == AF_INET { v4[name, default: []].append(s) } else { v6[name, default: []].append(s) }
                    }
                }
                p = a.pointee.ifa_next
            }
            freeifaddrs(ifap)
        }
        let data = ifData64()
        var out: [NetStats] = []
        let dt = prevNet.map { max(now - $0.t, 1e-3) } ?? 1
        for (nic, (d, flags)) in data.sorted(by: { $0.key < $1.key }) {
            guard let port = stat.ports[nic], (flags & IFF_UP) != 0, (flags & IFF_RUNNING) != 0,
                  let ips = v4[nic]?.filter({ !$0.hasPrefix("169.254.") }), !ips.isEmpty else { continue }
            var n = NetStats(nic: nic, port: port.name, wifi: port.wifi)
            if let p = prevNet?.d[nic] {
                n.sent = Double(d.ifi_obytes &- p.ifi_obytes) * 8 / dt
                n.recv = Double(d.ifi_ibytes &- p.ifi_ibytes) * 8 / dt
                n.pin = Double(d.ifi_ipackets &- p.ifi_ipackets) / dt
                n.pout = Double(d.ifi_opackets &- p.ifi_opackets) / dt
            }
            n.totSent = d.ifi_obytes; n.totRecv = d.ifi_ibytes
            n.errs = d.ifi_ierrors + d.ifi_oerrors
            n.v4 = ips; n.v6 = Array((v6[nic] ?? []).prefix(2))
            n.speed = d.ifi_baudrate; n.mtu = d.ifi_mtu
            n.mac = port.mac; n.gateway = gw[nic] ?? ""; n.duplex = duplex[nic] ?? ""
            out.append(n)
        }
        prevNet = (now, data.mapValues { $0.0 })
        return out
    }

    private func gpu() -> GpuStats {
        var g = GpuStats()
        guard let acc = IOKitHelpers.firstService("IOAccelerator") else { return g }
        defer { IOObjectRelease(acc) }
        if let p = IOKitHelpers.properties(acc), let ps = p["PerformanceStatistics"] as? [String: Any] {
            func v(_ k: String) -> UInt64 { (ps[k] as? NSNumber)?.uint64Value ?? 0 }
            g.util = Int(v("Device Utilization %")); g.renderer = Int(v("Renderer Utilization %")); g.tiler = Int(v("Tiler Utilization %"))
            g.mem = v("In use system memory"); g.alloc = v("Alloc system memory")
        }
        return g
    }
}
