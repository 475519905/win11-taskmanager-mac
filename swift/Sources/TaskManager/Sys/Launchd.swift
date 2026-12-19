import Foundation
import Security

struct ServiceRow: Identifiable {
    var id: String { name }
    let name: String
    let pid: Int32?
    let running: Bool
    let desc: String
    let group: String
}

struct StartupRow: Identifiable {
    var id: String { label }
    let label: String
    let name: String
    let kind: String        // user | agent | daemon
    let publisher: String
    let enabled: Bool
    let program: String
    let file: String
    let bundle: String?
}

enum Launchd {
    static let uid = getuid()
    static let dirs: [(String, String)] = [
        ((NSHomeDirectory() as NSString).appendingPathComponent("Library/LaunchAgents"), "user"),
        ("/Library/LaunchAgents", "agent"),
        ("/Library/LaunchDaemons", "daemon"),
    ]

    struct PlistItem { let label: String; let file: String; let kind: String; let program: String; let disabled: Bool }

    static func plists() -> [PlistItem] {
        var out: [PlistItem] = []
        for (dir, kind) in dirs {
            let files = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".plist") }.sorted()
            for f in files {
                let path = (dir as NSString).appendingPathComponent(f)
                guard let d = NSDictionary(contentsOfFile: path) as? [String: Any] else { continue }
                let label = d["Label"] as? String ?? String(f.dropLast(6))
                let prog = d["Program"] as? String ?? (d["ProgramArguments"] as? [String])?.first ?? ""
                out.append(PlistItem(label: label, file: path, kind: kind, program: prog, disabled: d["Disabled"] as? Bool ?? false))
            }
        }
        return out
    }

    static func services() -> [ServiceRow] {
        let pl = Dictionary(plists().map { ($0.label, $0) }, uniquingKeysWith: { a, _ in a })
        var rows: [ServiceRow] = []
        for line in Sys.run("/bin/launchctl", ["list"]).split(separator: "\n").dropFirst() {
            let parts = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 3 else { continue }
            let pid = Int32(parts[0])
            let label = parts[2]
            let p = pl[label]
            var group = ""
            if label.hasPrefix("com.apple.") { group = "Apple" }
            else if let p { group = ["user": "LaunchAgents (~)", "agent": "LaunchAgents", "daemon": "LaunchDaemons"][p.kind] ?? "" }
            rows.append(ServiceRow(name: label, pid: pid, running: pid != nil, desc: p.map { ($0.program as NSString).lastPathComponent } ?? "", group: group))
        }
        return rows
    }

    private static func disabledMap(_ domain: String) -> [String: Bool] {
        var m: [String: Bool] = [:]
        for g in Sys.allMatches("\"([^\"]+)\" => (\\w+)", Sys.run("/bin/launchctl", ["print-disabled", domain])) {
            m[g[1]] = g[2] == "disabled" || g[2] == "true"
        }
        return m
    }

    private static var pubCache: [String: String] = [:]
    static func publisher(_ path: String) -> String {
        if let p = pubCache[path] { return p }
        var result = ""
        var code: SecStaticCode?
        if SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == errSecSuccess, let code {
            var info: CFDictionary?
            if SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
               let d = info as? [String: Any], let certs = d[kSecCodeInfoCertificates as String] as? [SecCertificate], let leaf = certs.first,
               let summary = SecCertificateCopySubjectSummary(leaf) as String? {
                if summary.hasPrefix("Developer ID Application: ") {
                    result = String(summary.dropFirst("Developer ID Application: ".count))
                    if let r = result.range(of: " \\([A-Z0-9]+\\)$", options: .regularExpression) { result.removeSubrange(r) }
                } else if summary.contains("Software Signing") || summary.contains("Apple Mac OS Application Signing") {
                    result = "Apple Inc."
                }
            }
        }
        pubCache[path] = result
        return result
    }

    static func bundleName(_ bundle: String) -> String {
        if let b = Bundle(path: bundle) {
            if let n = b.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, !n.isEmpty { return n }
            if let n = b.object(forInfoDictionaryKey: "CFBundleName") as? String, !n.isEmpty { return n }
        }
        return ((bundle as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    static func startup() -> [StartupRow] {
        let du = disabledMap("gui/\(uid)"), ds = disabledMap("system")
        return plists().map { p in
            var bundle: String? = nil
            if let r = p.program.range(of: ".app/") { bundle = String(p.program[..<r.lowerBound]) + ".app" }
            let name = bundle.map(bundleName) ?? p.label
            let dis = (p.kind == "daemon" ? ds : du)[p.label] ?? p.disabled
            let target = bundle ?? p.program
            let sysBin = ["/bin/", "/sbin/", "/usr/bin/", "/usr/sbin/", "/usr/libexec/", "/System/"].contains { target.hasPrefix($0) } && !p.label.hasPrefix("com.apple.")
            let pub = !sysBin && FileManager.default.fileExists(atPath: target) ? publisher(target) : ""
            return StartupRow(label: p.label, name: name, kind: p.kind, publisher: pub, enabled: !dis, program: p.program, file: p.file, bundle: bundle)
        }
    }

    static func serviceAction(_ label: String, _ action: String) -> [String] {
        let target = "gui/\(uid)/\(label)"
        let args: [String]
        switch action {
        case "start": args = ["kickstart", target]
        case "restart": args = ["kickstart", "-k", target]
        default: args = ["kill", "SIGTERM", target]
        }
        let r = Sys.run2("/bin/launchctl", args)
        return r.code == 0 ? [] : [(r.err.isEmpty ? r.out : r.err).trimmingCharacters(in: .whitespacesAndNewlines)]
    }

    static func toggle(_ row: StartupRow, enable: Bool) -> [String] {
        let domain = row.kind == "daemon" ? "system" : "gui/\(uid)"
        let r = Sys.run2("/bin/launchctl", [enable ? "enable" : "disable", "\(domain)/\(row.label)"])
        return r.code == 0 ? [] : [(r.err.isEmpty ? r.out : r.err).trimmingCharacters(in: .whitespacesAndNewlines)]
    }
}
