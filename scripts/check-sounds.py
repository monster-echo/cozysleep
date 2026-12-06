#!/usr/bin/env python3
"""校验声音目录表（SoundCatalog.ets）与实际素材是否一致。

检查项：
  1. 目录里每个 file 在 manifest.json 与磁盘上都存在，反之 manifest 里的循环音都被目录引用；
  2. 每个 WAV 的采样率 / 声道 / 时长与 manifest 一致（防止重新生成后 catalog 的时长、路径过期）；
  3. 峰值没有过 0 dBFS、循环接缝跳变不超过全曲最大跳变；
  4. 免费声音恰好 12 个、总数不少于 40（对应 README §5 的承诺）。

用法：python3 scripts/check-sounds.py        （只依赖标准库；改了 gen-sounds.py 或 SoundCatalog.ets 后跑一次）
"""
from __future__ import annotations

import json
import os
import re
import struct
import sys
import wave

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOUND_DIR = os.path.join(ROOT, "entry", "src", "main", "resources", "rawfile", "sounds")
CATALOG = os.path.join(ROOT, "entry", "src", "main", "ets", "data", "SoundCatalog.ets")

MIN_SOUNDS = 40
FREE_SOUNDS = 12


def parse_catalog() -> list[dict]:
    text = open(CATALOG, encoding="utf-8").read()
    start = text.index("static readonly ALL: SoundDef[] = [")
    end = text.index("];", start)
    body = text[start:end]
    sounds = []
    for block in re.findall(r"\{[^{}]*\}", body):
        sid = re.search(r"id:\s*'([^']+)'", block)
        path = re.search(r"file:\s*'([^']+)'", block)
        free = re.search(r"free:\s*(true|false)", block)
        if not (sid and path and free):
            continue
        sounds.append({"id": sid.group(1), "file": path.group(1), "free": free.group(1) == "true"})
    cues = re.findall(r"static readonly CUE_\w+: string = '([^']+)'", text)
    return sounds, cues


def wav_info(path: str) -> dict:
    with wave.open(path, "rb") as w:
        frames = w.getnframes()
        rate = w.getframerate()
        return {"rate": rate, "channels": w.getnchannels(), "seconds": frames / rate}


def main() -> int:
    sounds, cues = parse_catalog()
    manifest_path = os.path.join(SOUND_DIR, "manifest.json")
    if not os.path.exists(manifest_path):
        print("❌ 缺少 manifest.json，先跑 scripts/gen-sounds.py")
        return 1
    manifest = {f["id"]: f for f in json.load(open(manifest_path, encoding="utf-8"))["files"]}

    errors: list[str] = []
    referenced: set[str] = set()
    for s in sounds:
        name = os.path.basename(s["file"])
        referenced.add(name[:-4])
        full = os.path.join(ROOT, "entry", "src", "main", "resources", "rawfile", s["file"])
        if not os.path.exists(full):
            errors.append(f"{s['id']}: 文件不存在 {s['file']}")
            continue
        info = wav_info(full)
        m = manifest.get(s["id"])
        if not m:
            errors.append(f"{s['id']}: manifest.json 里没有（catalog 与生成脚本不同步）")
            continue
        if not m.get("loop"):
            errors.append(f"{s['id']}: catalog 里当循环音用，但 manifest 标记为非循环")
        if info["rate"] != m["sampleRate"] or info["channels"] != m["channels"]:
            errors.append(f"{s['id']}: 采样率/声道与 manifest 不一致 {info} vs sr{m['sampleRate']} ch{m['channels']}")
        if abs(info["seconds"] - m["seconds"]) > 0.01:
            errors.append(f"{s['id']}: 时长 {info['seconds']:.3f}s 与 manifest {m['seconds']}s 不一致")
        if m["peakDb"] > -1.0:
            errors.append(f"{s['id']}: 峰值 {m['peakDb']} dBFS 过高")
        if m["seamRatio"] > 1.05:
            errors.append(f"{s['id']}: 循环接缝跳变比值 {m['seamRatio']} > 1.05")
    for cue in cues:
        name = os.path.basename(cue)
        referenced.add(name[:-4])
        if not os.path.exists(os.path.join(ROOT, "entry", "src", "main", "resources", "rawfile", cue)):
            errors.append(f"提示音缺失 {cue}")

    for mid, m in manifest.items():
        if m.get("loop") and mid not in referenced:
            errors.append(f"manifest 里的循环音 {mid} 没有被 SoundCatalog 引用")

    ids = [s["id"] for s in sounds]
    if len(ids) != len(set(ids)):
        errors.append("SoundCatalog 里有重复 id")
    free = [s for s in sounds if s["free"]]
    if len(sounds) < MIN_SOUNDS:
        errors.append(f"声音总数 {len(sounds)} 少于承诺的 {MIN_SOUNDS}+")
    if len(free) != FREE_SOUNDS:
        errors.append(f"免费声音 {len(free)} 个，README §5 承诺 {FREE_SOUNDS} 个")

    total_mb = sum(os.path.getsize(os.path.join(SOUND_DIR, f)) for f in os.listdir(SOUND_DIR) if f.endswith(".wav")) / 1048576
    if errors:
        print("❌ 声音目录校验失败：")
        for e in errors:
            print("  -", e)
        return 1
    print(f"✅ 声音目录校验通过：{len(sounds)} 段循环音（免费 {len(free)} / Pro {len(sounds) - len(free)}）"
          f" + {len(cues)} 段提示音，素材共 {total_mb:.1f} MB")
    return 0


if __name__ == "__main__":
    sys.exit(main())
