#!/usr/bin/env python3
"""Win11-style Task Manager for macOS.

    .venv/bin/python app.py            # native window (pywebview / WKWebView)
    .venv/bin/python app.py --serve    # dev mode: http://127.0.0.1:8765 in any browser
"""
import base64
import getpass
import glob
import json
import os
import plistlib
import re
import subprocess
import sys
import threading
import time
import urllib.parse

import psutil

from ioreport import GpuReport

try:
    import AppKit
except Exception:  # pragma: no cover
    AppKit = None

HERE = os.path.dirname(os.path.abspath(__file__))
WEB = os.path.join(HERE, "web")
SETTINGS_PATH = os.path.expanduser("~/Library/Application Support/Win11TaskManager/settings.json")
NCPU = psutil.cpu_count() or 1
UID = os.getuid()
ME = getpass.getuser()
DEFAULT_SETTINGS = {
    "theme": "system",          # light | dark | system
    "startPage": "processes",
    "speed": "normal",          # high | normal | low | paused
    "onTop": False,
    "navExpanded": True,
    "lang": "auto",             # auto | zh | en
    "groupByType": True,
}
_window = None


def sh(cmd, timeout=5):
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return r.stdout
    except Exception:
        return ""


def sysctl(name):
    return sh(["sysctl", "-n", name], 2).strip()


# ---------------------------------------------------------------- static info
STATIC = {}


def load_static():
    s = STATIC
    s["cpuName"] = sysctl("machdep.cpu.brand_string") or "CPU"
    s["cores"] = psutil.cpu_count(logical=False) or NCPU
    s["logical"] = NCPU
    s["pcores"] = sysctl("hw.perflevel0.physicalcpu")
    s["ecores"] = sysctl("hw.perflevel1.physicalcpu")
    s["pname"] = sysctl("hw.perflevel0.name") or "Performance"
    s["ename"] = sysctl("hw.perflevel1.name") or "Efficiency"
    s["l1"] = int(sysctl("hw.l1dcachesize") or 0)
    s["l2"] = int(sysctl("hw.perflevel0.l2cachesize") or sysctl("hw.l2cachesize") or 0)
    s["l3"] = int(sysctl("hw.l3cachesize") or 0)
    s["model"] = sysctl("hw.model")
    hz = sysctl("hw.cpufrequency")
    s["baseGHz"] = round(int(hz) / 1e9, 2) if hz.isdigit() else None
    s["memTotal"] = psutil.virtual_memory().total
    s["virtualization"] = sysctl("kern.hv_support") == "1"
    du = sh(["diskutil", "info", "/"])
    m = re.search(r"Device / Media Name:\s*(.+)", du) or re.search(
        r"Device / Media Name:\s*(.+)", sh(["diskutil", "info", "disk0"]))
    s["diskName"] = m.group(1).strip() if m else "Disk"
    s["diskSSD"] = "Solid State:               Yes" in du or re.search(r"Solid State:\s*Yes", du) is not None
    m = re.search(r"File System Personality:\s*(.+)", du)
    s["diskFS"] = m.group(1).strip() if m else ""
    try:
        u = psutil.disk_usage("/")
        s["diskTotal"] = u.total
    except Exception:
        s["diskTotal"] = 0
    d0 = sh(["diskutil", "info", "disk0"])
    g = lambda pat, txt: (re.search(pat, txt).group(1).strip() if re.search(pat, txt) else "")
    s["diskProtocol"] = g(r"Protocol:\s*(.+)", d0)
    s["diskSmart"] = g(r"SMART Status:\s*(.+)", d0)
    s["diskLocation"] = g(r"Device Location:\s*(.+)", d0)
    s["diskDevice"] = "disk0"
    s["volName"] = g(r"Volume Name:\s*(.+)", du)
    s["fileVault"] = g(r"FileVault:\s*(.+)", du)
    s["hostname"] = sh(["scutil", "--get", "LocalHostName"]).strip()
    s["dns"] = list(dict.fromkeys(re.findall(r"nameserver\[\d+\] : (\S+)", sh(["scutil", "--dns"]))))[:3]
    # network hardware ports
    ports, macs = {}, {}
    cur = dev = None
    for line in sh(["networksetup", "-listallhardwareports"]).splitlines():
        if line.startswith("Hardware Port:"):
            cur = line.split(":", 1)[1].strip()
        elif line.startswith("Device:") and cur:
            dev = line.split(":", 1)[1].strip()
            ports[dev] = cur
        elif line.startswith("Ethernet Address:") and dev:
            macs[dev] = line.split(":", 1)[1].strip()
    s["ports"], s["macs"] = ports, macs
    gpu = sh(["ioreg", "-r", "-d", "1", "-w", "0", "-c", "IOAccelerator"])
    m = re.search(r'"model" = "([^"]+)"', gpu)
    s["gpuName"] = m.group(1) if m else "GPU"
    m = re.search(r'"gpu-core-count"\s*=\s*(\d+)', gpu)
    s["gpuCores"] = int(m.group(1)) if m else None
    m = re.search(r'"MetalPluginName" = "([^"]+)"', gpu)
    s["gpuDriver"] = m.group(1) if m else ""
    s["gpuFreqs"] = SAMPLER.gpurep.freqs if SAMPLER.gpurep else []
    try:
        sp = json.loads(sh(["system_profiler", "SPDisplaysDataType", "-json"], 10) or "{}")
        g0 = (sp.get("SPDisplaysDataType") or [{}])[0]
        s["metal"] = (g0.get("spdisplays_mtlgpufamilysupport") or "").replace("spdisplays_metal", "Metal ")
        s["displays"] = [d.get("_name", "") for d in g0.get("spdisplays_ndrvs", [])]
        s["vendor"] = (g0.get("spdisplays_vendor") or "Apple").replace("sppci_vendor_", "")
    except Exception:
        s["metal"], s["displays"] = "", []
    s["osVersion"] = sh(["sw_vers", "-productVersion"]).strip()
    mem = sh(["system_profiler", "SPMemoryDataType"], 10)
    m = re.search(r"Type:\s*(.+)", mem)
    s["memType"] = m.group(1).strip() if m else ""
    m = re.search(r"Manufacturer:\s*(.+)", mem)
    s["memMaker"] = m.group(1).strip() if m else ""
    s["memSize"] = int(sysctl("hw.memsize") or 0)
    s["memSpeed"] = mem_spec(s["cpuName"], s.get("gpuCores"))


# Apple Silicon unified-memory bandwidth (Apple published specs; GB/s, MT/s or None).
# Keys: chip name -> value, or {gpu_core_threshold: value} for binned chips.
MEM_SPEC = {
    "Apple M1": (68.25, 4266), "Apple M1 Pro": (200, 6400), "Apple M1 Max": (400, 6400), "Apple M1 Ultra": (800, 6400),
    "Apple M2": (100, 6400), "Apple M2 Pro": (200, 6400), "Apple M2 Max": (400, 6400), "Apple M2 Ultra": (800, 6400),
    "Apple M3": (100, 6400), "Apple M3 Pro": (150, 6400), "Apple M3 Max": {0: (300, 6400), 40: (400, 6400)},
    "Apple M3 Ultra": (819, 6400),
    "Apple M4": (120, 7500), "Apple M4 Pro": (273, 8533), "Apple M4 Max": {0: (410, 8533), 40: (546, 8533)},
    "Apple M5": (153, 9600), "Apple M5 Ultra": (1228.8, None),
}


def mem_spec(chip, gpu_cores):
    v = MEM_SPEC.get(chip)
    if isinstance(v, dict):
        v = v[max(k for k in v if (gpu_cores or 0) >= k)]
    if not v:
        return ""
    gbs, mts = v
    bw = f"{gbs / 1000:.1f} TB/s" if gbs >= 1000 else f"{gbs:g} GB/s"
    return f"{bw} ({mts} MT/s)" if mts else bw


# ---------------------------------------------------------------- apps & icons
_icon_cache = {}


def running_apps():
    if not AppKit:
        return []
    out = []
    for a in AppKit.NSWorkspace.sharedWorkspace().runningApplications():
        if a.activationPolicy() != 0:  # NSApplicationActivationPolicyRegular
            continue
        url = a.bundleURL()
        out.append({
            "pid": int(a.processIdentifier()),
            "name": str(a.localizedName() or ""),
            "bundle": str(url.path()) if url else None,
        })
    return out


def icon_png(path, size=32):
    if path in _icon_cache:
        return _icon_cache[path]
    data = None
    if AppKit and path:
        try:
            img = AppKit.NSWorkspace.sharedWorkspace().iconForFile_(path)
            rep = AppKit.NSBitmapImageRep.alloc().initWithBitmapDataPlanes_pixelsWide_pixelsHigh_bitsPerSample_samplesPerPixel_hasAlpha_isPlanar_colorSpaceName_bytesPerRow_bitsPerPixel_(
                None, size, size, 8, 4, True, False, AppKit.NSDeviceRGBColorSpace, 0, 0)
            AppKit.NSGraphicsContext.saveGraphicsState()
            ctx = AppKit.NSGraphicsContext.graphicsContextWithBitmapImageRep_(rep)
            AppKit.NSGraphicsContext.setCurrentContext_(ctx)
            img.drawInRect_fromRect_operation_fraction_(((0, 0), (size, size)), ((0, 0), (0, 0)),
                                                        AppKit.NSCompositingOperationSourceOver, 1.0)
            ctx.flushGraphics()
            AppKit.NSGraphicsContext.restoreGraphicsState()
            png = rep.representationUsingType_properties_(AppKit.NSBitmapImageFileTypePNG, {})
            data = "data:image/png;base64," + base64.b64encode(bytes(png)).decode()
        except Exception:
            data = None
    _icon_cache[path] = data
    return data


_bundle_name_cache = {}


def bundle_name(bundle):
    if bundle in _bundle_name_cache:
        return _bundle_name_cache[bundle]
    name = os.path.splitext(os.path.basename(bundle))[0]
    try:
        with open(os.path.join(bundle, "Contents", "Info.plist"), "rb") as f:
            info = plistlib.load(f)
        name = info.get("CFBundleDisplayName") or info.get("CFBundleName") or name
    except Exception:
        pass
    _bundle_name_cache[bundle] = name
    return name


# ---------------------------------------------------------------- sampler
class Sampler:
    def __init__(self):
        self.lock = threading.Lock()
        self.prev = None
        self.last = None
        self.last_t = 0
        psutil.cpu_percent()
        psutil.cpu_percent(percpu=True)
        self.cpufreq = None
        self.gpurep = GpuReport()
        if not self.gpurep.ok:
            self.gpurep = None


    def snapshot(self):
        with self.lock:
            now = time.time()
            if self.last and now - self.last_t < 0.25:
                return self.last
            self.last = self._sample(now)
            self.last_t = now
            return self.last

    def _gpu(self):
        out = sh(["ioreg", "-r", "-d", "1", "-w", "0", "-c", "IOAccelerator"], 2)
        def num(key):
            m = re.search(r'"' + re.escape(key) + r'"=(\d+)', out)
            return int(m.group(1)) if m else 0
        g = {"util": num("Device Utilization %"), "renderer": num("Renderer Utilization %"),
             "tiler": num("Tiler Utilization %"), "mem": num("In use system memory"),
             "alloc": num("Alloc system memory"), "freq": None, "active": None, "power": None}
        if self.gpurep is not None:
            g.update(self.gpurep.sample())
        self.cpufreq = g.pop("cpu", None)
        return g

    def _vm(self, now):
        out = sh(["vm_stat"], 2)
        m = re.search(r"page size of (\d+)", out)
        ps = int(m.group(1)) if m else 16384
        v = {k.strip().strip('"'): int(n) for k, n in re.findall(r"^(.+?):\s+(\d+)\.", out, re.M)}
        g = lambda k: v.get(k, 0) * ps
        res = {
            "app": max(0, g("Anonymous pages") - g("Pages purgeable")),
            "wiredP": g("Pages wired down"),
            "compressed": g("Pages occupied by compressor"),
            "compressedOrig": g("Pages stored in compressor"),
            "cachedFiles": g("File-backed pages") + g("Pages purgeable"),
            "freeP": g("Pages free") + g("Pages speculative"),
            "pageins": 0, "pageouts": 0, "swapins": 0, "swapouts": 0,
        }
        cnt = {k: v.get(n, 0) for k, n in (("pageins", "Pageins"), ("pageouts", "Pageouts"), ("swapins", "Swapins"), ("swapouts", "Swapouts"))}
        if getattr(self, "prev_vm", None):
            dt = max(now - self.prev_vm[0], 1e-3)
            for k in cnt:
                res[k] = max(0, cnt[k] - self.prev_vm[1][k]) * ps / dt
        self.prev_vm = (now, cnt)
        lvl = sysctl("kern.memorystatus_level")
        res["pressure"] = 100 - int(lvl) if lvl.isdigit() else None
        return res

    def _sample(self, now):
        apps = running_apps()
        app_by_pid = {a["pid"]: a for a in apps}
        prefixes = sorted([(a["bundle"].rstrip("/") + "/", a) for a in apps if a["bundle"]],
                          key=lambda x: -len(x[0]))
        procs = []
        threads = 0
        for p in psutil.process_iter(["pid", "ppid", "name", "username", "status", "memory_info",
                                      "num_threads", "exe", "nice", "cpu_times"]):
            i = p.info
            try:
                cpu = p.cpu_percent() / NCPU
            except Exception:
                cpu = 0.0
            exe = i.get("exe") or ""
            mi = i.get("memory_info")
            nt = i.get("num_threads") or 0
            threads += nt
            ct = i.get("cpu_times")
            app = None
            if i["pid"] in app_by_pid:
                app = i["pid"]
            else:
                for pre, a in prefixes:
                    if exe.startswith(pre):
                        app = a["pid"]
                        break
            m = re.match(r"^(.*?\.app)/", exe)
            bundle = m.group(1) if m else None
            user = i.get("username") or ""
            procs.append({
                "pid": i["pid"], "ppid": i.get("ppid") or 0,
                "name": i.get("name") or "?",
                "user": user,
                "status": i.get("status") or "",
                "cpu": round(cpu, 2),
                "mem": mi.rss if mi else 0,
                "threads": nt,
                "nice": i.get("nice") if i.get("nice") is not None else 0,
                "exe": exe,
                "bundle": bundle,
                "app": app,
                "cputime": (ct.user + ct.system) if ct else 0,
                "system": user not in (ME, "") and not app,
            })

        cpu = psutil.cpu_percent()
        percpu = psutil.cpu_percent(percpu=True)
        try:
            f = psutil.cpu_freq()
            freq = f.current / 1000 if f and f.current else None
        except Exception:
            freq = None
        vm = psutil.virtual_memory()
        sw = psutil.swap_memory()
        dio = psutil.disk_io_counters()
        nio = psutil.net_io_counters(pernic=True)
        gpu = self._gpu()
        if self.cpufreq and self.cpufreq.get("avg"):
            freq = self.cpufreq["avg"] / 1000

        disk = {"read": 0, "write": 0, "active": 0, "resp": 0, "riops": 0, "wiops": 0}
        nets = []
        dt = max(now - self.prev["t"], 1e-3) if self.prev else 1
        if self.prev:
            dt = max(now - self.prev["t"], 1e-3)
            pd = self.prev["dio"]
            if dio and pd:
                disk["read"] = max(0, dio.read_bytes - pd.read_bytes) / dt
                disk["write"] = max(0, dio.write_bytes - pd.write_bytes) / dt
                busy = (dio.read_time - pd.read_time) + (dio.write_time - pd.write_time)
                ops = (dio.read_count - pd.read_count) + (dio.write_count - pd.write_count)
                disk["resp"] = busy / ops if ops > 0 else 0
                disk["riops"] = max(0, dio.read_count - pd.read_count) / dt
                disk["wiops"] = max(0, dio.write_count - pd.write_count) / dt
                disk["active"] = min(100.0, max(0.0, busy / (dt * 1000) * 100))
        if now - getattr(self, "_gw_t", 0) > 10:
            r = sh(["route", "-n", "get", "default"], 2)
            gw = re.search(r"gateway: (\S+)", r)
            ifc = re.search(r"interface: (\S+)", r)
            self._gw = {ifc.group(1): gw.group(1)} if gw and ifc else {}
            self._gw_t = now
        addrs = psutil.net_if_addrs()
        stats = psutil.net_if_stats()
        for nic, c in nio.items():
            if re.match(r"^(lo|utun|awdl|llw|bridge|anpi|ap|gif|stf|XHC)", nic):
                continue
            st = stats.get(nic)
            if not st or not st.isup:
                continue
            v4 = [a.address for a in addrs.get(nic, []) if a.family == 2]
            v6 = [a.address.split("%")[0] for a in addrs.get(nic, []) if a.family == 30]
            if not v4 or nic not in STATIC.get("ports", {}):
                continue
            sent = recv = 0
            if self.prev and nic in self.prev["nio"]:
                dt = max(now - self.prev["t"], 1e-3)
                pc = self.prev["nio"][nic]
                sent = max(0, c.bytes_sent - pc.bytes_sent) * 8 / dt
                recv = max(0, c.bytes_recv - pc.bytes_recv) * 8 / dt
            pk = {"pin": 0, "pout": 0}
            if self.prev and nic in self.prev["nio"]:
                pc = self.prev["nio"][nic]
                pk = {"pin": max(0, c.packets_recv - pc.packets_recv) / dt, "pout": max(0, c.packets_sent - pc.packets_sent) / dt}
            mac = [a.address for a in addrs.get(nic, []) if a.family == psutil.AF_LINK]
            port = STATIC.get("ports", {}).get(nic, "")
            nets.append({"nic": nic, "port": port,
                         "kind": "wifi" if "Wi-Fi" in port else "ethernet",
                         "sent": sent, "recv": recv, "v4": v4[:1], "v6": v6[:2],
                         "speed": st.speed, "mtu": st.mtu, "duplex": int(st.duplex),
                         "mac": STATIC.get("macs", {}).get(nic) or (mac[0] if mac else ""), "totSent": c.bytes_sent, "totRecv": c.bytes_recv,
                         "errs": c.errin + c.errout, "gateway": self._gw.get(nic, ""), **pk})
        self.prev = {"t": now, "dio": dio, "nio": nio}
        try:
            du = psutil.disk_usage("/System/Volumes/Data")
            disk_used, disk_free = du.used, du.free
        except Exception:
            disk_used = disk_free = 0

        return {
            "t": now,
            "self": os.getpid(),
            "apps": apps,
            "procs": procs,
            "sys": {
                "cpu": cpu, "percpu": percpu, "freq": freq, "clusters": self.cpufreq,
                "nproc": len(procs), "threads": threads,
                "uptime": now - psutil.boot_time(),
                "mem": {"total": vm.total, "used": vm.used, "avail": vm.available,
                        "free": vm.free, "active": getattr(vm, "active", 0),
                        "inactive": getattr(vm, "inactive", 0), "wired": getattr(vm, "wired", 0),
                        "percent": vm.percent, "swapUsed": sw.used, "swapTotal": sw.total,
                        **self._vm(now)},
                "disk": dict(disk, used=disk_used, free=disk_free),
                "nets": nets,
                "gpu": gpu,
            },
        }


SAMPLER = Sampler()


# ---------------------------------------------------------------- launchd
AGENT_DIRS = [
    (os.path.expanduser("~/Library/LaunchAgents"), "user"),
    ("/Library/LaunchAgents", "agent"),
    ("/Library/LaunchDaemons", "daemon"),
]
_codesign_cache = {}


def publisher_of(path):
    if not path:
        return ""
    if path in _codesign_cache:
        return _codesign_cache[path]
    pub = ""
    try:
        r = subprocess.run(["codesign", "-dv", "--verbose=2", path], capture_output=True, text=True, timeout=3)
        m = re.search(r"Authority=Developer ID Application: (.+?)(?: \([A-Z0-9]+\))?$", r.stderr, re.M)
        if m:
            pub = m.group(1)
        elif "Authority=Software Signing" in r.stderr or "Authority=Apple Mac OS Application Signing" in r.stderr:
            pub = "Apple Inc."
    except Exception:
        pass
    _codesign_cache[path] = pub
    return pub


def read_plists():
    items = []
    for d, kind in AGENT_DIRS:
        for f in sorted(glob.glob(os.path.join(d, "*.plist"))):
            try:
                with open(f, "rb") as fh:
                    pl = plistlib.load(fh)
            except Exception:
                continue
            label = pl.get("Label") or os.path.basename(f)[:-6]
            prog = pl.get("Program") or (pl.get("ProgramArguments") or [None])[0]
            items.append({"label": label, "file": f, "kind": kind, "program": prog or "",
                          "runAtLoad": bool(pl.get("RunAtLoad")) or bool(pl.get("KeepAlive")),
                          "plistDisabled": bool(pl.get("Disabled"))})
    return items


def disabled_map(domain):
    out = sh(["launchctl", "print-disabled", domain])
    res = {}
    for m in re.finditer(r'"([^"]+)" => (\w+)', out):
        res[m.group(1)] = m.group(2) in ("disabled", "true")
    return res


# ---------------------------------------------------------------- settings
def load_settings():
    s = dict(DEFAULT_SETTINGS)
    try:
        with open(SETTINGS_PATH) as f:
            s.update(json.load(f))
    except Exception:
        pass
    return s


# ---------------------------------------------------------------- JS API
class Api:
    # ---- data
    def static(self):
        return STATIC

    def snapshot(self):
        return SAMPLER.snapshot()

    def icons(self, paths):
        return {p: icon_png(p) for p in paths}

    def services(self):
        plists = {i["label"]: i for i in read_plists()}
        rows = []
        for line in sh(["launchctl", "list"]).splitlines()[1:]:
            parts = line.split("\t")
            if len(parts) != 3:
                continue
            pid, status, label = parts
            pl = plists.get(label)
            prog = pl["program"] if pl else ""
            if label.startswith("com.apple."):
                group = "Apple"
            elif pl:
                group = {"user": "LaunchAgents (~)", "agent": "LaunchAgents", "daemon": "LaunchDaemons"}[pl["kind"]]
            else:
                group = ""
            rows.append({"name": label, "pid": int(pid) if pid.isdigit() else None,
                         "running": pid.isdigit(), "exit": status,
                         "desc": os.path.basename(prog) if prog else "", "group": group})
        return rows

    def startup(self):
        dis_user = disabled_map(f"gui/{UID}")
        dis_sys = disabled_map("system")
        rows = []
        for it in read_plists():
            prog = it["program"]
            m = re.match(r"^(.*?\.app)/", prog or "")
            bundle = m.group(1) if m else None
            name = bundle_name(bundle) if bundle else it["label"]
            dmap = dis_sys if it["kind"] == "daemon" else dis_user
            disabled = dmap.get(it["label"], it["plistDisabled"])
            rows.append({"label": it["label"], "name": name, "kind": it["kind"],
                         "publisher": publisher_of(bundle or prog) if prog and os.path.exists(prog) else "",
                         "enabled": not disabled, "program": prog, "file": it["file"],
                         "icon": bundle})
        return rows

    def users(self):
        return [{"name": u.name, "terminal": u.terminal, "host": u.host, "started": u.started}
                for u in psutil.users()]

    # ---- actions
    def end_task(self, pids, tree=False):
        errs = []
        for pid in pids:
            try:
                p = psutil.Process(pid)
                targets = (p.children(recursive=True) if tree else []) + [p]
                for t in targets:
                    t.terminate()
            except psutil.AccessDenied:
                errs.append(f"{pid}: access denied")
            except psutil.NoSuchProcess:
                pass
            except Exception as e:
                errs.append(f"{pid}: {e}")
        return {"ok": not errs, "errors": errs}

    def efficiency(self, pids, on=True):
        errs = []
        for pid in pids:
            try:
                psutil.Process(pid).nice(19 if on else 0)
            except psutil.AccessDenied:
                errs.append(f"{pid}: access denied")
            except Exception as e:
                errs.append(f"{pid}: {e}")
        return {"ok": not errs, "errors": errs}

    def run_task(self, cmd):
        cmd = (cmd or "").strip()
        if not cmd:
            return {"ok": False, "errors": ["empty"]}
        exp = os.path.expanduser(cmd)
        try:
            if re.match(r"^[a-z]+://", cmd) or os.path.exists(exp):
                r = subprocess.run(["open", exp], capture_output=True, text=True)
            else:
                r = subprocess.run(["open", "-a", cmd], capture_output=True, text=True)
                if r.returncode != 0:
                    subprocess.Popen(cmd, shell=True, start_new_session=True,
                                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                    return {"ok": True}
            return {"ok": r.returncode == 0, "errors": [r.stderr.strip()] if r.returncode else []}
        except Exception as e:
            return {"ok": False, "errors": [str(e)]}

    def open_location(self, path):
        if path and os.path.exists(path):
            subprocess.run(["open", "-R", path])
            return True
        return False

    def search_online(self, name):
        subprocess.run(["open", "https://www.bing.com/search?q=" + urllib.parse.quote(name)])
        return True

    def switch_to(self, pid):
        if not AppKit:
            return False
        app = AppKit.NSRunningApplication.runningApplicationWithProcessIdentifier_(pid)
        if app:
            app.unhide()
            return bool(app.activateWithOptions_(1 << 1))  # ActivateAllWindows
        return False

    def service_action(self, label, action):
        target = f"gui/{UID}/{label}"
        cmd = {"start": ["launchctl", "kickstart", target],
               "restart": ["launchctl", "kickstart", "-k", target],
               "stop": ["launchctl", "kill", "SIGTERM", target]}.get(action)
        if not cmd:
            return {"ok": False, "errors": ["bad action"]}
        r = subprocess.run(cmd, capture_output=True, text=True)
        return {"ok": r.returncode == 0, "errors": [(r.stderr or r.stdout).strip()] if r.returncode else []}

    def startup_toggle(self, label, kind, enable):
        domain = "system" if kind == "daemon" else f"gui/{UID}"
        r = subprocess.run(["launchctl", "enable" if enable else "disable", f"{domain}/{label}"],
                           capture_output=True, text=True)
        return {"ok": r.returncode == 0, "errors": [(r.stderr or r.stdout).strip()] if r.returncode else []}

    # ---- settings / window
    def get_settings(self):
        return load_settings()

    def save_settings(self, s):
        os.makedirs(os.path.dirname(SETTINGS_PATH), exist_ok=True)
        with open(SETTINGS_PATH, "w") as f:
            json.dump(s, f, indent=2)
        if _window is not None:
            try:
                _window.on_top = bool(s.get("onTop"))
            except Exception:
                pass
        return True

    def win(self, action):
        w = _window
        if w is None:
            return "none"
        # Run window ops off the JS-bridge thread: calling destroy() from inside a js_api
        # call deadlocks pywebview's Cocoa backend (the app froze on X).
        fn = {"minimize": w.minimize, "maximize": w.maximize, "restore": w.restore,
              "close": w.destroy}.get(action)
        if fn:
            threading.Thread(target=fn, daemon=True).start()
        return action


API = Api()


# ---------------------------------------------------------------- dev server
def serve(port=8765):
    from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer

    class H(SimpleHTTPRequestHandler):
        def __init__(self, *a, **k):
            super().__init__(*a, directory=HERE, **k)

        def log_message(self, *a):
            pass

        def end_headers(self):
            self.send_header("Cache-Control", "no-store")
            super().end_headers()

        def do_GET(self):
            if self.path in ("/", ""):
                self.send_response(302)
                self.send_header("Location", "/web/index.html")
                self.end_headers()
                return
            return super().do_GET()

        def do_POST(self):
            name = self.path.rsplit("/", 1)[-1]
            n = int(self.headers.get("Content-Length") or 0)
            args = json.loads(self.rfile.read(n) or b"[]")
            fn = getattr(API, name, None)
            if name.startswith("_") or not callable(fn):
                self.send_error(404)
                return
            body = json.dumps(fn(*args)).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    print(f"http://127.0.0.1:{port}/")
    ThreadingHTTPServer(("127.0.0.1", port), H).serve_forever()


def set_app_identity():
    """Menu-bar name 'Task Manager' and a Dock icon drawn with AppKit."""
    if not AppKit:
        return
    try:
        info = AppKit.NSBundle.mainBundle().infoDictionary()
        info["CFBundleName"] = "Task Manager"
    except Exception:
        pass
    try:
        svg = os.path.join(WEB, "img", "appicon.svg")
        if os.path.exists(svg):
            img = AppKit.NSImage.alloc().initWithContentsOfFile_(svg)
            if img:
                AppKit.NSApplication.sharedApplication().setApplicationIconImage_(img)
    except Exception:
        pass


def main():
    global _window
    load_static()
    if "--serve" in sys.argv:
        serve()
        return
    import webview
    webview.settings["DRAG_REGION_DIRECT_TARGET_ONLY"] = True
    set_app_identity()
    st = load_settings()
    _window = webview.create_window(
        "Task Manager", url=os.path.join(WEB, "index.html"), js_api=API,
        width=1160, height=780, min_size=(560, 420),
        frameless=True, easy_drag=False, transparent=True, shadow=True,
        on_top=bool(st.get("onTop")), background_color="#202020", text_select=False,
    )
    webview.start(debug="--debug" in sys.argv, private_mode=False)
    os._exit(0)  # don't wait on sampler/IOReport threads once the window is gone


if __name__ == "__main__":
    main()
