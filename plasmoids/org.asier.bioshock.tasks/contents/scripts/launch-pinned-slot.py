#!/usr/bin/env python3
"""Bioshock Fixed-Slot Launcher (GNOME-style Win+N + Win+Shift+N).

  - Meta+1..9 (`launch-pinned-slot.py N`):
      Focus/unminimize/switch-desktop to the app pinned in fixed slot N if already
      open (and cycle between its windows if already focused); launch it if closed.
  - Meta+Shift+1..9 (`launch-pinned-slot.py --new-window N`):
      Always open a brand-new window of the app pinned in fixed slot N.

Dynamically reads the user's current ordered pinned/fixed apps from:
  1. ~/.local/state/bioshock/pinned-slots.json (live-synced by org.asier.bioshock.tasks)
  2. ~/.config/plasma-org.kde.plasma.desktop-appletsrc (active taskbar launchers=)
     — whichever of (1) or (2) was updated more recently wins!
  3. ~/bioshock/bioshock.local.conf or ~/bioshock/bioshock.conf (BOTTOM_BAR_FAVORITES)

Usage:
  launch-pinned-slot.py <1-9>                Focus/cycle if open, else launch fixed slot N
  launch-pinned-slot.py --new-window <1-9>   Always launch a new window of fixed slot N
  launch-pinned-slot.py --dry-run <1-9>      Print resolved .desktop & Exec argv without launching
  launch-pinned-slot.py --list               List all currently resolved fixed slots
  launch-pinned-slot.py --sync [url ...]     Write live pinned slot list to state file
"""

import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import urllib.parse

HOME = os.path.expanduser("~")
XDG_CONFIG_HOME = os.environ.get("XDG_CONFIG_HOME") or os.path.join(HOME, ".config")
XDG_DATA_HOME = os.environ.get("XDG_DATA_HOME") or os.path.join(HOME, ".local", "share")
XDG_STATE_HOME = os.environ.get("XDG_STATE_HOME") or os.path.join(HOME, ".local", "state")
XDG_RUNTIME_DIR = os.environ.get("XDG_RUNTIME_DIR") or "/tmp"

STATE_DIR = os.path.join(XDG_STATE_HOME, "bioshock")
STATE_FILE = os.path.join(STATE_DIR, "pinned-slots.json")
APPLETS_RC = os.path.join(XDG_CONFIG_HOME, "plasma-org.kde.plasma.desktop-appletsrc")

NEW_WINDOW_ACTION_IDS = {
    "newwindow",
    "newemptywindow",
    "opennewwindow",
    "windownew",
}

FORCE_NEW_WINDOW_FLAGS = {
    "dolphin": ("--new-window",),
    "kate": ("-n",),
    "nautilus": ("--new-window",),
}

GENERIC_WRAPPER_BINS = {
    "flatpak", "env", "sh", "bash", "dash", "zsh", "python", "python3", "gio", "xdg-open"
}

DESKTOP_FIELD_CODES = {
    "%f", "%F", "%u", "%U", "%d", "%D", "%n", "%N", "%i", "%c", "%k", "%v", "%m"
}


def sync_slots(urls):
    cleaned = [u.strip() for u in urls if u and u.strip()]
    os.makedirs(STATE_DIR, exist_ok=True)
    fd, tmp_path = tempfile.mkstemp(prefix=".pinned-slots-", suffix=".json", dir=STATE_DIR)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump({"launchers": cleaned}, f, indent=2)
            f.write("\n")
        os.chmod(tmp_path, 0o600)
        os.replace(tmp_path, STATE_FILE)
    except Exception:
        try:
            os.remove(tmp_path)
        except OSError:
            pass
        raise


def read_slots_from_state():
    if not os.path.isfile(STATE_FILE):
        return None, 0.0
    try:
        mtime = os.path.getmtime(STATE_FILE)
        with open(STATE_FILE, "r", encoding="utf-8") as f:
            data = json.load(f)
        launchers = data.get("launchers", [])
        if isinstance(launchers, list):
            return [str(x).strip() for x in launchers if str(x).strip()], mtime
    except (OSError, ValueError, TypeError):
        pass
    return None, 0.0


def parse_kconfig_sections(path):
    sections = {}
    cur = None
    if not os.path.isfile(path):
        return sections
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            for line in f:
                s = line.strip()
                if not s or s.startswith("#") or s.startswith(";"):
                    continue
                if s.startswith("[") and s.endswith("]"):
                    cur = s
                    sections.setdefault(cur, {})
                elif cur is not None and "=" in s:
                    k, v = s.split("=", 1)
                    sections[cur][k.strip()] = v.strip()
    except OSError:
        return {}
    return sections


def read_slots_from_appletsrc():
    if not os.path.isfile(APPLETS_RC):
        return None, 0.0
    mtime = os.path.getmtime(APPLETS_RC)
    secs = parse_kconfig_sections(APPLETS_RC)

    preferred_plugins = (
        "org.asier.bioshock.tasks",
        "org.kde.plasma.taskmanager",
        "org.kde.plasma.icontasks",
    )
    candidates = []
    for header, kv in secs.items():
        m = re.fullmatch(r"\[Containments\]\[(\d+)\]\[Applets\]\[(\d+)\]", header)
        if not m:
            continue
        plugin = kv.get("plugin", "")
        if plugin not in preferred_plugins:
            continue
        cid, aid = int(m.group(1)), int(m.group(2))
        gen_hdr = f"[Containments][{cid}][Applets][{aid}][Configuration][General]"
        raw = secs.get(gen_hdr, {}).get("launchers", "")
        if raw:
            rank = preferred_plugins.index(plugin)
            items = [x.strip() for x in raw.split(",") if x.strip()]
            if items:
                candidates.append((rank, cid, aid, items))

    if candidates:
        candidates.sort(key=lambda t: (t[0], t[1], t[2]))
        return candidates[0][3], mtime
    return None, mtime


def read_slots_from_bioshock_conf():
    for fname in ("bioshock.local.conf", "bioshock.conf"):
        p = os.path.join(HOME, "bioshock", fname)
        if not os.path.isfile(p):
            continue
        try:
            with open(p, "r", encoding="utf-8", errors="replace") as f:
                for line in f:
                    m = re.search(r'BOTTOM_BAR_FAVORITES[:=]+"?([^"}\n]+)', line)
                    if m:
                        items = [x.strip() for x in m.group(1).split(",") if x.strip()]
                        if items:
                            return items
        except OSError:
            pass
    return []


def get_pinned_slots():
    state_slots, state_mtime = read_slots_from_state()
    rc_slots, rc_mtime = read_slots_from_appletsrc()

    if state_slots and rc_slots:
        return state_slots if state_mtime >= rc_mtime else rc_slots
    if state_slots:
        return state_slots
    if rc_slots:
        return rc_slots
    return read_slots_from_bioshock_conf()


def xdg_app_dirs():
    dirs = [os.path.join(XDG_DATA_HOME, "applications")]
    xdg_data_dirs = os.environ.get("XDG_DATA_DIRS") or (
        f"{HOME}/.local/share/flatpak/exports/share:"
        "/var/lib/flatpak/exports/share:/usr/local/share:/usr/share"
    )
    for d in xdg_data_dirs.split(":"):
        d = d.strip()
        if d:
            app_dir = os.path.join(d, "applications")
            if app_dir not in dirs:
                dirs.append(app_dir)
    for extra in (
        os.path.join(HOME, ".local/share/flatpak/exports/share/applications"),
        "/var/lib/flatpak/exports/share/applications",
        "/usr/local/share/applications",
        "/usr/share/applications",
    ):
        if extra not in dirs:
            dirs.append(extra)
    return [d for d in dirs if os.path.isdir(d)]


def resolve_preferred_url(url):
    if url == "preferred://browser":
        try:
            out = subprocess.check_output(
                ["xdg-settings", "get", "default-web-browser"],
                text=True,
                stderr=subprocess.DEVNULL,
            ).strip()
            if out:
                return out
        except Exception:
            pass
        return "org.mozilla.firefox.desktop"
    if url == "preferred://filemanager":
        return "org.kde.dolphin.desktop"
    if url == "preferred://terminal":
        return "org.kde.konsole.desktop"
    return url


def find_desktop_file(launcher_url):
    raw = launcher_url.strip()
    if "?" in raw:
        raw = raw.split("?", 1)[0]
    if raw.startswith("preferred://"):
        raw = resolve_preferred_url(raw)
    if raw.startswith("applications:"):
        raw = raw[len("applications:"):]
    elif raw.startswith("file://"):
        raw = urllib.parse.unquote(raw[7:])

    raw = raw.strip()
    if not raw:
        return None
    if os.path.isfile(raw):
        return raw

    candidates = [raw]
    if not raw.endswith(".desktop"):
        candidates.append(raw + ".desktop")

    app_dirs = xdg_app_dirs()
    for base in app_dirs:
        for cand in candidates:
            direct = os.path.join(base, cand)
            if os.path.isfile(direct):
                return direct

    target_names = {os.path.basename(c) for c in candidates}
    for base in app_dirs:
        for root_dir, _, files in os.walk(base):
            for name in files:
                if name in target_names:
                    return os.path.join(root_dir, name)
    return None


def parse_desktop_file(path):
    sections = {}
    cur = None
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            s = line.strip()
            if not s or s.startswith("#"):
                continue
            if s.startswith("[") and s.endswith("]"):
                cur = s[1:-1]
                sections.setdefault(cur, {})
            elif cur is not None and "=" in s:
                k, v = s.split("=", 1)
                sections[cur].setdefault(k.strip(), v.strip())
    return sections


def expand_exec_line(exec_line, app_name="", icon="", desktop_path=""):
    placeholder = "\x00BIOSHOCK_PCT\x00"
    tokens = shlex.split(exec_line.replace("%%", placeholder))
    argv = []
    for tok in tokens:
        if tok in DESKTOP_FIELD_CODES:
            if tok == "%c" and app_name:
                argv.append(app_name)
            elif tok == "%k" and desktop_path:
                argv.append(desktop_path)
            elif tok == "%i" and icon:
                argv.extend(["--icon", icon])
            continue
        cleaned = re.sub(r"%[fFuUdDnNickvm]", "", tok).replace(placeholder, "%")
        if cleaned:
            argv.append(cleaned)
    return argv


def inspect_desktop_app(desktop_path, prefer_new_window=True):
    secs = parse_desktop_file(desktop_path)
    entry = secs.get("Desktop Entry", {})
    app_name = entry.get("Name", os.path.basename(desktop_path))
    icon = entry.get("Icon", "")
    work_dir = entry.get("Path", "")
    wm_class = entry.get("StartupWMClass", "").strip().lower()
    is_terminal = entry.get("Terminal", "false").lower() == "true"

    desktop_id = os.path.basename(desktop_path).lower()
    if desktop_id.endswith(".desktop"):
        desktop_id = desktop_id[:-8]

    chosen_exec = ""
    used_action = False
    if prefer_new_window:
        actions_raw = entry.get("Actions", "")
        for act_id in [a.strip() for a in actions_raw.split(";") if a.strip()]:
            norm = re.sub(r"[-_\s]+", "", act_id).lower()
            if norm in NEW_WINDOW_ACTION_IDS:
                act_sec = secs.get(f"Desktop Action {act_id}", {})
                if act_sec.get("Exec"):
                    chosen_exec = act_sec["Exec"]
                    used_action = True
                    break

    if not chosen_exec:
        chosen_exec = entry.get("Exec", "")

    argv = expand_exec_line(chosen_exec, app_name, icon, desktop_path) if chosen_exec else []
    bin_base = os.path.basename(argv[0]).lower() if argv else ""

    if prefer_new_window and argv and not used_action:
        extra_flags = FORCE_NEW_WINDOW_FLAGS.get(bin_base, ())
        for flag in extra_flags:
            if flag not in argv:
                argv.append(flag)

    if is_terminal and argv:
        term = shutil.which("konsole") or shutil.which("xterm")
        if term:
            argv = [term, "-e", *argv]

    match_bin = "" if bin_base in GENERIC_WRAPPER_BINS else bin_base
    return {
        "argv": argv,
        "name": app_name,
        "work_dir": work_dir,
        "desktop_id": desktop_id,
        "wm_class": wm_class,
        "bin_base": match_bin,
    }


def focus_or_cycle_existing_window(app_info):
    """Ask KWin 6 Wayland (via ephemeral RAM tmpfs script + instant D-Bus callback)
    to focus/unminimize/switch-desktop to an existing window of app_info, or cycle
    through its windows if already focused. Returns True if a window was focused."""
    try:
        from gi.repository import Gio, GLib
    except Exception:
        return False

    bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    cb_bus = bus.get_unique_name()
    if not cb_bus:
        return False

    node_xml = """
    <node>
      <interface name="org.asier.bioshock.SlotResult">
        <method name="Done">
          <arg type="s" name="status" direction="in"/>
        </method>
      </interface>
    </node>
    """
    node_info = Gio.DBusNodeInfo.new_for_xml(node_xml)
    result = {"status": None}
    loop = GLib.MainLoop()

    def on_method_call(_conn, _sender, _path, _iface, method_name, params, invocation):
        if method_name == "Done":
            result["status"] = params.unpack()[0]
            invocation.return_value(None)
            loop.quit()

    reg_id = bus.register_object(
        "/Result",
        node_info.interfaces[0],
        on_method_call,
        None,
        None,
    )

    plugin_name = f"bioshock-slot-focus-{os.getpid()}"
    js_code = f"""(function() {{
    var targetId = {json.dumps(app_info["desktop_id"])};
    var targetWm = {json.dumps(app_info["wm_class"])};
    var targetBin = {json.dumps(app_info["bin_base"])};
    var cbBus = {json.dumps(cb_bus)};

    function normDesktop(s) {{
        return String(s || "").toLowerCase().replace(/\\.desktop$/, "");
    }}

    function onCurrentDesktop(w) {{
        if (!w.desktops || w.desktops.length === 0) return true;
        var cur = workspace.currentDesktop;
        for (var d = 0; d < w.desktops.length; d++) {{
            if (w.desktops[d] === cur || (cur && w.desktops[d].id === cur.id)) {{
                return true;
            }}
        }}
        return false;
    }}

    var wins = workspace.windowList();
    var matches = [];
    for (var i = 0; i < wins.length; i++) {{
        var w = wins[i];
        if (!w || !w.normalWindow || w.skipTaskbar) continue;
        var df = normDesktop(w.desktopFileName);
        var rc = String(w.resourceClass || "").toLowerCase();
        var rn = String(w.resourceName || "").toLowerCase();
        var hit = false;
        if (targetId && (df === targetId || rc === targetId)) {{
            hit = true;
        }} else if (targetWm && (rc === targetWm || rn === targetWm || df === targetWm || (df && df.endsWith("." + targetWm)))) {{
            hit = true;
        }} else if (targetBin && (rc === targetBin || rn === targetBin || df === targetBin || (df && df.endsWith("." + targetBin)))) {{
            hit = true;
        }}
        if (hit) matches.push(w);
    }}

    if (matches.length === 0) {{
        callDBus(cbBus, "/Result", "org.asier.bioshock.SlotResult", "Done", "none");
        return;
    }}

    matches.sort(function(a, b) {{
        var sa = String(a.internalId);
        var sb = String(b.internalId);
        return sa < sb ? -1 : (sa > sb ? 1 : 0);
    }});

    var active = workspace.activeWindow;
    var activeIdx = -1;
    for (var j = 0; j < matches.length; j++) {{
        if (matches[j] === active) {{
            activeIdx = j;
            break;
        }}
    }}

    var pick;
    if (activeIdx >= 0) {{
        pick = matches[(activeIdx + 1) % matches.length];
    }} else {{
        pick = matches[0];
        var foundBest = false;
        for (var k = 0; k < matches.length; k++) {{
            if (!matches[k].minimized && onCurrentDesktop(matches[k])) {{
                pick = matches[k];
                foundBest = true;
                break;
            }}
        }}
        if (!foundBest) {{
            for (var u = 0; u < matches.length; u++) {{
                if (!matches[u].minimized) {{
                    pick = matches[u];
                    break;
                }}
            }}
        }}
    }}

    if (pick.desktops && pick.desktops.length > 0 && !onCurrentDesktop(pick)) {{
        workspace.currentDesktop = pick.desktops[0];
    }}
    if (pick.minimized) {{
        pick.minimized = false;
    }}
    workspace.activeWindow = pick;
    callDBus(cbBus, "/Result", "org.asier.bioshock.SlotResult", "Done", "focused");
}})();
"""

    runtime_dir = XDG_RUNTIME_DIR if os.path.isdir(XDG_RUNTIME_DIR) else "/tmp"
    script_path = os.path.join(runtime_dir, f"{plugin_name}.js")
    loaded = False
    try:
        with open(script_path, "w", encoding="utf-8") as f:
            f.write(js_code)

        res = bus.call_sync(
            "org.kde.KWin",
            "/Scripting",
            "org.kde.kwin.Scripting",
            "loadScript",
            GLib.Variant("(ss)", (script_path, plugin_name)),
            GLib.VariantType("(i)"),
            Gio.DBusCallFlags.NONE,
            1000,
            None,
        )
        script_id = res.unpack()[0]
        if script_id < 0:
            return False
        loaded = True

        # Start KWin script asynchronously and pump loop until instant Done() callback
        bus.call(
            "org.kde.KWin",
            f"/Scripting/Script{script_id}",
            "org.kde.kwin.Script",
            "run",
            None,
            None,
            Gio.DBusCallFlags.NONE,
            1000,
            None,
            None,
        )
        timed_out = False

        def on_timeout():
            nonlocal timed_out
            timed_out = True
            loop.quit()
            return False

        timeout_id = GLib.timeout_add(350, on_timeout)
        loop.run()
        if not timed_out:
            GLib.source_remove(timeout_id)
        return result["status"] == "focused"
    except Exception:
        return False
    finally:
        if loaded:
            try:
                bus.call_sync(
                    "org.kde.KWin",
                    "/Scripting",
                    "org.kde.kwin.Scripting",
                    "unloadScript",
                    GLib.Variant("(s)", (plugin_name,)),
                    None,
                    Gio.DBusCallFlags.NONE,
                    1000,
                    None,
                )
            except Exception:
                pass
        try:
            bus.unregister_object(reg_id)
        except Exception:
            pass
        try:
            os.remove(script_path)
        except OSError:
            pass


def main():
    args = sys.argv[1:]
    if not args or args[0] in ("-h", "--help"):
        print(__doc__.strip())
        return 0

    if args[0] == "--sync":
        sync_slots(args[1:])
        return 0

    slots = get_pinned_slots()

    if args[0] == "--list":
        for idx, url in enumerate(slots, start=1):
            df = find_desktop_file(url)
            if df:
                info = inspect_desktop_app(df, prefer_new_window=False)
                info_new = inspect_desktop_app(df, prefer_new_window=True)
                cmd_str = " ".join(shlex.quote(x) for x in info["argv"])
                new_str = " ".join(shlex.quote(x) for x in info_new["argv"])
                extra = f" | new: {new_str}" if new_str != cmd_str else ""
                print(f"Slot {idx}: {info['name']} ({url}) -> {cmd_str}{extra}")
            else:
                print(f"Slot {idx}: [not found] ({url})")
        return 0

    dry_run = False
    new_window = False
    while args and args[0].startswith("--"):
        if args[0] == "--dry-run":
            dry_run = True
            args = args[1:]
        elif args[0] == "--new-window":
            new_window = True
            args = args[1:]
        else:
            sys.stderr.write(f"Unknown option: {args[0]}\n")
            return 1

    if not args:
        return 1

    try:
        slot_num = int(args[0])
    except ValueError:
        sys.stderr.write(f"Invalid slot number: {args[0]}\n")
        return 1

    if slot_num < 1 or slot_num > len(slots):
        return 0

    url = slots[slot_num - 1]
    desktop_path = find_desktop_file(url)
    if not desktop_path:
        sys.stderr.write(f"Bioshock slot {slot_num}: could not resolve {url}\n")
        return 1

    app_info = inspect_desktop_app(desktop_path, prefer_new_window=new_window)
    if not app_info["argv"]:
        sys.stderr.write(f"Bioshock slot {slot_num}: no Exec in {desktop_path}\n")
        return 1

    if dry_run:
        mode = "always new window" if new_window else "focus/cycle if open, else launch"
        print(f"Slot {slot_num} ({mode}): {app_info['name']}")
        print(f"  Desktop: {desktop_path} (id={app_info['desktop_id']}, wm={app_info['wm_class']}, bin={app_info['bin_base']})")
        print(f"  Command: {' '.join(shlex.quote(x) for x in app_info['argv'])}")
        return 0

    # GNOME-style Win+N: focus/cycle existing window first; launch only if closed
    if not new_window:
        if focus_or_cycle_existing_window(app_info):
            return 0

    if app_info["work_dir"] and os.path.isdir(app_info["work_dir"]):
        try:
            os.chdir(app_info["work_dir"])
        except OSError:
            pass

    os.execvp(app_info["argv"][0], app_info["argv"])
    return 0


if __name__ == "__main__":
    sys.exit(main())
