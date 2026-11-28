#!/usr/bin/env python3
"""模拟器走查小工具（真机同样适用，只要 hdc 能连上）。

必须用环境变量 EMU 指定目标，不设默认值——这台机器上多台模拟器常被不同会话同时占用，
宁可报错也不要误点到别人的模拟器上去。

用法：
  EMU=127.0.0.1:5563 python3 scripts/emu.py shot home          # 截图到 /tmp/cozy-emu/<name>.jpeg
  EMU=... python3 scripts/emu.py dump [关键词]                   # 打印界面上的文字与 bounds（物理 px）
  EMU=... python3 scripts/emu.py tap "同意并继续"                # 按文字定位并点击
  EMU=... python3 scripts/emu.py click 607 998                  # 按物理像素点击
  EMU=... python3 scripts/emu.py log [标签] [行数]               # hilog -x | grep 标签
  EMU=... python3 scripts/emu.py start | stop                   # 启动 / 强停本应用
"""
import json, os, subprocess, sys

HDC = "/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains/hdc"
T = os.environ.get("EMU", "")
if not T:
    sys.exit("请用 EMU=<hdc 目标> 指定模拟器 / 真机，例如 EMU=127.0.0.1:5563")
BUNDLE = "tech.zhongbei.cozysleep"
OUT = "/tmp/cozy-emu"
os.makedirs(OUT, exist_ok=True)

def sh(cmd, timeout=60):
    return subprocess.run([HDC, "-t", T, "shell", cmd], capture_output=True, text=True, timeout=timeout).stdout

def shot(name):
    sh(f"snapshot_display -f /data/local/tmp/{name}.jpeg")
    subprocess.run([HDC, "-t", T, "file", "recv", f"/data/local/tmp/{name}.jpeg", f"{OUT}/{name}.jpeg"],
                   capture_output=True, text=True)
    print(f"{OUT}/{name}.jpeg")

def layout():
    sh("uitest dumpLayout -p /data/local/tmp/l.json")
    subprocess.run([HDC, "-t", T, "file", "recv", "/data/local/tmp/l.json", f"{OUT}/l.json"],
                   capture_output=True, text=True)
    return json.load(open(f"{OUT}/l.json"))

def nodes():
    out = []
    def walk(n, depth=0):
        a = n.get("attributes", {})
        out.append((a.get("text", ""), a.get("bounds", ""), a.get("type", ""), a.get("clickable", ""), depth, a.get("id", "")))
        for c in n.get("children", []):
            walk(c, depth + 1)
    walk(layout())
    return out

def parse_bounds(b):
    x1, y1, x2, y2 = [int(v) for v in b.replace("[", "").replace("]", ",").split(",") if v.strip()]
    return x1, y1, x2, y2

def tap_text(text, exact=False):
    for t, b, ty, clk, depth, i in nodes():
        if (t == text) if exact else (text in t):
            x1, y1, x2, y2 = parse_bounds(b)
            sh(f"uitest uiInput click {(x1 + x2) // 2} {(y1 + y2) // 2}")
            print(f"tapped {t!r} at {(x1 + x2) // 2},{(y1 + y2) // 2}")
            return True
    print(f"not found: {text!r}")
    return False

def dump(grep=None):
    for t, b, ty, clk, depth, i in nodes():
        if not t.strip() or len(t) > 70:
            continue
        if grep and grep not in t and grep not in ty:
            continue
        print(f"{t!r:44s} {b:26s} {ty}")

def log(tag=None, n=400):
    out = sh("hilog -x -t " + (tag or "CozyAudio") + " 2>/dev/null | tail -n " + str(n))
    print(out)

cmd = sys.argv[1]
if cmd == "shot":
    shot(sys.argv[2])
elif cmd == "dump":
    dump(sys.argv[2] if len(sys.argv) > 2 else None)
elif cmd == "click":
    sh(f"uitest uiInput click {sys.argv[2]} {sys.argv[3]}"); print("clicked")
elif cmd == "tap":
    sys.exit(0 if tap_text(sys.argv[2]) else 1)
elif cmd == "log":
    tag = sys.argv[2] if len(sys.argv) > 2 else None
    n = int(sys.argv[3]) if len(sys.argv) > 3 else 400
    log(tag, n)
elif cmd == "start":
    print(sh(f"aa start -a EntryAbility -b {BUNDLE}"))
elif cmd == "stop":
    print(sh(f"aa force-stop {BUNDLE}"))
