"""Apple Silicon GPU frequency / power via the private IOReport library (no sudo).

Same data source powermetrics uses: 'GPU Stats / GPU Performance States' residency
(P-states mapped to the pmgr 'voltage-states9' frequency table) and the
'Energy Model / GPU Energy' counter.
"""
import ctypes
import re
import subprocess
import time

try:
    import objc
    from Foundation import NSString
except Exception:  # pragma: no cover
    objc = None

vp = ctypes.c_void_p


def _pmgr():
    return subprocess.run(["ioreg", "-r", "-n", "pmgr", "-w", "0"], capture_output=True, text=True).stdout


def _decode_mhz(v):
    """pmgr DVFS table entry -> MHz. M1-M3 store Hz; M5-era CPU tables store a period-like
    value where MHz = 65535000 / v (calibrated on M5 Ultra: 14222 -> 4608 MHz, matches a
    measured 4606 MHz single-core clock)."""
    if v > 1e7:
        return v / 1e6
    if 5000 <= v <= 200000:
        return 65535000 / v
    return None


def _table(out, key):
    m = re.search(r'"' + re.escape(key) + r'" = <([0-9a-f]+)>', out)
    if not m:
        return []
    b = bytes.fromhex(m.group(1))
    return [int.from_bytes(b[i:i + 4], "little") for i in range(0, len(b) - 7, 8)]


def _cpu_freq_table(out, kind, nstates):
    """kind: 'P' (perflevel0 cluster) or 'E' (the other cluster type)."""
    keys = ["voltage-states5-sram", "voltage-states5"] if kind == "P" else \
           ["voltage-states1-sram", "voltage-states1", "voltage-states22", "voltage-states23"]
    for k in keys:
        raw = _table(out, k)
        if not raw or (nstates and len(raw) != nstates):
            continue
        mhz = [_decode_mhz(v) for v in raw]
        if all(f and 300 <= f <= 7000 for f in mhz):
            return mhz
    return []


def _gpu_freq_table():
    out = _pmgr()
    m = re.search(r'"voltage-states9" = <([0-9a-f]+)>', out)
    if not m:
        return []
    b = bytes.fromhex(m.group(1))
    freqs = [int.from_bytes(b[i:i + 4], "little") / 1e6 for i in range(0, len(b) - 7, 8)]
    return [f for f in freqs if f > 0]


class GpuReport:
    def __init__(self):
        self.ok = False
        self.freqs = []
        self.prev = None
        self.prev_t = None
        try:
            self._init()
            self.ok = True
        except Exception:
            self.ok = False

    def _init(self):
        if objc is None:
            raise RuntimeError("pyobjc missing")
        self.cf = cf = ctypes.CDLL("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
        self.ior = ior = ctypes.CDLL("/usr/lib/libIOReport.dylib")
        sig = [
            ("IOReportCopyChannelsInGroup", vp, [vp, vp, ctypes.c_uint64, ctypes.c_uint64, ctypes.c_uint64]),
            ("IOReportMergeChannels", None, [vp, vp, vp]),
            ("IOReportCreateSubscription", vp, [vp, vp, ctypes.POINTER(vp), ctypes.c_uint64, vp]),
            ("IOReportCreateSamples", vp, [vp, vp, vp]),
            ("IOReportCreateSamplesDelta", vp, [vp, vp, vp]),
            ("IOReportChannelGetGroup", vp, [vp]),
            ("IOReportChannelGetSubGroup", vp, [vp]),
            ("IOReportChannelGetChannelName", vp, [vp]),
            ("IOReportChannelGetUnitLabel", vp, [vp]),
            ("IOReportStateGetCount", ctypes.c_int32, [vp]),
            ("IOReportStateGetNameForIndex", vp, [vp, ctypes.c_int32]),
            ("IOReportStateGetResidency", ctypes.c_int64, [vp, ctypes.c_int32]),
            ("IOReportSimpleGetIntegerValue", ctypes.c_int64, [vp, vp]),
        ]
        for name, res, args in sig:
            f = getattr(ior, name)
            f.restype, f.argtypes = res, args
        cf.CFDictionaryCreateMutableCopy.restype = vp
        cf.CFDictionaryCreateMutableCopy.argtypes = [vp, ctypes.c_long, vp]
        cf.CFRelease.argtypes = [vp]
        self._strs = [NSString.stringWithString_(s) for s in ("GPU Stats", "GPU Performance States", "Energy Model",
                                                               "CPU Stats", "CPU Core Performance States")]
        g = ior.IOReportCopyChannelsInGroup(self._strs[0].__c_void_p__(), self._strs[1].__c_void_p__(), 0, 0, 0)
        e = ior.IOReportCopyChannelsInGroup(self._strs[2].__c_void_p__(), None, 0, 0, 0)
        if not g:
            raise RuntimeError("no GPU channels")
        if e:
            ior.IOReportMergeChannels(g, e, None)
        c = ior.IOReportCopyChannelsInGroup(self._strs[3].__c_void_p__(), self._strs[4].__c_void_p__(), 0, 0, 0)
        if c:
            ior.IOReportMergeChannels(g, c, None)
        self.cpu_tables = {}
        self.chans = cf.CFDictionaryCreateMutableCopy(None, 0, g)
        sd = vp()
        self.sub = ior.IOReportCreateSubscription(None, self.chans, ctypes.byref(sd), 0, None)
        if not self.sub:
            raise RuntimeError("subscription failed")
        self.freqs = _gpu_freq_table()
        self.prev = ior.IOReportCreateSamples(self.sub, self.chans, None)
        self.prev_t = time.time()

    @staticmethod
    def _o(p):
        return objc.objc_object(c_void_p=p) if p else None

    def sample(self):
        """Returns {'freq': MHz, 'active': %, 'power': W} averaged since the previous call."""
        if not self.ok:
            return {}
        ior, cf = self.ior, self.cf
        cur = ior.IOReportCreateSamples(self.sub, self.chans, None)
        now = time.time()
        dt = max(now - self.prev_t, 1e-3)
        dptr = ior.IOReportCreateSamplesDelta(self.prev, cur, None)
        cf.CFRelease(self.prev)
        self.prev, self.prev_t = cur, now
        if not dptr:
            return {}
        res = {}
        cpu = {}
        try:
            d = self._o(dptr)
            for ch in d["IOReportChannels"]:
                p = ch.__c_void_p__()
                grp = str(self._o(ior.IOReportChannelGetGroup(p)) or "")
                name = str(self._o(ior.IOReportChannelGetChannelName(p)) or "")
                if grp == "GPU Stats" and name == "GPUPH":
                    n = ior.IOReportStateGetCount(p)
                    total = active = weighted = 0
                    k = 0
                    for i in range(n):
                        r = ior.IOReportStateGetResidency(p, i)
                        sname = str(self._o(ior.IOReportStateGetNameForIndex(p, i)) or "")
                        total += r
                        if sname in ("OFF", "IDLE", "DOWN"):
                            continue
                        f = self.freqs[k] if k < len(self.freqs) else (self.freqs[-1] if self.freqs else 0)
                        k += 1
                        active += r
                        weighted += r * f
                    res["freq"] = weighted / active if active else 0
                    res["active"] = active / total * 100 if total else 0
                elif grp == "CPU Stats" and "_CPU" in name:
                    kind = "P" if "PCPU" in name else "E"
                    n = ior.IOReportStateGetCount(p)
                    if kind not in self.cpu_tables:
                        self.cpu_tables[kind] = _cpu_freq_table(_pmgr(), kind, n - 1)
                    tbl = self.cpu_tables[kind]
                    if not tbl:
                        continue
                    acc = cpu.setdefault(kind, [0, 0, 0])  # active, weighted, total
                    for i in range(n):
                        r = ior.IOReportStateGetResidency(p, i)
                        acc[2] += r
                        sname = str(self._o(ior.IOReportStateGetNameForIndex(p, i)) or "")
                        mm = re.match(r"V(\d+)", sname)
                        if not mm or not r:
                            continue
                        idx = int(mm.group(1))
                        if idx < len(tbl):
                            acc[0] += r
                            acc[1] += r * tbl[idx]
                elif grp == "Energy Model" and name == "GPU Energy":
                    v = ior.IOReportSimpleGetIntegerValue(p, None)
                    unit = str(self._o(ior.IOReportChannelGetUnitLabel(p)) or "nJ").strip()
                    scale = {"mJ": 1e-3, "uJ": 1e-6, "µJ": 1e-6, "nJ": 1e-9}.get(unit, 1e-9)
                    res["power"] = v * scale / dt
        finally:
            cf.CFRelease(dptr)
        if cpu:
            out = {}
            ta = tw = 0
            for kind, (a, w, tot) in cpu.items():
                out[kind] = {"freq": w / a if a else 0, "active": a / tot * 100 if tot else 0,
                             "max": max(self.cpu_tables.get(kind) or [0])}
                ta += a
                tw += w
            out["avg"] = tw / ta if ta else 0
            res["cpu"] = out
        return res


if __name__ == "__main__":
    g = GpuReport()
    print("ok", g.ok, "freqs", g.freqs)
    for _ in range(3):
        time.sleep(1)
        print(g.sample())
