import Foundation
import IOKit

/// Apple Silicon GPU/CPU frequency and GPU power through the private IOReport library (no root needed).
/// Same source powermetrics uses: P-state residency mapped onto the pmgr DVFS tables.
final class IOReportSampler {
    private typealias CopyChannels = @convention(c) (CFString, CFString?, UInt64, UInt64, UInt64) -> Unmanaged<CFDictionary>?
    private typealias Merge = @convention(c) (CFDictionary, CFDictionary, CFTypeRef?) -> Void
    private typealias CreateSub = @convention(c) (UnsafeMutableRawPointer?, CFMutableDictionary, UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>, UInt64, CFTypeRef?) -> OpaquePointer?
    private typealias CreateSamples = @convention(c) (OpaquePointer, CFMutableDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias CreateDelta = @convention(c) (CFDictionary, CFDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias GetStr = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
    private typealias StateCount = @convention(c) (CFDictionary) -> Int32
    private typealias StateName = @convention(c) (CFDictionary, Int32) -> Unmanaged<CFString>?
    private typealias StateRes = @convention(c) (CFDictionary, Int32) -> Int64
    private typealias SimpleInt = @convention(c) (CFDictionary, UnsafeMutablePointer<Int32>?) -> Int64

    private let createSamples: CreateSamples, createDelta: CreateDelta
    private let group: GetStr, name: GetStr, unit: GetStr
    private let stateCount: StateCount, stateName: StateName, stateRes: StateRes, simpleInt: SimpleInt
    private let sub: OpaquePointer
    private let chans: CFMutableDictionary
    private var prev: CFDictionary
    private var prevT: Double
    private(set) var gpuFreqs: [Double] = []
    private var cpuTables: [String: [Double]] = [:]
    private let pmgr: [String: Data]

    struct Result {
        var gpuFreq: Double?, gpuActive: Double?, gpuPower: Double?
        var clusters: [String: ClusterFreq] = [:]
        var cpuAvg: Double?
    }

    init?() {
        guard let h = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW) else { return nil }
        func f<T>(_ n: String, _ t: T.Type) -> T? { dlsym(h, n).map { unsafeBitCast($0, to: t) } }
        guard let copy = f("IOReportCopyChannelsInGroup", CopyChannels.self),
              let merge = f("IOReportMergeChannels", Merge.self),
              let csub = f("IOReportCreateSubscription", CreateSub.self),
              let cs = f("IOReportCreateSamples", CreateSamples.self),
              let cd = f("IOReportCreateSamplesDelta", CreateDelta.self),
              let g = f("IOReportChannelGetGroup", GetStr.self),
              let n = f("IOReportChannelGetChannelName", GetStr.self),
              let u = f("IOReportChannelGetUnitLabel", GetStr.self),
              let sc = f("IOReportStateGetCount", StateCount.self),
              let sn = f("IOReportStateGetNameForIndex", StateName.self),
              let sr = f("IOReportStateGetResidency", StateRes.self),
              let si = f("IOReportSimpleGetIntegerValue", SimpleInt.self) else { return nil }
        createSamples = cs; createDelta = cd; group = g; name = n; unit = u
        stateCount = sc; stateName = sn; stateRes = sr; simpleInt = si

        guard let gpu = copy("GPU Stats" as CFString, "GPU Performance States" as CFString, 0, 0, 0)?.takeRetainedValue() else { return nil }
        if let e = copy("Energy Model" as CFString, nil, 0, 0, 0)?.takeRetainedValue() { merge(gpu, e, nil) }
        if let c = copy("CPU Stats" as CFString, "CPU Core Performance States" as CFString, 0, 0, 0)?.takeRetainedValue() { merge(gpu, c, nil) }
        guard let m = CFDictionaryCreateMutableCopy(kCFAllocatorDefault, 0, gpu) else { return nil }
        chans = m
        var subbed: Unmanaged<CFMutableDictionary>?
        guard let s = csub(nil, m, &subbed, 0, nil) else { return nil }
        sub = s
        guard let first = cs(s, m, nil)?.takeRetainedValue() else { return nil }
        prev = first
        prevT = Date().timeIntervalSince1970

        var tables: [String: Data] = [:]
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceNameMatching("pmgr"))
        if svc != 0, let p = IOKitHelpers.properties(svc) {
            for (k, v) in p where k.hasPrefix("voltage-states") { if let d = v as? Data { tables[k] = d } }
            IOObjectRelease(svc)
        }
        pmgr = tables
        gpuFreqs = Self.decode(tables["voltage-states9"]).filter { $0 > 0 }.map { $0 / 1e6 }
    }

    private static func decode(_ d: Data?) -> [Double] {
        guard let d else { return [] }
        var out: [Double] = []
        var i = 0
        while i + 8 <= d.count {
            let v = d.subdata(in: i..<i + 4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
            out.append(Double(v)); i += 8
        }
        return out
    }

    /// pmgr entry -> MHz. M1–M3 tables hold Hz; M5-era CPU tables hold a period-like value with
    /// MHz = 65535000 / v (calibrated on M5 Ultra: 14222 -> 4608 MHz vs. 4606 MHz measured).
    private static func mhz(_ v: Double) -> Double? {
        if v > 1e7 { return v / 1e6 }
        if v >= 5000 && v <= 200000 { return 65_535_000 / v }
        return nil
    }

    private func cpuTable(_ kind: String, states: Int) -> [Double] {
        if let t = cpuTables[kind] { return t }
        let keys = kind == "P" ? ["voltage-states5-sram", "voltage-states5"]
                               : ["voltage-states1-sram", "voltage-states1", "voltage-states22", "voltage-states23"]
        var res: [Double] = []
        for k in keys {
            let raw = Self.decode(pmgr[k])
            guard !raw.isEmpty, states == 0 || raw.count == states else { continue }
            let m = raw.map { Self.mhz($0) }
            if m.allSatisfy({ ($0 ?? 0) >= 300 && ($0 ?? 0) <= 7000 }) { res = m.map { $0! }; break }
        }
        cpuTables[kind] = res
        return res
    }

    func sample() -> Result {
        var r = Result()
        guard let cur = createSamples(sub, chans, nil)?.takeRetainedValue() else { return r }
        let now = Date().timeIntervalSince1970
        let dt = max(now - prevT, 1e-3)
        let delta = createDelta(prev, cur, nil)?.takeRetainedValue()
        prev = cur; prevT = now
        guard let d = delta as? [String: Any], let items = d["IOReportChannels"] as? [CFDictionary] else { return r }
        var acc: [String: (a: Double, w: Double, t: Double)] = [:]
        for ch in items {
            let grp = group(ch)?.takeUnretainedValue() as String? ?? ""
            let nm = name(ch)?.takeUnretainedValue() as String? ?? ""
            if grp == "GPU Stats" && nm == "GPUPH" {
                let n = stateCount(ch)
                var total = 0.0, active = 0.0, weighted = 0.0, k = 0
                for i in 0..<n {
                    let res = Double(stateRes(ch, i)); total += res
                    let sn = stateName(ch, i)?.takeUnretainedValue() as String? ?? ""
                    if ["OFF", "IDLE", "DOWN"].contains(sn) { continue }
                    let f = k < gpuFreqs.count ? gpuFreqs[k] : (gpuFreqs.last ?? 0); k += 1
                    active += res; weighted += res * f
                }
                r.gpuFreq = active > 0 ? weighted / active : 0
                r.gpuActive = total > 0 ? active / total * 100 : 0
            } else if grp == "Energy Model" && nm == "GPU Energy" {
                let v = Double(simpleInt(ch, nil))
                let u = (unit(ch)?.takeUnretainedValue() as String? ?? "nJ").trimmingCharacters(in: .whitespaces)
                let scale = ["mJ": 1e-3, "uJ": 1e-6, "µJ": 1e-6, "nJ": 1e-9][u] ?? 1e-9
                r.gpuPower = v * scale / dt
            } else if grp == "CPU Stats" && nm.contains("_CPU") {
                let kind = nm.contains("PCPU") ? "P" : "E"
                let n = stateCount(ch)
                let tbl = cpuTable(kind, states: Int(n) - 1)
                if tbl.isEmpty { continue }
                var e = acc[kind] ?? (0, 0, 0)
                for i in 0..<n {
                    let res = Double(stateRes(ch, i)); e.t += res
                    guard res > 0, let sn = stateName(ch, i)?.takeUnretainedValue() as String?,
                          sn.hasPrefix("V"), let idx = Int(sn.dropFirst().prefix { $0.isNumber }), idx < tbl.count else { continue }
                    e.a += res; e.w += res * tbl[idx]
                }
                acc[kind] = e
            }
        }
        var ta = 0.0, tw = 0.0
        for (k, e) in acc {
            r.clusters[k] = ClusterFreq(freq: e.a > 0 ? e.w / e.a : 0, active: e.t > 0 ? e.a / e.t * 100 : 0, max: cpuTables[k]?.max() ?? 0)
            ta += e.a; tw += e.w
        }
        if ta > 0 { r.cpuAvg = tw / ta }
        return r
    }
}
