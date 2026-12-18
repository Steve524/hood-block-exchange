"""Block Exchange dev helper. Run from the repo root. Works on any Windows machine with HOOD.

  python tools/dev.py deploy        copy block_exchange/ into the game's mods folder
  python tools/dev.py log           show mods_log.txt and the end of godot.log
  python tools/dev.py unit [name]   run the headless unit tests, or only tests/test_<name>.gd
                                    (needs Godot 4.7: set GODOT=<path to godot exe>)
  python tools/dev.py test [--shots N] [--every S] [--visible]
        deploy + approve, start a no-save solo world in an off-screen window,
        screenshot it into test_output/, print the logs, close the game

Paths are found, not hard-coded:
  game     HOOD_GAME_DIR, else the Steam library that has app 5165390
  userdata %APPDATA%/Godot/app_userdata/HOOD

Only one game can run at a time. `test` holds a lock file in the userdata folder,
so parallel runs wait their turn instead of fighting over the game.
"""
import hashlib, json, os, re, shutil, subprocess, sys, time, pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
MOD_DIR = pathlib.Path(os.environ.get("BLOCKX_MOD_DIR") or ROOT / "block_exchange")  # override to test a scratch copy
OUT = ROOT / "test_output"
USERDATA = pathlib.Path(os.environ.get("APPDATA", "")) / "Godot" / "app_userdata" / "HOOD"
GAME_MODS = USERDATA / "mods"
MODS_CFG = USERDATA / "mods.cfg"
SETTINGS = USERDATA / "settings.cfg"
SETTINGS_BAK = USERDATA / "settings.cfg.devtest-backup"
MODS_LOG = USERDATA / "mods_log.txt"
GODOT_LOG = USERDATA / "logs" / "godot.log"
LOCK = USERDATA / "devtest.lock"
SKIP = shutil.ignore_patterns("*.md", ".git*", "__pycache__", "*.tmp", "*.import")
WIN_W, WIN_H = 1280, 720
APP_ID = "5165390"


def steam_dirs():
    dirs = []
    try:
        import winreg
        for hive, key in ((winreg.HKEY_CURRENT_USER, r"Software\Valve\Steam"),
                          (winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\WOW6432Node\Valve\Steam")):
            try:
                with winreg.OpenKey(hive, key) as k:
                    for name in ("SteamPath", "InstallPath"):
                        try:
                            dirs.append(pathlib.Path(winreg.QueryValueEx(k, name)[0]))
                        except OSError:
                            pass
            except OSError:
                pass
    except ImportError:
        pass
    return dirs


def game_exe():
    if os.environ.get("HOOD_GAME_DIR"):
        exe = pathlib.Path(os.environ["HOOD_GAME_DIR"]) / "HOOD.exe"
        if exe.exists():
            return exe
        sys.exit(f"HOOD_GAME_DIR is set but {exe} does not exist")
    for steam in steam_dirs():
        vdf = steam / "steamapps" / "libraryfolders.vdf"
        if not vdf.exists():
            continue
        text = vdf.read_text(encoding="utf-8", errors="replace")
        for m in re.finditer(r'"path"\s+"([^"]+)"(.*?)(?="path"|\Z)', text, re.S):
            if f'"{APP_ID}"' in m.group(2):
                exe = pathlib.Path(m.group(1).replace("\\\\", "\\")) / "steamapps" / "common" / "HOOD" / "HOOD.exe"
                if exe.exists():
                    return exe
    sys.exit("could not find HOOD.exe; set HOOD_GAME_DIR to the folder that has it")


def mod_id():
    return json.loads((MOD_DIR / "mod.json").read_text(encoding="utf-8"))["id"]


def mod_sha(folder):
    """The SHA-256 the game keeps a player's consent under (HoodModGuard.scan_dir)."""
    h = hashlib.sha256()
    for rel in sorted(p.relative_to(folder).as_posix() for p in folder.rglob("*") if p.is_file()):
        h.update(rel.encode())
        h.update((folder / rel).read_bytes())
    return h.hexdigest()


def deploy():
    GAME_MODS.mkdir(parents=True, exist_ok=True)
    dest = GAME_MODS / mod_id()
    # Publishing writes workshop_id into the deployed manifest only: keep it.
    kept = None
    if (dest / "mod.json").exists():
        kept = json.loads((dest / "mod.json").read_text(encoding="utf-8")).get("workshop_id")
    if dest.exists():
        shutil.rmtree(dest)
    shutil.copytree(MOD_DIR, dest, ignore=SKIP)
    manifest = json.loads((dest / "mod.json").read_text(encoding="utf-8"))
    if kept and not manifest.get("workshop_id"):
        manifest["workshop_id"] = kept
        (dest / "mod.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
        print(f"kept workshop_id {kept}; copy it into block_exchange/mod.json and commit it")
    print(f"deployed -> {dest}")
    return dest


def read(path):
    return path.read_text(encoding="utf-8", errors="replace") if path.exists() else ""


def log():
    for f, tail in ((MODS_LOG, None), (GODOT_LOG, 60)):
        print(f"===== {f.name}")
        lines = read(f).splitlines()
        print("\n".join(lines[-tail:] if tail else lines))


def cfg_set(path, section, key, value):
    """Sets one key in a Godot ConfigFile as text, leaving the rest alone."""
    lines = read(path).splitlines()
    head, start = f"[{section}]", None
    for n, line in enumerate(lines):
        if line.strip() == head:
            start = n
            break
    if start is None:
        lines += ["", head, "", f"{key}={value}"] if lines else [head, "", f"{key}={value}"]
    else:
        end = next((n for n in range(start + 1, len(lines)) if lines[n].startswith("[")), len(lines))
        for n in range(start + 1, end):
            if lines[n].split("=", 1)[0] == key:
                lines[n] = f"{key}={value}"
                break
        else:
            at = end
            while at > start + 1 and lines[at - 1].strip() == "":
                at -= 1
            lines.insert(at, f"{key}={value}")
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def approve(dest):
    i = dest.name
    cfg_set(MODS_CFG, "mods", i, "true")
    cfg_set(MODS_CFG, "consent", i, f'"{mod_sha(dest)}"')
    print(f"approved {i}")


def unit(names=()):
    godot = os.environ.get("GODOT") or shutil.which("godot")
    if not godot:
        sys.exit("set GODOT to a Godot 4.7 executable (the _console.exe on Windows)")
    r = subprocess.run([godot, "--headless", "--path", str(ROOT), "-s", "res://tests/run.gd", "--", *names],
                       capture_output=True, text=True, encoding="utf-8", errors="replace")
    out = r.stdout + r.stderr
    print(out)
    # A runtime script error inside a test doesn't fail it by itself: catch it here.
    if re.search(r"SCRIPT ERROR|Parse Error|Compile Error", out):
        print("FAILED: script errors in the test run (see above)")
        sys.exit(1)
    sys.exit(r.returncode)


def wait_for(check, seconds, step=0.5):
    end = time.time() + seconds
    while time.time() < end:
        v = check()
        if v:
            return v
        time.sleep(step)
    return None


def game_running():
    out = subprocess.run(["tasklist", "/FI", "IMAGENAME eq HOOD.exe", "/NH"], capture_output=True, text=True).stdout
    return "HOOD.exe" in out


def take_lock():
    USERDATA.mkdir(parents=True, exist_ok=True)
    end = time.time() + 1800
    while True:
        try:
            fd = os.open(LOCK, os.O_CREAT | os.O_EXCL | os.O_WRONLY)
            os.write(fd, str(os.getpid()).encode())
            os.close(fd)
            return
        except FileExistsError:
            if time.time() - LOCK.stat().st_mtime > 900:  # stale: a crashed run
                LOCK.unlink(missing_ok=True)
                continue
            if time.time() > end:
                sys.exit("waited 30 minutes for another test run to finish")
            print("another test run holds the game, waiting...")
            time.sleep(10)


def restore_settings():
    if SETTINGS_BAK.exists():
        shutil.copy2(SETTINGS_BAK, SETTINGS)
        SETTINGS_BAK.unlink()


def force_windowed():
    """The player's saved fullscreen beats --windowed, so it is off for this run."""
    restore_settings()
    if SETTINGS.exists():
        shutil.copy2(SETTINGS, SETTINGS_BAK)
        SETTINGS.write_text(re.sub(r"(?m)^fullscreen=true$", "fullscreen=false", read(SETTINGS)), encoding="utf-8")


def test(args):
    import wincap
    shots, every, visible = 4, 1.5, False
    it = iter(args)
    for a in it:
        if a == "--shots": shots = int(next(it))
        elif a == "--every": every = float(next(it))
        elif a == "--visible": visible = True
    exe = game_exe()
    take_lock()
    proc = None
    try:
        if game_running():
            sys.exit("HOOD is already running. Close it first.")
        approve(deploy())
        OUT.mkdir(exist_ok=True)
        for old in OUT.glob("shot_*.png"):
            old.unlink()
        for f in (MODS_LOG, GODOT_LOG):
            f.unlink(missing_ok=True)
        force_windowed()
        cmd = [str(exe), "--no-workshop", "--no-intro", "--solo", "--no-save", "--resolution", f"{WIN_W}x{WIN_H}"]
        si = subprocess.STARTUPINFO()
        si.dwFlags, si.wShowWindow = subprocess.STARTF_USESHOWWINDOW, 4  # SW_SHOWNOACTIVATE
        proc = subprocess.Popen(cmd, cwd=exe.parent, startupinfo=si, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        hwnd = wait_for(lambda: wincap.find_window(proc.pid), 60)
        if not hwnd:
            sys.exit("the game window never appeared")
        if not visible:
            wincap.move(hwnd, -WIN_W - 4000, 0)  # off every screen; still renders
        print("game started, loading a solo world...")
        wait_for(lambda: "[Mods]" in read(GODOT_LOG), 60)
        time.sleep(2)
        restore_settings()
        done = wait_for(lambda: "in play" in read(GODOT_LOG) or proc.poll() is not None, 180)
        if not done or proc.poll() is not None:
            print("the world did not finish loading" if not done else "the game exited early")
        else:
            for n in range(shots):
                path = OUT / f"shot_{n + 1}.png"
                wincap.screenshot(hwnd, path)
                print(f"screenshot {path}")
                time.sleep(every)
    finally:
        if proc and proc.poll() is None:
            proc.kill()
            proc.wait(15)
        restore_settings()
        LOCK.unlink(missing_ok=True)
    print("\n===== mods_log.txt")
    print(read(MODS_LOG).strip())
    errors = [l for l in read(GODOT_LOG).splitlines() if re.search(r"ERROR|SCRIPT|WARNING", l)]
    print("\n===== godot.log errors and warnings")
    print("\n".join(errors) if errors else "(none)")


if __name__ == "__main__":
    sys.path.insert(0, str(pathlib.Path(__file__).parent))
    a = sys.argv[1:]
    cmd = a[0] if a else ""
    if cmd == "deploy": deploy(); print("Restart HOOD to pick up changes.")
    elif cmd == "log": log()
    elif cmd == "unit": unit(a[1:])
    elif cmd == "test": test(a[1:])
    else: print(__doc__)
