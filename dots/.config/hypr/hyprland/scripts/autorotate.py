#!/usr/bin/env python3
"""Auto-rotate for convertibles and tablets (Hyprland).

Reads the accelerometer (directly from sysfs; iio-sensor-proxy is the fallback) and rotates the screen, the touchscreen and the pen together.
On a laptop with a tablet-mode switch (e.g. Lenovo Yoga) it rotates only in tablet / tent mode, so tilting the lid of an ordinary
laptop never turns the desktop. On a PC without an accelerometer it exits at once.

  autorotate.py           run the daemon (started by hyprland/execs.lua; a second copy exits at once)
  autorotate.py status    prints "on" or "off" (exit status 0 / 1): whether rotation follows the sensor
  autorotate.py on|off|toggle   switch rotation; the daemon keeps running, "off" just freezes the current orientation
  autorotate.py enable|disable  opt in / out: the daemon runs only where ~/.config/autorotate/enabled exists (./setup install creates it
                                on a Lenovo Yoga, or when asked; see --autorotate)
  autorotate.py is-yoga   exit status 0 on a Lenovo Yoga

Set AUTOROTATE_ALWAYS=1 to ignore the tablet-mode switch (laptops where it is missing or wrong).
"""
import atexit
import fcntl
import glob
import json
import math
import os
import re
import shutil
import signal
import struct
import subprocess
import sys
import threading
import time

STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "autorotate")
OFF_FLAG = os.path.join(STATE, "off")
# iio-sensor-proxy orientation -> Hyprland monitor transform (0 normal, 1 = 90, 2 = 180, 3 = 270)
TRANSFORM = {"normal": 0, "left-up": 1, "bottom-up": 2, "right-up": 3}


CONFIG = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "autorotate")
OPT_IN = os.path.join(CONFIG, "enabled")                      # the daemon runs only where this exists (the installers create it)


def is_yoga():
    """A Lenovo Yoga (the convertible line): auto-rotate is switched on for these without asking."""
    dmi = os.environ.get("AUTOROTATE_DMI_DIR", "/sys/class/dmi/id")
    def field(name):
        try:
            return open(os.path.join(dmi, name)).read().strip()
        except OSError:
            return ""
    return "lenovo" in field("sys_vendor").lower() and any(re.search(r"\byoga\b", field(f), re.I) for f in ("product_family", "product_version", "product_name"))


def set_opt_in(on):
    if on:
        os.makedirs(CONFIG, exist_ok=True)
        open(OPT_IN, "w").close()
    elif os.path.exists(OPT_IN):
        os.remove(OPT_IN)


def hyprland_instance(wait=0):
    """HYPRLAND_INSTANCE_SIGNATURE of the running Hyprland. From the environment, or - when started as a systemd user service, which does not
    inherit it - from the newest live socket in $XDG_RUNTIME_DIR/hypr. Waits up to `wait` seconds for Hyprland to appear."""
    base = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}", "hypr")
    for _ in range(max(1, int(wait / 2) + 1)):
        sig = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE")
        if not sig:
            try:
                live = [d for d in os.listdir(base) if os.path.exists(os.path.join(base, d, ".socket.sock"))]
                sig = max(live, key=lambda d: os.path.getmtime(os.path.join(base, d))) if live else None
            except OSError:
                sig = None
        if sig:
            os.environ["HYPRLAND_INSTANCE_SIGNATURE"] = sig
            return sig
        time.sleep(2)
    return None


def run(*cmd):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=10).stdout
    except (OSError, subprocess.TimeoutExpired):
        return ""


def enabled():
    return not os.path.exists(OFF_FLAG)


def set_enabled(on):
    os.makedirs(STATE, exist_ok=True)
    if on and not enabled():
        os.remove(OFF_FLAG)
    elif not on:
        open(OFF_FLAG, "w").close()


def tablet_mode():
    """True / False from the tablet-mode switch; None when there is none (then rotation is always allowed)."""
    if os.environ.get("AUTOROTATE_ALWAYS"):
        return None
    try:
        devices = open("/proc/bus/input/devices").read()
    except OSError:
        return None
    for block in devices.split("\n\n"):
        if not re.search(r'Name=".*Tablet Mode', block):
            continue
        event = re.search(r"event(\d+)", block)
        if not event:
            continue
        try:
            fd = os.open(f"/dev/input/event{event.group(1)}", os.O_RDONLY | os.O_NONBLOCK)
        except OSError:
            return None
        try:
            buf = bytearray(8)
            fcntl.ioctl(fd, (2 << 30) | (len(buf) << 16) | (ord("E") << 8) | 0x1B, buf)    # EVIOCGSW
            return bool(struct.unpack("<Q", bytes(buf))[0] >> 1 & 1)                       # SW_TABLET_MODE
        except OSError:
            return None
        finally:
            os.close(fd)
    return None


def real_mode(m):
    """The monitor's actual mode as "WxH@R". Hyprland reports the mode size unrotated, but only a mode the monitor really lists is trusted
    (a made-up size such as 1080x1920 would leave the screen in a bogus mode for good); otherwise the preferred mode is used."""
    sizes = {x.split("@")[0] for x in m.get("availableModes", [])}
    for w, h in ((m["width"], m["height"]), (m["height"], m["width"])):
        if f"{w}x{h}" in sizes:
            return f"{w}x{h}@{m['refreshRate']:.3f}"
    return "preferred"


class Hyprland:
    def __init__(self):
        # Hyprland with a Lua config answers "unknown request" to the old `keyword` command
        self.lua = "unknown request" in run("hyprctl", "keyword", "monitor", "")

    def apply(self, t):
        for m in json.loads(run("hyprctl", "monitors", "-j") or "[]"):
            mode, pos = real_mode(m), f"{m['x']}x{m['y']}"
            if self.lua:
                run("hyprctl", "eval", f'hl.monitor({{output="{m["name"]}", mode="{mode}", position="{pos}", scale={m["scale"]}, transform={t}}})')
            else:
                run("hyprctl", "keyword", "monitor", f"{m['name']},{mode},{pos},{m['scale']},transform,{t}")
        devices = json.loads(run("hyprctl", "devices", "-j") or "{}")
        for dev in devices.get("touch", []) + devices.get("tablets", []):
            name = dev.get("name")
            if not name or "pad" in name.lower():            # the pen's button pad has no coordinates to rotate
                continue
            if self.lua:
                run("hyprctl", "eval", f'hl.device({{name="{name}", transform={t}}})')
            else:
                run("hyprctl", "keyword", f"device[{name}]:transform", str(t))


class DirectAccel:
    """Reads the accelerometer straight from sysfs and works out the orientation itself, much sooner than iio-sensor-proxy, which waits for
    the device to hold still first. Light smoothing plus a small hysteresis and two matching samples keep it from flickering."""
    CENTRE = {0: 0, 1: 90, 2: 180, 3: -90}                    # angle of gravity seen in the screen plane per orientation (see TRANSFORM)

    def __init__(self):
        self.dir = None if os.environ.get("AUTOROTATE_USE_PROXY") else next(     # AUTOROTATE_USE_PROXY=1: always use iio-sensor-proxy
            (d for d in sorted(glob.glob(os.environ.get("AUTOROTATE_IIO_GLOB", "/sys/bus/iio/devices/iio:device*")))
             if all(os.path.exists(f"{d}/in_accel_{a}_raw") for a in "xyz")), None)
        if not self.dir:
            return
        try:
            self.scale = float(open(f"{self.dir}/in_accel_scale").read())
        except (OSError, ValueError):
            self.scale = 1.0
        self.matrix = [1, 0, 0, 0, 1, 0, 0, 0, 1]             # how the sensor is mounted (udev ACCEL_MOUNT_MATRIX), identity when unset
        m = re.search(r"ACCEL_MOUNT_MATRIX=(.*)", run("udevadm", "info", "-q", "property", "-p", self.dir.replace("/sys", "", 1)))
        if m:
            try:
                vals = [float(v) for v in re.split(r"[;,]", m.group(1)) if v.strip()]
                if len(vals) == 9:
                    self.matrix = vals
            except ValueError:
                pass
        self.vec, self.sector, self.cand, self.cand_n = None, None, None, 0

    def read(self):
        try:
            raw = [int(open(f"{self.dir}/in_accel_{a}_raw").read()) * self.scale for a in "xyz"]
        except (OSError, ValueError):
            return None
        mx = self.matrix
        return [sum(mx[r * 3 + c] * raw[c] for c in range(3)) for r in range(3)]

    def poll(self):
        """The current orientation 0..3 (see TRANSFORM), or None while unknown."""
        v = self.read()
        if v is None:
            return self.sector
        self.vec = v if self.vec is None else [0.5 * a + 0.5 * b for a, b in zip(self.vec, v)]
        x, y, z = self.vec
        g = math.sqrt(x * x + y * y + z * z)
        if g < 1.0 or math.hypot(x, y) / g < 0.35:           # in free fall, or lying flat: gravity says nothing about the orientation
            return self.sector
        angle = math.degrees(math.atan2(x, -y))
        near = round(angle / 90) % 4
        if self.sector is None:
            self.sector = near
        elif near != self.sector and abs((angle - self.CENTRE[self.sector] + 180) % 360 - 180) > 55:   # 45 degrees + 10 hysteresis
            self.cand_n = self.cand_n + 1 if self.cand == near else 1
            self.cand = near
            if self.cand_n >= 2:                              # two matching samples in a row
                self.sector, self.cand_n = near, 0
        else:
            self.cand_n = 0
        return self.sector


class SensorProxy:
    """Fallback: the orientation reported by iio-sensor-proxy (monitor-sensor), for hardware that cannot be read directly."""

    def __init__(self):
        self.orientation, self.no_sensor = None, False
        self.proc = subprocess.Popen(["stdbuf", "-oL", "monitor-sensor", "--accel"], stdout=subprocess.PIPE, text=True)
        atexit.register(self.proc.terminate)                  # no orphaned monitor-sensor when the daemon is stopped
        threading.Thread(target=self._read, daemon=True).start()

    def _read(self):
        for line in self.proc.stdout:
            if "No accelerometer" in line:
                break
            m = re.search(r"orientation(?: changed)?: ([a-z-]+)", line)
            if m and m.group(1) in TRANSFORM:
                self.orientation = TRANSFORM[m.group(1)]
        self.no_sensor = True

    def poll(self):
        return self.orientation


def daemon():
    if not os.path.exists(OPT_IN):
        return 0                                              # not switched on on this computer
    if not shutil.which("hyprctl") or not hyprland_instance(wait=float(os.environ.get("AUTOROTATE_WAIT", 0))):
        print("autorotate: Hyprland is not running", file=sys.stderr)
        return 0                                              # not an error: e.g. a service enabled for every session
    hypr = Hyprland()
    os.makedirs(STATE, exist_ok=True)
    lockfile = open(os.path.join(STATE, "pid"), "w")
    try:
        fcntl.flock(lockfile, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        return 0                                              # already running
    lockfile.write(str(os.getpid())); lockfile.flush()
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    source = DirectAccel()
    if not source.dir:
        if not shutil.which("monitor-sensor"):
            print("autorotate: iio-sensor-proxy is not installed", file=sys.stderr)
            return 1
        source = SensorProxy()
    applied = None
    while not getattr(source, "no_sensor", False):
        # State-driven, so folding into tablet mode or switching rotation back on rotates at once, not at the next sensor event:
        # off = the screen stays as it is; laptop mode = upright; tablet / tent mode = follow the sensor.
        tablet, delay = tablet_mode(), 0.3
        if enabled():
            if tablet is False:
                want = 0
            else:
                want = source.poll()
                delay = 0.05 if isinstance(source, DirectAccel) else 0.15      # sample fast only while rotation can happen
            if want is not None and want != applied and not (applied is None and want == 0):
                hypr.apply(want)
                applied = want
            elif applied is None and want is not None:
                applied = want
        time.sleep(delay)
    return 0


def main(argv):
    cmd = argv[1] if len(argv) > 1 else "run"
    if cmd == "is-yoga":                                      # for the installers
        return 0 if is_yoga() else 1
    if cmd in ("enable", "disable"):
        set_opt_in(cmd == "enable")
        print("auto-rotate " + cmd + "d")
        return 0
    if cmd == "run":
        return daemon()
    if cmd in ("on", "off"):
        set_enabled(cmd == "on")
    elif cmd == "toggle":
        set_enabled(not enabled())
    elif cmd != "status":
        print(__doc__)
        return 0 if cmd in ("-h", "--help", "help") else 2
    print("on" if enabled() else "off")
    return 0 if enabled() else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
