import SwiftUI
import AppKit

struct PerfDev: Identifiable {
    let id: String
    let color: ChartColor
    let title: String
    let sub: [String]
    let series: [[Double]]
    let max: Double
    var net: NetStats? = nil
}

func niceMax(_ v: Double) -> Double {
    [1e5, 5e5, 1e6, 5e6, 1e7, 5e7, 1e8, 5e8, 1e9, 5e9, 1e10].first { $0 >= v * 1.05 } ?? 1e10
}
func niceMaxBytes(_ v: Double) -> Double {
    let M = 1048576.0
    return [100 * 1024.0, 512 * 1024.0, M, 5 * M, 10 * M, 50 * M, 100 * M, 500 * M, 1024 * M, 5 * 1024 * M].first { $0 >= v * 1.05 } ?? 5 * 1024 * M
}
func clusterName(_ n: String) -> String {
    let zh = ["Super": "超级核心", "Performance": "性能核心", "Efficiency": "能效核心"]
    return LANG == "zh" ? (zh[n] ?? n) : n + " cores"
}

struct PerformancePage: View {
    @EnvironmentObject var s: Store

    @MainActor static func devices(_ s: Store) -> [PerfDev] {
        let x = s.sys, st = s.stat, h = s.hist, p = s.pal
        var d: [PerfDev] = []
        d.append(PerfDev(id: "cpu", color: p.cpu, title: t("cpu"), sub: ["\(Int(x.cpu.rounded()))%" + (x.freq.map { String(format: "  %.2f GHz", $0) } ?? "")], series: [h.cpu], max: 100))
        let m = x.mem
        d.append(PerfDev(id: "mem", color: p.mem, title: t("memory"), sub: ["\(Fmt.g1(m.used))/\(Fmt.g1(m.total)) GB (\(Int(m.percent.rounded()))%)"], series: [h.mem], max: 100))
        d.append(PerfDev(id: "disk", color: p.dsk, title: "\(t("disk")) 0 (/)", sub: [st.diskSSD ? t("ssd") : t("hdd"), "\(Int(x.disk.active.rounded()))%"], series: [h.disk], max: 100))
        for n in x.nets {
            let hn = h.net[n.nic] ?? ([], [])
            let mx = niceMax(max(hn.s.max() ?? 1, hn.r.max() ?? 1, 1))
            d.append(PerfDev(id: "net:" + n.nic, color: p.net, title: n.wifi ? t("wifi") : t("ethernet"),
                             sub: [n.nic, "\(t("S")): \(Fmt.bits(n.sent))  \(t("R")): \(Fmt.bits(n.recv))"], series: [hn.r, hn.s], max: mx, net: n))
        }
        d.append(PerfDev(id: "gpu", color: p.gpu, title: "GPU 0", sub: [st.gpuName, "\(x.gpu.util)%" + (x.gpu.freq.map { " (\(Int($0.rounded())) MHz)" } ?? "")], series: [h.gpu], max: 100))
        return d
    }

    var body: some View {
        let _ = s.tick
        let devs = Self.devices(s)
        let cur = devs.first { $0.id == s.perfSel } ?? devs[0]
        HStack(alignment: .top, spacing: 0) {
            ScrollView {
                VStack(spacing: 2) { ForEach(devs) { d in PerfCard(d: d, selected: d.id == cur.id) { s.perfSel = d.id } } }
                    .padding(.leading, 12).padding(.trailing, 8).padding(.bottom, 8)
            }
            .scrollIndicators(.never)
            .frame(width: 264)
            PerfDetail(d: cur).padding(.leading, 16).padding(.trailing, 24).padding(.bottom, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

struct PerfCard: View {
    @EnvironmentObject var s: Store
    let d: PerfDev
    let selected: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        let p = s.pal
        HStack(spacing: 12) {
            LineChart(series: d.series, color: d.color, max: d.max, rows: 4, cols: 4, grid: false).frame(width: 72, height: 52)
            VStack(alignment: .leading, spacing: 0) {
                Text(d.title).font(Fonts.ui(14)).foregroundStyle(p.text1)
                ForEach(Array(d.sub.enumerated()), id: \.offset) { _, x in Text(x).font(Fonts.ui(12)).foregroundStyle(p.text2).lineLimit(1) }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 4).fill(hover || selected ? p.subtleHover : .clear))
        .overlay(alignment: .leading) { if selected { RoundedRectangle(cornerRadius: 1.5).fill(p.accent).frame(width: 3, height: 16) } }
        .contentShape(Rectangle()).onHover { hover = $0 }.onTapGesture(perform: action)
    }
}

struct PerfDetail: View {
    @EnvironmentObject var s: Store
    let d: PerfDev

    var body: some View {
        let p = s.pal
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .foregroundStyle(p.text1)
        .contentShape(Rectangle())
        .overlay {
            if d.id == "cpu" {
                MouseCatcher(onLeft: { _, _, _, _ in }, onRight: { _, win in
                    s.menu = MenuState(point: win, items: [MItem(head: t("changeGraph")),
                        MItem(label: t("overall"), icon: "", checked: s.cpuView == "overall", action: { s.cpuView = "overall" }),
                        MItem(label: t("logicalView"), icon: "", checked: s.cpuView == "logical", action: { s.cpuView = "logical" })])
                }).allowsHitTesting(true)
            }
        }
    }

    private func head(_ title: String, _ sub: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(title).font(Fonts.ui(28, .semibold)).fixedSize()
            Spacer(minLength: 0)
            Text(sub).font(Fonts.ui(14)).lineLimit(1).truncationMode(.tail)
        }.padding(.bottom, 14)
    }

    @ViewBuilder private var content: some View {
        let x = s.sys, st = s.stat, h = s.hist, pal = s.pal
        let tick = s.tick
        switch true {
        case d.id == "cpu":
            head(t("cpu"), st.cpuName)
            ChartLabels(l: t("pctUtilOver", ["n": "60"]), r: "100%").padding(.bottom, 4)
            Group {
                if s.cpuView == "logical" { CoresGrid() } else { LineChart(series: [h.cpu], color: pal.cpu, tick: tick) }
            }.frame(maxHeight: .infinity)
            ChartLabels(l: t("seconds60"), r: "0").padding(.top, 4)
            stats {
                FlowStats(items: [(t("utilization"), "\(Int(x.cpu.rounded()))%"), (t("speed"), x.freq.map { String(format: "%.2f GHz", $0) } ?? "—"),
                                  (t("processesCount"), Fmt.int(Double(x.nproc))), (t("threadsCount"), Fmt.int(Double(x.threads))),
                                  (t("uptime"), Fmt.dur(x.uptime, days: true))], perRow: 2)
            } kv: {
                var r: [(String, String)] = []
                func cl(_ k: String) -> String { x.clusters[k].map { String(format: "%.2f GHz / %.2f GHz", $0.freq / 1000, $0.max / 1000) } ?? "—" }
                if st.pcores > 0 {
                    r.append(("\(clusterName(st.pname)) × \(st.pcores)", cl("P")))
                    r.append(("\(clusterName(st.ename)) × \(st.ecores)", cl("E")))
                } else { r.append((t("cores"), "\(st.cores)")) }
                r.append((t("logical"), "\(st.logical)"))
                r.append((t("cacheL"), "L1 \(Fmt.size(st.l1)) · L2 \(Fmt.size(st.l2))" + (st.l3 > 0 ? " · L3 \(Fmt.size(st.l3))" : "")))
                r.append((t("virtualization"), st.virtualization ? t("enabledL") : t("disabledL")))
                if let b = st.baseGHz { r.append((t("baseSpeed"), "\(b) GHz")) }
                return r
            }

        case d.id == "mem":
            let m = x.mem
            head(t("memory"), Fmt.gb(st.memTotal))
            ChartLabels(l: t("memUsage"), r: Fmt.gb(st.memTotal)).padding(.bottom, 4)
            LineChart(series: [h.mem], color: pal.mem, tick: tick).frame(maxHeight: .infinity)
            ChartLabels(l: t("seconds60"), r: "0").padding(.top, 4)
            ChartLabels(l: t("memComposition"), r: "").padding(.top, 12).padding(.bottom, 2)
            MemComp(m: m, c: pal.mem).frame(height: 52)
            stats {
                FlowStats(items: [(t("inUseComp"), "\(Fmt.g1(m.used)) GB (\(Fmt.g1(m.compressed)) GB)"), (t("available"), Fmt.gb(m.available)),
                                  (t("pressure"), m.pressure.map { "\($0)%" } ?? "—"), (t("appMem"), Fmt.gb(m.app)), (t("wired"), Fmt.gb(m.wired)),
                                  (t("swapUsed"), "\(Fmt.g1(m.swapUsed))/\(Fmt.g1(m.swapTotal)) GB")], perRow: 3)
            } kv: {
                [(t("memSpeed"), st.memSpeed.isEmpty ? "—" : st.memSpeed), (t("memFreq"), st.memFreq.isEmpty ? "—" : st.memFreq),
                 (t("memTypeL"), st.memType.isEmpty ? "—" : st.memType)]
            }

        case d.id == "disk":
            let k = x.disk
            let mx = niceMaxBytes(max(h.diskR.max() ?? 1, h.diskW.max() ?? 1, 1))
            head("\(t("disk")) 0 (/)", st.diskName)
            ChartLabels(l: t("activeTime"), r: "100%").padding(.bottom, 4)
            LineChart(series: [h.disk], color: pal.dsk, tick: tick).frame(maxHeight: .infinity)
            ChartLabels(l: t("seconds60"), r: "0").padding(.top, 4)
            ChartLabels(l: t("transferRate"), r: Fmt.rate(mx)).padding(.top, 12).padding(.bottom, 4)
            LineChart(series: [h.diskR, h.diskW], color: pal.dsk, max: mx, rows: 4, fill: false, tick: tick).frame(height: 80)
            stats {
                FlowStats(items: [(t("activeTime"), "\(Int(k.active.rounded()))%"), (t("avgResp"), String(format: "%.1f ms", k.resp)),
                                  ("IOPS", "\(Fmt.int(k.riops)) / \(Fmt.int(k.wiops))"), (t("readSpeed"), Fmt.rate(k.read)),
                                  (t("writeSpeed"), Fmt.rate(k.write)), (t("freeSpace"), Fmt.tb(k.free))], perRow: 3,
                          legends: [3: (pal.dsk.line, false), 4: (pal.dsk.line, true)])
            } kv: {
                [(t("capacity"), Fmt.tb(st.diskTotal)), (t("usedSpace"), Fmt.tb(k.used)), (t("volume"), "\(st.volName.isEmpty ? "/" : st.volName) (\(st.diskFS))"),
                 (t("systemDisk"), t("yes")), (t("pageFile"), t("yes")),
                 (t("type"), (st.diskSSD ? t("ssd") : t("hdd")) + (st.diskProtocol.isEmpty ? "" : " (\(st.diskProtocol))")),
                 (t("location"), st.diskLocation == "Internal" ? t("builtIn") : (st.diskLocation.isEmpty ? "—" : st.diskLocation)),
                 (t("smart"), st.diskSmart == "Verified" ? t("smartOk") : (st.diskSmart.isEmpty ? "—" : st.diskSmart)),
                 ("FileVault", st.fileVault == "Yes" ? t("enabledL") : t("disabledL"))]
            }

        case d.id.hasPrefix("net:"):
            let n = d.net!
            let hn = h.net[n.nic] ?? ([], [])
            head(d.title, n.port)
            ChartLabels(l: t("throughput"), r: Fmt.bits(d.max)).padding(.bottom, 4)
            LineChart(series: [hn.r, hn.s], color: pal.net, max: d.max, tick: tick).frame(maxHeight: .infinity)
            ChartLabels(l: t("seconds60"), r: "0").padding(.top, 4)
            stats {
                FlowStats(items: [(t("send"), Fmt.bits(n.sent)), (t("receive"), Fmt.bits(n.recv)), (t("packets"), "\(Fmt.int(n.pin)) / \(Fmt.int(n.pout))"),
                                  (t("totSent"), Fmt.tb(n.totSent)), (t("totRecv"), Fmt.tb(n.totRecv)), (t("errors"), Fmt.int(Double(n.errs)))], perRow: 3,
                          legends: [0: (pal.net.line, true), 1: (pal.net.line, false)])
            } kv: {
                let sp = n.speed >= 1_000_000_000 ? "\(n.speed / 1_000_000_000) Gbps" : n.speed > 0 ? "\(n.speed / 1_000_000) Mbps" : "—"
                let dup = n.duplex == "full" ? " · " + t("fullDuplex") : n.duplex == "half" ? " · " + t("halfDuplex") : ""
                return [(t("adapter"), n.nic), (t("dnsName"), st.hostname.isEmpty ? "—" : st.hostname), (t("connType"), n.wifi ? "802.11 (Wi-Fi)" : t("ethernet")),
                        (t("linkSpeed"), n.speed > 0 ? sp + dup : "—"), ("MTU", n.mtu > 0 ? "\(n.mtu)" : "—"), (t("macAddr"), n.mac.isEmpty ? "—" : n.mac),
                        (t("ipv4"), n.v4.joined(separator: ", ")), (t("ipv6"), n.v6.isEmpty ? "—" : n.v6.joined(separator: ", ")),
                        (t("gateway"), n.gateway.isEmpty ? "—" : n.gateway), (t("dnsServers"), st.dns.isEmpty ? "—" : st.dns.joined(separator: ", "))]
            }

        default:
            let g = x.gpu
            let fmax = s.gpuFreqs.last
            let freq = g.freq.map { "\(Int($0.rounded())) MHz" } ?? "—"
            head("GPU", st.gpuName)
            Grid(horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow { engine(t("engDevice"), "\(g.util)%", h.gpu); engine(t("engRenderer"), "\(g.renderer)%", h.gpuR) }
                GridRow { engine(t("engTiler"), "\(g.tiler)%", h.gpuT); engine(t("engFreq"), freq, h.gpuF) }
            }.frame(maxHeight: .infinity)
            ChartLabels(l: t("sharedMemUsage"), r: Fmt.gb(st.memTotal)).padding(.top, 12).padding(.bottom, 4)
            LineChart(series: [h.gpuM], color: pal.gpu, rows: 4, tick: tick).frame(height: 64)
            stats {
                FlowStats(items: [(t("utilization"), "\(g.util)%"), (t("gpuFreq"), freq), (t("gpuPower"), g.power.map { String(format: "%.2f W", $0) } ?? "—"),
                                  (t("gpuActive"), g.active.map { "\(Int($0.rounded()))%" } ?? "—"), (t("sharedGpuMem"), "\(Fmt.g1(g.mem))/\(Fmt.g1(st.memTotal)) GB")], perRow: 3)
            } kv: {
                [(t("gpuCores"), st.gpuCores.map { "\($0)" } ?? "—"), (t("maxFreq"), fmax.map { "\(Int($0.rounded())) MHz" } ?? "—"),
                 (t("metal"), st.metal.isEmpty ? "—" : st.metal), (t("driver"), st.gpuDriver.isEmpty ? "—" : st.gpuDriver),
                 (t("displays"), st.displays.isEmpty ? "—" : st.displays.joined(separator: ", ")), (t("location"), t("builtIn"))]
            }
        }
    }

    private func engine(_ label: String, _ val: String, _ series: [Double]) -> some View {
        VStack(spacing: 4) {
            ChartLabels(l: label, r: val)
            LineChart(series: [series], color: s.pal.gpu, rows: 4, cols: 6, tick: s.tick)
        }
    }

    private func stats<A: View>(@ViewBuilder _ a: () -> A, kv: () -> [(String, String)]) -> some View {
        HStack(alignment: .top, spacing: 28) {
            a()
            KVList(rows: kv())
            Spacer(minLength: 0)
        }.padding(.top, 16)
    }
}

struct FlowStats: View {
    let items: [(String, String)]
    let perRow: Int
    var legends: [Int: (Color, Bool)] = [:]
    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 12) {
            ForEach(0..<((items.count + perRow - 1) / perRow), id: \.self) { r in
                GridRow {
                    ForEach(r * perRow..<min(items.count, r * perRow + perRow), id: \.self) { i in
                        StatItem(label: items[i].0, value: items[i].1, legend: legends[i])
                    }
                }
            }
        }.fixedSize()
    }
}

struct MemComp: View {
    let m: MemStats
    let c: ChartColor
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, tot = Double(max(m.total, 1))
            let parts: [(UInt64, Double)] = [(m.app + m.wired, 0.38), (m.compressed, 0.22), (m.cachedFiles, -1)]
            HStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { i in
                    let (v, a) = parts[i]
                    Rectangle().fill(a < 0 ? c.fill : c.line.opacity(a))
                        .frame(width: max(0, w * CGFloat(Double(v) / tot)))
                        .overlay(alignment: .trailing) { Rectangle().fill(c.line).frame(width: 1) }
                }
                Spacer(minLength: 0)
            }
            .overlay(Rectangle().stroke(c.line, lineWidth: 1))
        }
    }
}

struct CoresGrid: View {
    @EnvironmentObject var s: Store
    var body: some View {
        let n = s.stat.logical
        let cols = Int(ceil(sqrt(Double(n) * 1.6)))
        let rows = Int(ceil(Double(n) / Double(cols)))
        let h = s.hist.percpu
        VStack(spacing: 4) {
            ForEach(0..<rows, id: \.self) { r in
                HStack(spacing: 4) {
                    ForEach(0..<cols, id: \.self) { c in
                        let i = r * cols + c
                        if i < n { LineChart(series: [h.map { i < $0.count ? $0[i] : 0 }], color: s.pal.cpu, rows: 4, cols: 4, tick: s.tick) }
                        else { Color.clear }
                    }
                }
            }
        }
    }
}
