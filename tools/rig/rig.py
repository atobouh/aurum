#!/usr/bin/env python3
"""Headless Minecraft test rig for Aurum: keeps one game client running and drives it through the dev-only
file bridge (debug/LightingTestBridge.java), so shaders can be edited and re-shot without restarting.

  rig.py world            generate the disposable test world (once)
  rig.py start            start the client in the background and wait until the world is loaded
  rig.py cmd "<command>"  any game command, or aurumdev shots/status/timers/shaders/reload
  rig.py shaders          copy edited resources and recompile them in the running client
  rig.py scene NAME...    render named scenes from scenes.json into --out (default: shots/)
  rig.py set k=v ...      change config values and reload them
  rig.py stop
"""
import json, os, shutil, subprocess, sys, time, uuid

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
RUN = os.path.join(ROOT, "run")
BRIDGE = os.path.join(RUN, "debug", "aurum-test-bridge")
LEVEL = "Aurum Lighting Audit"
SCENES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "scenes.json")
SEED = "aurum-gold"


def send(command, timeout=120):
    os.makedirs(BRIDGE, exist_ok=True)
    rid = uuid.uuid4().hex
    tmp = os.path.join(BRIDGE, "request.tmp")
    with open(tmp, "w") as f:
        json.dump({"id": rid, "command": command}, f)
    os.replace(tmp, os.path.join(BRIDGE, "request.json"))
    end = time.time() + timeout
    while time.time() < end:
        try:
            with open(os.path.join(BRIDGE, "response.json")) as f:
                r = json.load(f)
            if r.get("id") == rid:
                if r.get("error"):
                    raise RuntimeError(command + ": " + r["error"])
                return r.get("result")
        except (FileNotFoundError, json.JSONDecodeError):
            pass
        time.sleep(0.1)
    raise TimeoutError(command)


def config_path():
    return os.path.join(RUN, "config", "aurum.json")


def set_config(pairs):
    with open(config_path()) as f:
        c = json.load(f)
    for kv in pairs:
        k, v = kv.split("=", 1)
        try:
            c[k] = json.loads(v)
        except json.JSONDecodeError:
            c[k] = v
    with open(config_path(), "w") as f:
        json.dump(c, f, indent=2)


def gradle(*tasks):
    subprocess.run(["./gradlew", "--offline", "-q", *tasks], cwd=ROOT, check=True,
                   stdout=subprocess.DEVNULL)


def world():
    """A dedicated server generates the world once; it is then moved into the client's saves."""
    target = os.path.join(RUN, "saves", LEVEL)
    if os.path.exists(target):
        print("world exists")
        return
    os.makedirs(os.path.join(RUN, "saves"), exist_ok=True)
    with open(os.path.join(RUN, "eula.txt"), "w") as f:
        f.write("eula=true\n")
    with open(os.path.join(RUN, "server.properties"), "w") as f:
        f.write(f"level-name={LEVEL}\nlevel-seed={SEED}\ngamemode=spectator\nonline-mode=false\n"
                "spawn-protection=0\nview-distance=12\n")
    log = open(os.path.join(RUN, "server-gen.log"), "w")
    p = subprocess.Popen(["./gradlew", "--no-daemon", "runServer"], cwd=ROOT, stdin=subprocess.PIPE,
                         stdout=log, stderr=log, text=True)
    for _ in range(600):
        time.sleep(1)
        with open(log.name) as f:
            if "Done (" in f.read():
                break
        if p.poll() is not None:
            sys.exit("server failed; see run/server-gen.log")
    p.stdin.write("stop\n")
    p.stdin.flush()
    p.wait(timeout=300)
    shutil.move(os.path.join(RUN, LEVEL), target)
    print("world generated")


def start():
    opts = os.path.join(RUN, "options.txt")
    if not os.path.exists(opts):
        with open(opts, "w") as f:
            f.write("version:3465\nrenderDistance:11\nsimulationDistance:5\nmaxFps:260\nenableVsync:false\n"
                    "pauseOnLostFocus:false\nonboardAccessibility:false\ntutorialStep:none\nautoJump:false\n"
                    "narrator:0\nsoundCategory_master:0.0\nguiScale:2\nfov:0.0\ngamma:0.5\n")
    env = dict(os.environ, DISPLAY=":99")
    if subprocess.run(["pgrep", "-f", "Xvfb :99"], stdout=subprocess.DEVNULL).returncode:
        subprocess.Popen(["Xvfb", ":99", "-screen", "0", "1280x720x24"], start_new_session=True,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        time.sleep(2)
    shutil.rmtree(BRIDGE, ignore_errors=True)
    log = open(os.path.join(RUN, "client.log"), "w")
    subprocess.Popen(["./gradlew", "--no-daemon", "runClient",
                      f"--args=--quickPlaySingleplayer \"{LEVEL}\" --width 1280 --height 720"],
                     cwd=ROOT, env=env, stdout=log, stderr=log, start_new_session=True)
    for _ in range(400):
        try:
            send("aurumdev status", timeout=3)
            print("client ready")
            return
        except (TimeoutError, RuntimeError):
            with open(log.name) as f:
                text = f.read()
            if "BUILD FAILED" in text or "crash-reports" in text:
                sys.exit("client failed; see run/client.log")
    sys.exit("client did not become ready")


def settle(extra=2.0, limit=240):
    """Waits until the chunks around the camera are built, then lets TAA and caches converge."""
    time.sleep(1.0)
    end = time.time() + limit
    good = 0
    while time.time() < end and good < 4:
        good = good + 1 if json.loads(send("aurumdev status"))["complete"] else 0
        time.sleep(0.5)
    time.sleep(extra)


def scene(names, out):
    with open(SCENES) as f:
        scenes = json.load(f)
    os.makedirs(out, exist_ok=True)
    send("hud hidden")
    send("gamemode spectator")
    send("gamerule doDaylightCycle false")  # long settles must not move the sun
    if os.environ.get("WARM"):
        # First visit builds (and caches) every area, so no shot is taken over half-loaded terrain.
        for name in names:
            send("tp @s " + scenes[name]["pose"])
            settle(1.0)
    for name in names:
        s = scenes[name]
        send("weather " + s.get("weather", "clear"))
        send(f"time set {s.get('time', 6000)}")
        send("tp @s " + s["pose"])
        settle(s.get("settle", 3.0))
        send("aurumdev shot " + name)
        shutil.move(os.path.join(RUN, "screenshots", name + ".png"), os.path.join(out, name + ".png"))
        print(name)


def main():
    a = sys.argv[1:]
    if not a:
        sys.exit(__doc__)
    verb, rest = a[0], a[1:]
    if verb == "world":
        world()
    elif verb == "start":
        start()
    elif verb == "cmd":
        for c in rest:
            print(send(c))
    elif verb == "shaders":
        gradle("processResources")
        print(send("aurumdev shaders", timeout=300))
    elif verb == "scene":
        out = "shots"
        if "--out" in rest:
            i = rest.index("--out")
            out = rest[i + 1]
            rest = rest[:i] + rest[i + 2:]
        scene(rest, out)
    elif verb == "set":
        set_config(rest)
        send("aurumdev reload")
    elif verb == "stop":
        try:
            send("stop client", timeout=20)
        except TimeoutError:
            subprocess.run(["pkill", "-f", "KnotClient"])
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
