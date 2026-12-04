#!/usr/bin/env python3
"""治愈睡眠环境录音接入：校验 → 转 32kHz WAV → 测响度/循环缝 → 更新 manifest → 报体积。

用法：
  python3 scripts/import-sounds.py                 # 接入 assets/sounds-in/ 里的录音
  python3 scripts/import-sounds.py --check         # 校验随包音频与 manifest
  python3 scripts/import-sounds.py --sample        # 生成一段测试噪声，跑通用例

录音约定：
  - 文件名就是音色 id（如 rain_window.wav、fireplace.flac），必须与 data/SoundCatalog 里的 id 一致
  - 30–60 秒素材最佳；首尾各留 1–2 秒「同一段环境」便于无缝循环
  - 48kHz/24bit 或 96kbps 以上的源都行，脚本统一转 32kHz/16bit
"""
from __future__ import annotations

import argparse
import array
import json
import math
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IN_DIR = os.path.join(ROOT, "assets", "sounds-in")
OUT_DIR = os.path.join(ROOT, "entry", "src", "main", "resources", "rawfile", "sounds")
MANIFEST = os.path.join(OUT_DIR, "manifest.json")
SR = 32000
MIN_SECONDS = 20
MAX_SECONDS = 120
SEAM_WARN_DB = 6.0


def run(cmd: list[str]) -> str:
    return subprocess.run(cmd, check=True, capture_output=True, text=True).stderr


def probe(path: str) -> dict:
    out = subprocess.run(
        ["ffprobe", "-v", "error", "-show_entries", "format=duration:stream=channels,sample_rate",
         "-of", "json", path], check=True, capture_output=True, text=True).stdout
    data = json.loads(out)
    stream = (data.get("streams") or [{}])[0]
    return {
        "seconds": float(data.get("format", {}).get("duration", 0)),
        "channels": int(stream.get("channels", 1)),
        "sample_rate": int(stream.get("sample_rate", 0)),
    }


def levels(path: str) -> tuple[float, float]:
    err = run(["ffmpeg", "-hide_banner", "-i", path, "-af", "volumedetect", "-f", "null", "-"])
    peak = rms = 0.0
    for line in err.splitlines():
        if "max_volume:" in line:
            peak = float(line.split("max_volume:")[1].split("dB")[0])
        elif "mean_volume:" in line:
            rms = float(line.split("mean_volume:")[1].split("dB")[0])
    return peak, rms


def seam_db(path: str) -> float:
    """首尾各 40ms 的 RMS 差（dB），用来判断循环接缝会不会「咔」一下。"""
    with tempfile.NamedTemporaryFile(suffix=".raw", delete=False) as tmp:
        raw = tmp.name
    try:
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", path, "-f", "s16le", "-ac", "1",
                        "-ar", str(SR), raw], check=True)
        with open(raw, "rb") as f:
            pcm = array.array("h")
            pcm.frombytes(f.read())
        n = int(SR * 0.04)
        head, tail = pcm[:n], pcm[-n:]
        def rms(block: array.array) -> float:
            if not block:
                return 0.0
            return math.sqrt(sum(float(v) * v for v in block) / len(block))
        a, b = rms(head), rms(tail)
        if a <= 0 or b <= 0:
            return 0.0
        return abs(20 * math.log10(a / b))
    finally:
        os.unlink(raw)


def normalize(src: str, dst: str, peak: float) -> None:
    gain = -3.0 - peak
    filters = f"volume={gain:.1f}dB" if abs(gain) > 0.1 else "anull"
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", src, "-ac", "1", "-ar", str(SR),
                    "-c:a", "pcm_s16le", "-af", filters, dst], check=True)


def load_manifest() -> dict:
    if os.path.exists(MANIFEST):
        with open(MANIFEST, encoding="utf-8") as f:
            return json.load(f)
    return {"generatedBy": "scripts/import-sounds.py", "files": []}


def sample() -> None:
    os.makedirs(IN_DIR, exist_ok=True)
    dst = os.path.join(IN_DIR, "test_rain.wav")
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i",
                    "anoisesrc=d=30:c=pink:a=0.5", "-ar", "44100", dst], check=True)
    print(f"已生成 {dst}（测试用，接入后记得删掉）")


def check() -> int:
    data = load_manifest()
    bad = 0
    for item in data.get("files", []):
        path = os.path.join(OUT_DIR, item["id"] + ".wav")
        if not os.path.exists(path):
            print(f"缺文件：{path}")
            bad += 1
            continue
        # manifest 里的 bytes 不含 44 字节 WAV 头（gen-sounds.py 的约定）
        size = os.path.getsize(path) - 44
        if abs(size - int(item.get("bytes", 0))) > 4:
            print(f"{item['id']}: 文件变了但没重新接入（{size} ≠ {item.get('bytes')}）")
            bad += 1
    print("OK" if bad == 0 else f"{bad} 处问题")
    return 0 if bad == 0 else 1


def convert() -> int:
    if not shutil.which("ffmpeg"):
        sys.exit("需要 ffmpeg")
    os.makedirs(OUT_DIR, exist_ok=True)
    data = load_manifest()
    by_id = {item["id"]: item for item in data.get("files", [])}
    sources = sorted(
        p for p in os.listdir(IN_DIR)
        if os.path.splitext(p)[1].lower() in (".wav", ".flac", ".mp3", ".m4a", ".ogg")
    ) if os.path.isdir(IN_DIR) else []
    if not sources:
        sys.exit(f"{IN_DIR} 里没有音频（wav/flac/mp3/m4a/ogg）")

    total = 0
    problems = 0
    for name in sources:
        audio_id = os.path.splitext(name)[0]
        src = os.path.join(IN_DIR, name)
        info = probe(src)
        if info["seconds"] < MIN_SECONDS:
            print(f"{audio_id}: 只有 {info['seconds']:.0f}s，少于 {MIN_SECONDS}s（整夜循环会听出周期）")
            problems += 1
        if info["seconds"] > MAX_SECONDS:
            print(f"{audio_id}: {info['seconds']:.0f}s，超过 {MAX_SECONDS}s，建议先剪短")
            problems += 1
        out = os.path.join(OUT_DIR, audio_id + ".wav")
        peak, _ = levels(src)
        normalize(src, out, peak)
        peak2, rms2 = levels(out)
        seam = seam_db(out)
        if seam > SEAM_WARN_DB:
            print(f"{audio_id}: 首尾电平差 {seam:.1f}dB，循环可能可听，建议交叉淡化")
        seconds = os.path.getsize(out) / (SR * 2)
        total += os.path.getsize(out)
        by_id[audio_id] = {
            "id": audio_id,
            "sampleRate": SR,
            "channels": 1,
            "seconds": round(seconds, 1),
            "loop": True,
            "bytes": os.path.getsize(out),
            "peakDb": round(peak2, 2),
            "rmsDb": round(rms2, 2),
            "windowRmsDb": round(rms2, 2),
            "seamRatio": round(min(1.0, seam / 20), 3),
        }
        print(f"{audio_id}: {seconds:.0f}s  peak {peak2:.1f}dB  rms {rms2:.1f}dB  缝 {seam:.1f}dB  "
              f"{os.path.getsize(out)/1024:.0f} KB")

    data["files"] = sorted(by_id.values(), key=lambda x: x["id"])
    with open(MANIFEST, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)
    print(f"合计 {total/1024/1024:.1f} MB，manifest: {os.path.relpath(MANIFEST, ROOT)}")
    return 0 if problems == 0 else 1


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--sample", action="store_true")
    args = ap.parse_args()
    if args.sample:
        sample()
    if args.check:
        sys.exit(check())
    sys.exit(convert())


if __name__ == "__main__":
    main()
