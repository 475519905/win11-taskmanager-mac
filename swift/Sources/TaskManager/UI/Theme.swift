import SwiftUI
import AppKit
import CoreText

extension Color {
    init(hex: UInt32, _ a: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255, blue: Double(hex & 0xff) / 255, opacity: a)
    }
    static func rgba(_ r: Double, _ g: Double, _ b: Double, _ a: Double) -> Color { Color(.sRGB, red: r / 255, green: g / 255, blue: b / 255, opacity: a) }
    static let black0 = Color.black
}

struct ChartColor { let line: Color; let fill: Color; let grid: Color }

/// Windows 11 (Fluent 2) color tokens.
struct Pal {
    let dark: Bool
    let mica, layer, layerStroke: Color
    let text1, text2, text3, textDis: Color
    let subtleHover, subtlePress: Color
    let accent, accentHover, onAccent: Color
    let control, controlHover, controlStroke, controlStrokeBottom, inputBottom: Color
    let divider, flyout, flyoutStroke, dialog, dialogFooter, smoke: Color
    let rowHover, rowSel, rowSelHover: Color
    let heat: [Color]
    let close: Color
    let cpu, mem, dsk, net, gpu: ChartColor
    let leaf: Color

    static func make(dark: Bool) -> Pal {
        func cc(_ hex: UInt32, _ fa: Double, _ ga: Double) -> ChartColor { ChartColor(line: Color(hex: hex), fill: Color(hex: hex, fa), grid: Color(hex: hex, ga)) }
        if dark {
            return Pal(dark: true,
                       mica: Color(hex: 0x202020), layer: Color(hex: 0x272727), layerStroke: .rgba(0, 0, 0, 0.1),
                       text1: .white, text2: .rgba(255, 255, 255, 0.786), text3: .rgba(255, 255, 255, 0.544), textDis: .rgba(255, 255, 255, 0.363),
                       subtleHover: .rgba(255, 255, 255, 0.0605), subtlePress: .rgba(255, 255, 255, 0.0419),
                       accent: Color(hex: 0x60cdff), accentHover: Color(hex: 0x60cdff, 0.9), onAccent: .black,
                       control: .rgba(255, 255, 255, 0.0605), controlHover: .rgba(255, 255, 255, 0.0837), controlStroke: .rgba(255, 255, 255, 0.0698),
                       controlStrokeBottom: .rgba(255, 255, 255, 0.0465), inputBottom: .rgba(255, 255, 255, 0.5442),
                       divider: .rgba(255, 255, 255, 0.0837), flyout: Color(hex: 0x2c2c2c), flyoutStroke: .rgba(255, 255, 255, 0.08),
                       dialog: Color(hex: 0x2b2b2b), dialogFooter: Color(hex: 0x202020), smoke: .rgba(0, 0, 0, 0.3),
                       rowHover: .rgba(255, 255, 255, 0.0419), rowSel: .rgba(96, 205, 255, 0.12), rowSelHover: .rgba(96, 205, 255, 0.16),
                       heat: [0x3d3522, 0x4a3d1e, 0x5a4619, 0x6c5013, 0x805a0d, 0x9a5b08].map { Color(hex: $0) },
                       close: Color(hex: 0xc42b1c),
                       cpu: cc(0x3aa5e6, 0.13, 0.2), mem: cc(0xc25fdc, 0.13, 0.2), dsk: cc(0x74c043, 0.13, 0.2),
                       net: cc(0xe08a3a, 0.13, 0.2), gpu: cc(0x38c9c9, 0.13, 0.2), leaf: Color(hex: 0x6ccb5f))
        }
        return Pal(dark: false,
                   mica: Color(hex: 0xf3f3f3), layer: Color(hex: 0xf9f9f9), layerStroke: .rgba(0, 0, 0, 0.0578),
                   text1: .rgba(0, 0, 0, 0.8956), text2: .rgba(0, 0, 0, 0.6063), text3: .rgba(0, 0, 0, 0.4458), textDis: .rgba(0, 0, 0, 0.3614),
                   subtleHover: .rgba(0, 0, 0, 0.0373), subtlePress: .rgba(0, 0, 0, 0.0241),
                   accent: Color(hex: 0x005fb8), accentHover: Color(hex: 0x005fb8, 0.9), onAccent: .white,
                   control: .rgba(255, 255, 255, 0.7), controlHover: .rgba(249, 249, 249, 0.5), controlStroke: .rgba(0, 0, 0, 0.0578),
                   controlStrokeBottom: .rgba(0, 0, 0, 0.1622), inputBottom: .rgba(0, 0, 0, 0.4458),
                   divider: .rgba(0, 0, 0, 0.0803), flyout: Color(hex: 0xf9f9f9), flyoutStroke: .rgba(0, 0, 0, 0.0578),
                   dialog: .white, dialogFooter: Color(hex: 0xf3f3f3), smoke: .rgba(0, 0, 0, 0.3),
                   rowHover: .rgba(0, 0, 0, 0.0241), rowSel: .rgba(0, 95, 184, 0.085), rowSelHover: .rgba(0, 95, 184, 0.12),
                   heat: [0xfff4c4, 0xffeeb0, 0xffe597, 0xffd77c, 0xffc35f, 0xf8a446].map { Color(hex: $0) },
                   close: Color(hex: 0xc42b1c),
                   cpu: cc(0x117dbb, 0.1, 0.18), mem: cc(0x8b12ae, 0.1, 0.18), dsk: cc(0x4da60c, 0.1, 0.18),
                   net: cc(0xa74f01, 0.1, 0.18), gpu: cc(0x1aa0a0, 0.1, 0.18), leaf: Color(hex: 0x2c8a3a))
    }
}

// MARK: - Fonts

enum Fonts {
    /// Registers any .ttf/.otf/.ttc found in the app's Resources/Fonts and in ~/Library/Fonts-like dev folder.
    static func register() {
        var dirs: [URL] = []
        if let r = Bundle.main.resourceURL { dirs.append(r.appendingPathComponent("Fonts")) }
        let exe = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        dirs.append(exe.deletingLastPathComponent().appendingPathComponent("../../../../fonts").standardized) // dev build: swift/.build/x/TaskManager -> fonts/
        dirs.append(exe.deletingLastPathComponent().appendingPathComponent("../../../fonts").standardized)
        for d in dirs {
            for f in (try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? []
            where ["ttf", "otf", "ttc"].contains(f.pathExtension.lowercased()) {
                CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil)
            }
        }
        let fams = Set(NSFontManager.shared.availableFontFamilies)
        family = ["Segoe UI Variable Text", "Segoe UI Variable", "Segoe UI", "Selawik"].first { fams.contains($0) }
        cjk = ["Microsoft YaHei UI", "Microsoft YaHei"].first { fams.contains($0) }
    }
    static var family: String?
    static var cjk: String?
    private static var cache: [String: Font] = [:]

    /// Win11 UI font: Segoe UI Variable (+ Microsoft YaHei for CJK) when the user supplied them, otherwise the system font.
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        guard let fam = family else {
            if let c = cjk { return cached(c, nil, size, weight) }
            return Font.system(size: size, weight: weight)
        }
        return cached(fam, cjk, size, weight)
    }

    private static func cached(_ fam: String, _ cjk: String?, _ size: CGFloat, _ weight: Font.Weight) -> Font {
        let w: NSFont.Weight = weight == .semibold ? .semibold : weight == .bold ? .bold : weight == .medium ? .medium : weight == .light ? .light : .regular
        let key = "\(fam)|\(size)|\(w.rawValue)"
        if let f = cache[key] { return f }
        var attrs: [NSFontDescriptor.AttributeName: Any] = [.family: fam, .traits: [NSFontDescriptor.TraitKey.weight: w]]
        if let c = cjk, c != fam { attrs[.cascadeList] = [NSFontDescriptor(fontAttributes: [.family: c, .traits: [NSFontDescriptor.TraitKey.weight: w]])] }
        let ns = NSFont(descriptor: NSFontDescriptor(fontAttributes: attrs), size: size) ?? NSFont.systemFont(ofSize: size, weight: w)
        let f = Font(ns as CTFont)
        cache[key] = f
        return f
    }
}

// MARK: - Icons

enum Icons {
    private static var cache: [String: NSImage] = [:]
    static func image(_ name: String) -> NSImage {
        if let i = cache[name] { return i }
        let body = ICON_SVG[name] ?? ""
        let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 16 16\" width=\"16\" height=\"16\">\(body)</svg>"
        let img = NSImage(data: Data(svg.utf8)) ?? NSImage(size: NSSize(width: 16, height: 16))
        img.isTemplate = true
        cache[name] = img
        return img
    }
    static let appIconSVG = """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" width="32" height="32"><defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#3ccbf4"/><stop offset="1" stop-color="#0f6cbd"/></linearGradient></defs><rect x="2" y="4" width="28" height="24" rx="5" fill="url(#g)"/><path d="M6 18h5l2.5-6 4 10 3-7h5.5" fill="none" stroke="#fff" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/></svg>
    """
    static let appIcon: NSImage = NSImage(data: Data(appIconSVG.utf8)) ?? NSImage()
}

struct FIcon: View {
    let name: String
    var size: CGFloat = 16
    var color: Color
    var body: some View {
        Image(nsImage: Icons.image(name)).resizable().renderingMode(.template).interpolation(.high)
            .frame(width: size, height: size).foregroundStyle(color)
    }
}

// MARK: - Localisation

var LANG = "zh"
func t(_ k: String, _ vars: [String: String] = [:]) -> String {
    var s = STRINGS[LANG]?[k] ?? STRINGS["en"]?[k] ?? k
    for (a, b) in vars { s = s.replacingOccurrences(of: "{\(a)}", with: b) }
    return s
}
func systemLang() -> String { (Locale.preferredLanguages.first ?? "en").lowercased().hasPrefix("zh") ? "zh" : "en" }

// MARK: - Formatting

enum Fmt {
    static let n0: NumberFormatter = { let f = NumberFormatter(); f.numberStyle = .decimal; f.maximumFractionDigits = 0; f.locale = Locale(identifier: "en_US"); return f }()
    static let n1: NumberFormatter = { let f = NumberFormatter(); f.numberStyle = .decimal; f.minimumFractionDigits = 1; f.maximumFractionDigits = 1; f.locale = Locale(identifier: "en_US"); return f }()
    static func int(_ v: Double) -> String { n0.string(from: NSNumber(value: v)) ?? "0" }
    static func pct(_ v: Double) -> String { v < 0.05 ? "0%" : (n1.string(from: NSNumber(value: v)) ?? "0") + "%" }
    static func mb(_ b: UInt64) -> String { (n1.string(from: NSNumber(value: Double(b) / 1048576)) ?? "0") + " MB" }
    static func gb(_ b: UInt64, _ d: Int = 1) -> String { String(format: "%.\(d)f GB", Double(b) / 1073741824) }
    static func g1(_ b: UInt64) -> String { String(format: "%.1f", Double(b) / 1073741824) }
    static func tb(_ b: UInt64) -> String {
        let d = Double(b)
        if d >= 1099511627776 { return String(format: "%.2f TB", d / 1099511627776) }
        if d >= 1073741824 { return String(format: "%.1f GB", d / 1073741824) }
        return String(format: "%.0f MB", d / 1048576)
    }
    static func rate(_ b: Double) -> String {
        let k = b / 1024
        if k < 1024 { return int(k) + " KB/s" }
        if k < 1048576 { return (n1.string(from: NSNumber(value: k / 1024)) ?? "0") + " MB/s" }
        return (n1.string(from: NSNumber(value: k / 1048576)) ?? "0") + " GB/s"
    }
    static func bits(_ v: Double) -> String {
        if v < 1000 { return int(v) + " bps" }
        if v < 1e6 { return (n1.string(from: NSNumber(value: v / 1e3)) ?? "") + " Kbps" }
        if v < 1e9 { return (n1.string(from: NSNumber(value: v / 1e6)) ?? "") + " Mbps" }
        return (n1.string(from: NSNumber(value: v / 1e9)) ?? "") + " Gbps"
    }
    static func dur(_ s: Double, days: Bool) -> String {
        let x = Int(s), d = x / 86400, h = x % 86400 / 3600, m = x % 3600 / 60, sec = x % 60
        return days ? String(format: "%d:%02d:%02d:%02d", d, h, m, sec) : String(format: "%d:%02d:%02d", x / 3600, m, sec)
    }
    static func size(_ b: Int) -> String { b >= 1048576 ? "\(b / 1048576) MB" : (b > 0 ? "\(b / 1024) KB" : "—") }
}

let HEAT_CPU: [Double] = [0.1, 5, 15, 35, 65], HEAT_MEM: [Double] = [0.5, 2, 5, 12, 25]
func heat(_ v: Double, _ br: [Double]) -> Int { min(5, br.filter { v >= $0 }.count) }
