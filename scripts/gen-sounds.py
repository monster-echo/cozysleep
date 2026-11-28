#!/usr/bin/env python3
"""合成「治愈睡眠」的全部环境音素材。

设计约束（README §6 / §7）：
  - 全部程序化合成，不使用任何第三方素材，天然满足「自制、可商用」的版权要求；
  - 每段音频在生成阶段就做成**无缝循环**：先多生成一段尾巴，再把尾巴与开头做交叉淡化
    （开头第一帧 = 尾巴的延续，逐样本过渡回原开头），播放层按整数帧回绕，循环点无爆音无停顿；
  - 高频细节多的声音用 32 kHz，低频为主的声音用 22.05 kHz，App 加载时统一重采样到 44.1 kHz，
    包体比全 44.1 kHz 少约三分之一；
  - 响度归一：峰值 ≤ -3 dBFS，连续型声音 RMS ≤ -16 dBFS，事件型声音最响的 2 秒窗 ≤ -18 dBFS，
    保证各轨满音量时响度接近，App 内混音器再按轨数做等响归一，叠加后不削顶。

产物：
  entry/src/main/resources/rawfile/sounds/<id>.wav        42 段循环音 + 4 段呼吸提示音
  entry/src/main/resources/rawfile/sounds/manifest.json   供 scripts/check-sounds.py 校验声音目录表

用法（在仓库任意位置执行；只依赖标准库）：
  python3 scripts/gen-sounds.py                      # 全量生成（多进程）
  python3 scripts/gen-sounds.py --only rain_light,thunder
  python3 scripts/gen-sounds.py --list               # 只列出清单
"""
from __future__ import annotations

import argparse
import json
import math
import os
import random
import struct
import sys
import time
import wave
from concurrent.futures import ProcessPoolExecutor

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "entry", "src", "main", "resources", "rawfile", "sounds")

TWO_PI = 2.0 * math.pi

# 采样率：细节型 32k，低频型 22.05k
SR_HI = 32000
SR_LO = 22050

# 响度归一（dBFS）：峰值上限 / 连续型声音的整体 RMS 上限 / 事件型声音最响 2 秒窗的 RMS 上限。
# 三者取最安静的一个；App 内混音器再按轨数做等响归一，所以这里定的是单轨满音量的响度。
PEAK_TARGET_DB = -3.0
RMS_TARGET_DB = -16.0
WINDOW_RMS_TARGET_DB = -18.0


# ----------------------------------------------------------------------------
# 基础工具：噪声 / 滤波器 / 包络 / 粒子 / 振荡器
# ----------------------------------------------------------------------------

def n_of(seconds: float, sr: int) -> int:
    return int(round(seconds * sr))


def white(n: int, rng: random.Random) -> list:
    u = rng.uniform
    return [u(-1.0, 1.0) for _ in range(n)]


def pink(n: int, rng: random.Random) -> list:
    """Paul Kellet 经济版粉红噪声滤波器。"""
    out = [0.0] * n
    b0 = b1 = b2 = b3 = b4 = b5 = b6 = 0.0
    u = rng.uniform
    for i in range(n):
        w = u(-1.0, 1.0)
        b0 = 0.99886 * b0 + w * 0.0555179
        b1 = 0.99332 * b1 + w * 0.0750759
        b2 = 0.96900 * b2 + w * 0.1538520
        b3 = 0.86650 * b3 + w * 0.3104856
        b4 = 0.55000 * b4 + w * 0.5329522
        b5 = -0.7616 * b5 - w * 0.0168980
        out[i] = b0 + b1 + b2 + b3 + b4 + b5 + b6 + w * 0.5362
        b6 = w * 0.115926
    return out


def brown(n: int, rng: random.Random) -> list:
    out = [0.0] * n
    b = 0.0
    u = rng.uniform
    for i in range(n):
        b = (b + 0.02 * u(-1.0, 1.0)) * 0.995
        out[i] = b * 3.5
    return out


def lp1(x: list, sr: int, fc: float) -> list:
    a = 1.0 - math.exp(-TWO_PI * fc / sr)
    out = [0.0] * len(x)
    y = 0.0
    for i, v in enumerate(x):
        y += a * (v - y)
        out[i] = y
    return out


def hp1(x: list, sr: int, fc: float) -> list:
    lo = lp1(x, sr, fc)
    return [a - b for a, b in zip(x, lo)]


def bq(x: list, sr: int, f0: float, q: float, kind: str = "lp", gain_db: float = 0.0) -> list:
    """RBJ Audio EQ Cookbook 双二阶节：lp / hp / bp(0 dB 峰值) / notch / pk / ls / hs。"""
    f0 = min(f0, sr * 0.49)
    A = 10.0 ** (gain_db / 40.0)
    w0 = TWO_PI * f0 / sr
    cw = math.cos(w0)
    sw = math.sin(w0)
    alpha = sw / (2.0 * q)
    if kind == "lp":
        b0, b1, b2 = (1 - cw) / 2, 1 - cw, (1 - cw) / 2
        a0, a1, a2 = 1 + alpha, -2 * cw, 1 - alpha
    elif kind == "hp":
        b0, b1, b2 = (1 + cw) / 2, -(1 + cw), (1 + cw) / 2
        a0, a1, a2 = 1 + alpha, -2 * cw, 1 - alpha
    elif kind == "bp":
        b0, b1, b2 = alpha, 0.0, -alpha
        a0, a1, a2 = 1 + alpha, -2 * cw, 1 - alpha
    elif kind == "notch":
        b0, b1, b2 = 1.0, -2 * cw, 1.0
        a0, a1, a2 = 1 + alpha, -2 * cw, 1 - alpha
    elif kind == "pk":
        b0, b1, b2 = 1 + alpha * A, -2 * cw, 1 - alpha * A
        a0, a1, a2 = 1 + alpha / A, -2 * cw, 1 - alpha / A
    elif kind == "ls":
        sq = 2 * math.sqrt(A) * alpha
        b0 = A * ((A + 1) - (A - 1) * cw + sq)
        b1 = 2 * A * ((A - 1) - (A + 1) * cw)
        b2 = A * ((A + 1) - (A - 1) * cw - sq)
        a0 = (A + 1) + (A - 1) * cw + sq
        a1 = -2 * ((A - 1) + (A + 1) * cw)
        a2 = (A + 1) + (A - 1) * cw - sq
    elif kind == "hs":
        sq = 2 * math.sqrt(A) * alpha
        b0 = A * ((A + 1) + (A - 1) * cw + sq)
        b1 = -2 * A * ((A - 1) + (A + 1) * cw)
        b2 = A * ((A + 1) + (A - 1) * cw - sq)
        a0 = (A + 1) - (A - 1) * cw + sq
        a1 = 2 * ((A - 1) - (A + 1) * cw)
        a2 = (A + 1) - (A - 1) * cw - sq
    else:
        raise ValueError(kind)
    b0 /= a0
    b1 /= a0
    b2 /= a0
    a1 /= a0
    a2 /= a0
    out = [0.0] * len(x)
    x1 = x2 = y1 = y2 = 0.0
    for i, xi in enumerate(x):
        y = b0 * xi + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2 = x1
        x1 = xi
        y2 = y1
        y1 = y
        out[i] = y
    return out


def scale(x: list, g: float) -> list:
    return [v * g for v in x]


def mix(parts: list) -> list:
    """parts: [(signal, gain), ...] 逐样本加权求和。"""
    n = len(parts[0][0])
    out = [0.0] * n
    for sig, g in parts:
        if g == 0.0:
            continue
        for i in range(n):
            out[i] += sig[i] * g
    return out


def peak_of(x: list) -> float:
    return max(abs(v) for v in x)


def rms_of(x: list) -> float:
    if not x:
        return 0.0
    return math.sqrt(sum(v * v for v in x) / len(x))


def add(sr: int, buf: list, pos: float, sig: list, gain: float = 1.0) -> None:
    """把 sig 叠加到 buf 的时间位置 pos（**秒**，不是采样点序号）。"""
    n = len(buf)
    i0 = int(pos * sr)
    if i0 >= n or gain == 0.0:
        return
    end = min(n, i0 + len(sig))
    for i in range(i0, end):
        buf[i] += sig[i - i0] * gain


def smoothstep(t: float) -> float:
    if t <= 0.0:
        return 0.0
    if t >= 1.0:
        return 1.0
    return t * t * (3 - 2 * t)


def slow_env(n: int, sr: int, rate: float, rng: random.Random) -> list:
    """缓慢随机起伏的包络，归一到 0..1（两级一阶低通后的白噪声）。"""
    e = lp1(lp1(white(n, rng), sr, rate), sr, rate)
    lo = min(e)
    span = (max(e) - lo) or 1.0
    return [(v - lo) / span for v in e]


def hump(env: list, sr: int, t0: float, a: float, h: float, r: float) -> None:
    """往 env 里放一个「起 — 保持 — 落」的包；与已有值重叠处取较大值。"""
    n = len(env)
    i0 = int(t0 * sr)
    length = int((a + h + r) * sr)
    for j in range(length):
        tt = j / sr
        if tt < a:
            v = smoothstep(tt / a)
        elif tt < a + h:
            v = 1.0
        else:
            v = 1.0 - smoothstep((tt - a - h) / r)
        k = i0 + j
        if 0 <= k < n and v > env[k]:
            env[k] = v


def swells(n: int, sr: int, rng: random.Random, period: float, jitter: float, attack: float,
           hold: float, release: float, start: float = 0.0) -> list:
    """一串等间隔（带抖动）的浪包。"""
    env = [0.0] * n
    t = start
    while t < n / sr + release:
        a = max(0.02, attack * rng.uniform(1 - jitter, 1 + jitter))
        h = max(0.0, hold * rng.uniform(1 - jitter, 1 + jitter))
        r = max(0.02, release * rng.uniform(1 - jitter, 1 + jitter))
        hump(env, sr, t, a, h, r)
        t += period * rng.uniform(1 - jitter, 1 + jitter)
    return env


def particle(sr: int, rng: random.Random, f_lo: float, f_hi: float, q: float, ms: float,
              curve: float) -> list:
    """带通噪声小颗粒（雨滴 / 火星 / 水花），指数衰减。"""
    length = max(8, int(sr * ms / 1000))
    s = bq(white(length, rng), sr, rng.uniform(f_lo, f_hi), q, "bp")
    k = curve / length
    for i in range(length):
        s[i] *= math.exp(-k * i)
    return s


def palette(sr: int, rng: random.Random, count: int, *args) -> list:
    pal = [particle(sr, rng, *args) for _ in range(count)]
    pk = max(peak_of(s) for s in pal) or 1.0
    return [scale(s, 1.0 / pk) for s in pal]


def scatter(out: list, sr: int, rng: random.Random, pal: list, density: float, total: float,
            gain_lo: float, gain_hi: float, shape: float = 1.0, start: float = 0.0) -> None:
    """按泊松间隔把颗粒撒到时间轴上，音量长尾分布。"""
    t = start + rng.expovariate(density)
    while t < total:
        g = gain_lo + (gain_hi - gain_lo) * (rng.random() ** shape)
        add(sr, out, t, pal[rng.randrange(len(pal))], g)
        t += rng.expovariate(density)


def table(harmonics: list, size: int = 16384) -> list:
    """单周期波表：harmonics = [(倍频比, 幅度), ...]。"""
    tab = [0.0] * size
    for ratio, amp in harmonics:
        if amp == 0.0:
            continue
        w = TWO_PI * ratio / size
        for i in range(size):
            tab[i] += amp * math.sin(w * i)
    return tab


def play(tab: list, n: int, sr: int, freq, am_hz: float = 0.0, am_depth: float = 0.0) -> list:
    """波表振荡器；freq 可以是常数，也可以是逐样本频率表。可叠加一个调幅。"""
    size = len(tab)
    step = size / sr
    out = [0.0] * n
    ph = 0.0
    const = isinstance(freq, (int, float))
    w_am = TWO_PI * am_hz / sr
    for i in range(n):
        ph += (freq if const else freq[i]) * step
        if ph >= size:
            ph -= size
        i0 = int(ph)
        frac = ph - i0
        i1 = i0 + 1
        if i1 >= size:
            i1 = 0
        v = tab[i0] + (tab[i1] - tab[i0]) * frac
        if am_depth:
            v *= 1.0 + am_depth * math.sin(w_am * i)
        out[i] = v
    return out


def glide(sr: int, f0: float, f1: float, seconds: float, partials=((1.0, 1.0),),
          attack: float = 0.003, decay: float | None = None, exp_glide: bool = False) -> list:
    """频率从 f0 滑到 f1 的衰减正弦叠加；partials = [(倍频比, 幅度), ...]。"""
    n = max(16, int(seconds * sr))
    out = [0.0] * n
    ph = [0.0] * len(partials)
    k = 0.0 if decay is None else 1.0 / max(0.001, decay)
    a = max(1, int(attack * sr))
    for i in range(n):
        t = i / (n - 1) if n > 1 else 0.0
        u = (math.exp(t) - 1) / (math.e - 1) if exp_glide else t
        f = f0 + (f1 - f0) * u
        env = (i / a if i < a else 1.0) * math.exp(-k * i / sr)
        s = 0.0
        for j, (ratio, amp) in enumerate(partials):
            ph[j] += TWO_PI * f * ratio / sr
            s += amp * math.sin(ph[j])
        out[i] = s * env
    return out


def bell(sr: int, freq: float, seconds: float, partials=((1.0, 1.0, 1.0),),
         attack: float = 0.003) -> list:
    """衰减的正弦叠加：partials = [(倍频比, 幅度, 衰减时间常数秒), ...]。"""
    n = max(16, int(seconds * sr))
    out = [0.0] * n
    for ratio, amp, decay in partials:
        w = TWO_PI * freq * ratio / sr
        k = 1.0 / max(0.001, decay)
        for i in range(n):
            out[i] += amp * math.sin(w * i) * math.exp(-k * i / sr)
    if attack > 0:
        a = max(1, int(attack * sr))
        for i in range(min(a, n)):
            out[i] *= i / a
    return out


def echo(sig: list, sr: int, taps=((0.09, 0.35), (0.18, 0.2), (0.27, 0.1))) -> list:
    n = len(sig) + int(max(d for d, _ in taps) * sr) + 1
    out = [0.0] * n
    add(sr, out, 0.0, sig, 1.0)
    for delay, g in taps:
        add(sr, out, delay, sig, g)
    return out


def seg(src: list, sr: int, t: float, seconds: float, power: float = 2.0) -> list | None:
    """从连续噪声 src 的 t 处截一段加正弦窗的片段（截出来再加回去，相位与原信号一致）。"""
    i0 = int(t * sr)
    length = max(4, int(seconds * sr))
    if i0 + length > len(src):
        return None
    out = [0.0] * length
    for j in range(length):
        out[j] = src[i0 + j] * math.sin(math.pi * j / length) ** power
    return out


def bird_note(sr: int, f0: float, f1: float, ms: float, harm2: float = 0.22,
              vib_hz: float = 0.0, vib_depth: float = 0.0, am_hz: float = 0.0,
              am_depth: float = 0.0) -> list:
    n = max(24, int(sr * ms / 1000))
    out = [0.0] * n
    ph = 0.0
    ph2 = 0.0
    for i in range(n):
        t = i / n
        f = f0 + (f1 - f0) * t
        if vib_hz:
            f *= 1.0 + vib_depth * math.sin(TWO_PI * vib_hz * i / sr)
        ph += TWO_PI * f / sr
        ph2 += 2 * TWO_PI * f / sr
        env = smoothstep(t / 0.14) * (1 - smoothstep((t - 0.5) / 0.5))
        v = math.sin(ph) + harm2 * math.sin(ph2)
        if am_depth:
            v *= 1.0 - am_depth * (0.5 + 0.5 * math.cos(TWO_PI * am_hz * i / sr))
        out[i] = v * env
    return out


# ----------------------------------------------------------------------------
# 自然
# ----------------------------------------------------------------------------

def synth_rain(sr, rng, total, heavy: bool) -> list:
    n = n_of(total, sr)
    w = white(n, rng)
    p = pink(n, rng)
    hiss = bq(bq(w, sr, 140 if heavy else 320, 0.7, "hp"), sr, 10000 if heavy else 8000, 0.7, "lp")
    body = bq(w, sr, 900 if heavy else 1300, 0.7, "bp")
    low = bq(p, sr, 260 if heavy else 220, 0.7, "lp")
    am = slow_env(n, sr, 0.3, rng)
    depth = 0.26 if heavy else 0.18
    out = [(0.62 * hiss[i] + 0.30 * body[i] + 0.22 * low[i]) * (1 + depth * (am[i] - 0.5))
           for i in range(n)]
    pal = palette(sr, rng, 24, 1800, 5200, 3.5, 5.0, 5.0)
    scatter(out, sr, rng, pal, 240 if heavy else 90, total, 0.10, 0.60, 2.2)
    if heavy:
        th = palette(sr, rng, 10, 120, 420, 1.8, 24.0, 4.0)
        scatter(out, sr, rng, th, 30, total, 0.05, 0.40, 1.6)
    return out


def synth_thunder(sr, rng, total) -> list:
    n = n_of(total, sr)
    out = scale(bq(brown(n, rng), sr, 110, 0.7, "lp"), 0.06)
    # 三声雷大致等距铺满整个循环，第一声避开开头的交叉淡化区
    span = (total - 12.0) / 3.0
    times = [4.0 + span * k + rng.uniform(-2.5, 2.5) for k in range(3)]
    for idx, t0 in enumerate(times):
        dur = rng.uniform(6.5, 10.5)
        m = n_of(dur, sr)
        rumble = bq(bq(brown(m, rng), sr, rng.uniform(85, 230), 0.6, "lp"), sr, 28, 0.7, "hp")
        roll = slow_env(m, sr, 3.8, rng)
        att = rng.uniform(0.5, 1.6)
        tau = dur / 4.5
        for i in range(m):
            t = i / sr
            rumble[i] *= (1 - math.exp(-t / att)) * math.exp(-t / tau) * (0.55 + 0.45 * roll[i])
        add(sr, out, t0, rumble, 1.0)
        # 第二次滚动：更低、更远
        m2 = n_of(dur * 0.8, sr)
        rum2 = bq(bq(brown(m2, rng), sr, rng.uniform(60, 120), 0.6, "lp"), sr, 24, 0.7, "hp")
        roll2 = slow_env(m2, sr, 2.9, rng)
        tau2 = m2 / sr / 4.2
        for i in range(m2):
            t = i / sr
            rum2[i] *= (1 - math.exp(-t / 1.1)) * math.exp(-t / tau2) * (0.55 + 0.45 * roll2[i])
        add(sr, out, t0 + dur * 0.42, rum2, 0.75)
        if rng.random() < 0.7:
            add(sr, out, t0 + 0.05, particle(sr, rng, 500, 1400, 1.2, 260, 3.0), 0.55)
        if idx == 0:
            add(sr, out, max(0.0, t0 - 0.35), particle(sr, rng, 300, 900, 1.0, 520, 2.0), 0.35)
    return out


def synth_ocean(sr, rng, total) -> list:
    n = n_of(total, sr)
    w = white(n, rng)
    low = bq(brown(n, rng), sr, 350, 0.7, "lp")
    wash = bq(w, sr, 900, 0.6, "bp")
    crash = bq(w, sr, 3500, 0.8, "bp")
    e_wash = [0.0] * n
    e_crash = [0.0] * n
    t = 3.2
    while t < total + 6.0:
        hump(e_wash, sr, t, 2.0 * rng.uniform(0.8, 1.2), 0.5, 3.6 * rng.uniform(0.8, 1.2))
        hump(e_crash, sr, t + 2.15, 0.35, 0.2, 1.9 * rng.uniform(0.8, 1.25))
        t += 10.0 * rng.uniform(0.86, 1.14)
    out = [0.35 * low[i] + 0.95 * wash[i] * e_wash[i] + 0.5 * crash[i] * e_crash[i] for i in range(n)]
    pal = palette(sr, rng, 10, 1500, 5000, 2.5, 14.0, 4.0)
    t = 0.0
    while t < total:
        t += rng.expovariate(9.0)
        k = min(n - 1, int(t * sr))
        if e_crash[k] > 0.25 and rng.random() < e_crash[k]:
            add(sr, out, t, pal[rng.randrange(len(pal))], 0.08 + 0.22 * rng.random())
    return out


def synth_stream(sr, rng, total) -> list:
    n = n_of(total, sr)
    w = white(n, rng)
    p = pink(n, rng)
    hiss = bq(w, sr, 2200, 0.5, "bp")
    low = bq(p, sr, 400, 0.7, "lp")
    mid = bq(w, sr, 800, 1.0, "bp")
    am = slow_env(n, sr, 0.5, rng)
    out = [(0.5 * hiss[i] + 0.25 * low[i] + 0.3 * mid[i]) * (0.92 + 0.16 * am[i]) for i in range(n)]
    for _ in range(int(total * 18)):
        f1 = rng.uniform(700, 1400)
        s = glide(sr, f1, f1 * rng.uniform(1.5, 2.4), rng.uniform(0.012, 0.035),
                  attack=0.002, decay=0.02)
        add(sr, out, rng.uniform(0, total), s, 0.05 + 0.11 * rng.random())
    return out


def synth_breeze(sr, rng, total) -> list:
    n = n_of(total, sr)
    p = pink(n, rng)
    w = white(n, rng)
    out = [0.0] * n
    for f, q, rate, g in ((300, 2.0, 0.08, 0.9), (620, 2.2, 0.13, 1.0), (1050, 2.4, 0.19, 0.8),
                          (1900, 2.6, 0.27, 0.45)):
        band = bq(p, sr, f, q, "bp")
        env = slow_env(n, sr, rate, rng)
        for i in range(n):
            out[i] += band[i] * g * (0.25 + 0.75 * env[i])
    rustle = bq(w, sr, 4500, 0.8, "bp")
    r_env = slow_env(n, sr, 0.15, rng)
    for i in range(n):
        out[i] += 0.10 * rustle[i] * r_env[i]
    return out


def synth_howling_wind(sr, rng, total) -> list:
    n = n_of(total, sr)
    p = pink(n, rng)
    w = white(n, rng)
    gust = slow_env(n, sr, 0.07, rng)
    out = [0.0] * n
    for f, q, rate, g in ((260, 6, 0.05, 0.7), (420, 7, 0.06, 0.9), (650, 8, 0.07, 0.9),
                          (980, 9, 0.08, 0.6), (1500, 10, 0.09, 0.35)):
        band = bq(p, sr, f, q, "bp")
        env = slow_env(n, sr, rate, rng)
        for i in range(n):
            out[i] += band[i] * g * (0.2 + 0.8 * env[i]) * (0.4 + 0.6 * gust[i])
    rumble = bq(brown(n, rng), sr, 200, 0.7, "lp")
    whistle = bq(w, sr, 1100, 8, "bp")
    for i in range(n):
        out[i] += 0.35 * rumble[i] + 0.08 * whistle[i] * gust[i]
    return out


def synth_fire(sr, rng, total, indoor: bool) -> list:
    n = n_of(total, sr)
    w = white(n, rng)
    roar_env = slow_env(n, sr, 0.6, rng)
    roar = bq(brown(n, rng), sr, 120 if indoor else 160, 0.7, "lp")
    hiss = bq(w, sr, 1600, 0.7, "bp")
    hiss_env = slow_env(n, sr, 0.3, rng)
    base = 0.62 if indoor else 0.5
    out = [roar[i] * (0.55 + 0.45 * roar_env[i]) * base + 0.07 * hiss[i] * hiss_env[i]
           for i in range(n)]
    pal = palette(sr, rng, 30, 1600, 6000, 2.6, 6.0, 5.0)
    scatter(out, sr, rng, pal, 8 if indoor else 14, total, 0.04, 0.42, 2.6)
    pops = palette(sr, rng, 8, 60, 170, 1.6, 22.0, 4.0)
    scatter(out, sr, rng, pops, 1.6 if indoor else 2.5, total, 0.10, 0.5, 1.4)
    if indoor:
        shifts = bq(w, sr, 420, 1.2, "bp")
        for _ in range(2):
            t = rng.uniform(2.5, total - 1.5)
            piece = seg(shifts, sr, t, 0.32, 1.5)
            if piece is None:
                continue
            add(sr, out, t, piece, 0.22)
            add(sr, out, t + 0.05, glide(sr, 110, 70, 0.14, ((1, 1), (2, 0.3)), 0.004, 0.05), 0.35)
    return out


def synth_rain_window(sr, rng, total) -> list:
    out = scale(synth_rain(sr, rng, total, False), 0.7)
    n = len(out)
    for _ in range(int(total * 14)):
        f = rng.uniform(1300, 2100)
        s = glide(sr, f, f * 0.62, rng.uniform(0.05, 0.09), ((1, 1), (2.71, 0.25)),
                  attack=0.0015, decay=0.028, exp_glide=True)
        add(sr, out, rng.uniform(0, total), s, 0.05 + 0.16 * rng.random() ** 1.6)
    streaks = bq(white(n, rng), sr, 3000, 1.5, "bp")
    t = 2.5
    while t < total - 0.6:
        t += rng.expovariate(0.7)
        piece = seg(streaks, sr, t, rng.uniform(0.25, 0.5), 2.0)
        if piece is None:
            break
        add(sr, out, t, piece, 0.05 + 0.08 * rng.random())
    return out


def synth_rain_leaves(sr, rng, total) -> list:
    out = scale(synth_rain(sr, rng, total, False), 0.62)
    pal = palette(sr, rng, 30, 3800, 9000, 2.2, 2.4, 5.0)
    scatter(out, sr, rng, pal, 230, total, 0.04, 0.30, 2.0)
    return out


def synth_waterfall(sr, rng, total) -> list:
    n = n_of(total, sr)
    w = white(n, rng)
    hiss = bq(w, sr, 7000, 0.7, "lp")
    mid = bq(w, sr, 1500, 0.5, "bp")
    low = bq(brown(n, rng), sr, 300, 0.7, "lp")
    am = slow_env(n, sr, 0.2, rng)
    return [(0.5 * hiss[i] + 0.35 * mid[i] + 0.5 * low[i]) * (1 + 0.05 * (am[i] - 0.5))
            for i in range(n)]


def synth_lake(sr, rng, total) -> list:
    n = n_of(total, sr)
    w = white(n, rng)
    low = bq(w, sr, 900, 0.7, "lp")
    lap_src = bq(w, sr, 1400, 0.9, "bp")
    e = slow_env(n, sr, 0.17, rng)
    out = [low[i] * (0.35 + 0.5 * e[i]) for i in range(n)]
    t = 2.5
    while t < total - 0.8:
        t += rng.uniform(1.8, 3.6)
        piece = seg(lap_src, sr, t, rng.uniform(0.35, 0.6), 1.6)
        if piece is None:
            break
        add(sr, out, t, piece, 0.10 + 0.16 * rng.random())
    pal = palette(sr, rng, 8, 2000, 6000, 3.0, 5.0, 5.0)
    scatter(out, sr, rng, pal, 1.5, total, 0.02, 0.06, 1.0)
    return out


def synth_eaves_drip(sr, rng, total) -> list:
    out = scale(synth_rain(sr, rng, total, False), 0.22)
    t = 2.5
    while t < total - 0.8:
        t += rng.uniform(0.45, 1.7)
        f = rng.uniform(2100, 3100)
        s = glide(sr, f, f * 0.58, rng.uniform(0.09, 0.14), ((1, 1), (2.0, 0.12)),
                  attack=0.0015, decay=0.05, exp_glide=True)
        add(sr, out, t, echo(s, sr, ((0.16, 0.3), (0.33, 0.16), (0.5, 0.08))), 0.5 + 0.45 * rng.random())
    return out


def synth_wind_chimes(sr, rng, total) -> list:
    out = scale(synth_breeze(sr, rng, total), 0.3)
    freqs = [523.25, 587.33, 659.25, 783.99, 880.0, 1046.5]
    partials = ((1, 1.0, 2.4), (2.76, 0.34, 1.2), (5.40, 0.11, 0.6), (8.9, 0.04, 0.3))
    t = 1.5
    while t < total - 3.0:
        t += rng.uniform(3.5, 8.0)
        for k in range(rng.randint(2, 5)):
            s = bell(sr, freqs[rng.randrange(len(freqs))], rng.uniform(2.0, 3.0), partials, 0.002)
            add(sr, out, t + k * rng.uniform(0.16, 0.4), s, 0.12 + 0.14 * rng.random())
    return out


def synth_whale(sr, rng, total) -> list:
    n = n_of(total, sr)
    bed_am = slow_env(n, sr, 0.12, rng)
    bed = bq(brown(n, rng), sr, 250, 0.7, "lp")
    out = [bed[i] * 0.5 * (0.7 + 0.3 * bed_am[i]) for i in range(n)]
    t = 1.0
    while t < total - 6.0:
        t += rng.uniform(6.0, 10.0)
        m = n_of(rng.uniform(2.6, 4.6), sr)
        f_lo = rng.uniform(150, 210)
        f_mid = f_lo * rng.uniform(2.0, 2.6)
        f_end = f_lo * rng.uniform(1.2, 1.5)
        call = [0.0] * m
        ph = ph2 = ph3 = 0.0
        for i in range(m):
            u = i / m
            if u < 0.45:
                f = f_lo + (f_mid - f_lo) * smoothstep(u / 0.45)
            else:
                f = f_mid + (f_end - f_mid) * smoothstep((u - 0.45) / 0.55)
            f *= 1 + 0.006 * math.sin(TWO_PI * 5.5 * i / sr)
            ph += TWO_PI * f / sr
            ph2 += 2 * TWO_PI * f / sr
            ph3 += 3 * TWO_PI * f / sr
            env = math.sin(math.pi * u) ** 1.3
            call[i] = (math.sin(ph) + 0.35 * math.sin(ph2) + 0.12 * math.sin(ph3)) * env
        add(sr, out, t, echo(call, sr, ((0.7, 0.35), (1.45, 0.2), (2.2, 0.11))), 0.5)
    return out


# ----------------------------------------------------------------------------
# 夜晚
# ----------------------------------------------------------------------------

def cricket_voice(out: list, sr: int, rng, total: float, f: float, pulse: float, gain: float) -> None:
    t = rng.uniform(0, 2)
    while t < total:
        on = rng.uniform(0.5, 1.4)
        m = n_of(on, sr)
        s = [0.0] * m
        w_pulse = TWO_PI * pulse / sr
        w_f = TWO_PI * f / sr
        for i in range(m):
            u = i / m
            env = smoothstep(u / 0.06) * (1 - smoothstep((u - 0.9) / 0.1))
            s[i] = math.sin(w_f * i) * (0.5 + 0.5 * math.cos(w_pulse * i)) ** 2.2 * env
        add(sr, out, t, s, gain)
        t += on + rng.uniform(0.3, 1.1)


def synth_crickets(sr, rng, total) -> list:
    n = n_of(total, sr)
    out = scale(bq(pink(n, rng), sr, 500, 0.7, "lp"), 0.08)
    for _ in range(4):
        cricket_voice(out, sr, rng, total, rng.uniform(3900, 4700), rng.uniform(24, 38), 0.17)
    # 一层宽带的软颤，补上「沙沙」的底
    soft = bq(white(n, rng), sr, 6500, 6, "bp")
    trill = slow_env(n, sr, 0.45, rng)
    w_trill = TWO_PI * 14 / sr
    for i in range(n):
        # 门控要平滑：硬开关会在每一次起落处留下一声轻微的咔哒
        gate = smoothstep((trill[i] - 0.45) / 0.12)
        out[i] += 0.03 * soft[i] * gate * (0.5 + 0.5 * math.cos(w_trill * i))
    return out


def synth_cicadas(sr, rng, total) -> list:
    n = n_of(total, sr)
    buzz = table([(k, 1.0 / k) for k in range(1, 26)])
    out = scale(synth_breeze(sr, rng, total), 0.12)
    for f0, formant, g in ((196, 4200, 0.5), (232, 5300, 0.4), (262, 6100, 0.3)):
        raw = play(buzz, n, sr, f0)
        voiced = bq(raw, sr, formant, 2.5, "bp")
        swell = slow_env(n, sr, 0.2, rng)
        w_warble = TWO_PI * 7 / sr
        for i in range(n):
            voiced[i] *= g * (0.3 + 0.7 * swell[i]) * (0.8 + 0.2 * math.cos(w_warble * i))
        for i in range(n):
            out[i] += voiced[i]
    return bq(out, sr, 8500, 0.7, "lp")


def synth_frogs(sr, rng, total) -> list:
    n = n_of(total, sr)
    out = scale(bq(pink(n, rng), sr, 400, 0.7, "lp"), 0.06)
    for _ in range(4):
        f_p = rng.uniform(90, 170)
        formant = rng.uniform(500, 1500)
        g = rng.uniform(0.25, 0.5)
        t = rng.uniform(2.5, 5.0)
        while t < total - 1.0:
            pulses = rng.randint(2, 5)
            for k in range(pulses):
                dur = rng.uniform(0.09, 0.15)
                m = n_of(dur, sr)
                clicks = [0.0] * m
                ph = 0.0
                for i in range(m):
                    ph += f_p * (1.12 - 0.12 * i / m) / sr
                    if ph >= 1.0:
                        ph -= 1.0
                        clicks[i] = 1.0
                voiced = bq(bq(clicks, sr, formant, 3.0, "bp"), sr, formant, 3.0, "bp")
                for i in range(m):
                    u = i / m
                    voiced[i] *= smoothstep(u / 0.15) * (1 - smoothstep((u - 0.75) / 0.25))
                add(sr, out, t, voiced, g)
                t += dur + rng.uniform(0.04, 0.09)
            t += rng.uniform(0.9, 2.2)
    return out


def synth_owl(sr, rng, total) -> list:
    out = scale(synth_breeze(sr, rng, total), 0.12)
    hoot_tab = table([(1, 1.0), (2, 0.30), (3, 0.10), (4, 0.04)])
    pattern = ((0.0, 0.32), (0.75, 0.32), (1.75, 0.52), (2.65, 0.56))
    taps = ((0.5, 0.3), (1.0, 0.16), (1.5, 0.08))

    def hoot(f: float, dur: float) -> list:
        m = n_of(dur, sr)
        freqs = [f * (1 - 0.06 * smoothstep(i / m)) for i in range(m)]
        tone = play(hoot_tab, m, sr, freqs)
        for i in range(m):
            u = i / m
            tone[i] *= smoothstep(u / 0.22) * (1 - smoothstep((u - 0.6) / 0.4))
        return tone

    t_a, t_b = 3.0, 9.5
    while t_a < total - 4.0 or t_b < total - 4.0:
        if t_a < total - 4.0:
            for off, dur in pattern:
                add(sr, out, t_a + off, hoot(385 * rng.uniform(0.98, 1.02), dur), 0.5)
            t_a += rng.uniform(11.0, 19.0)
        if t_b < total - 4.0:
            for off, dur in pattern:
                add(sr, out, t_b + off, echo(hoot(335 * rng.uniform(0.98, 1.02), dur), sr, taps), 0.3)
            t_b += rng.uniform(13.0, 21.0)
    return out


def synth_nightingale(sr, rng, total) -> list:
    out = scale(synth_breeze(sr, rng, total), 0.10)
    taps = ((0.12, 0.3), (0.24, 0.15), (0.36, 0.07))
    t = 2.5
    while t < total - 1.5:
        phrase = [0.0] * n_of(2.0, sr)
        cursor = 0.0
        for _ in range(rng.randint(4, 9)):
            f0 = rng.uniform(2300, 5200)
            note = bird_note(sr, f0, f0 * rng.uniform(0.75, 1.35), rng.uniform(60, 220),
                             0.2, vib_hz=12.0 if rng.random() < 0.4 else 0.0, vib_depth=0.03,
                             am_hz=24.0 if rng.random() < 0.3 else 0.0, am_depth=0.7)
            add(sr, phrase, cursor, note, 0.5 + 0.4 * rng.random())
            cursor += len(note) / sr + rng.uniform(0.045, 0.13)
        add(sr, out, t, echo(phrase, sr, taps), 1.1)
        t += cursor + rng.uniform(1.3, 3.0)
    return out


def synth_forest_birds(sr, rng, total) -> list:
    out = scale(synth_breeze(sr, rng, total), 0.12)
    taps = ((0.11, 0.28), (0.23, 0.14), (0.35, 0.07))
    t = 2.5
    while t < total - 1.5:
        call = [0.0] * n_of(2.4, sr)
        cursor = 0.0
        kind = rng.randrange(5)
        dist = rng.uniform(0.3, 0.85)
        if kind == 0:       # 啾啾啾：上扬短音
            for _ in range(rng.randint(3, 5)):
                note = bird_note(sr, 2800, 3600, 70, 0.2)
                add(sr, call, cursor, note, 1.0)
                cursor += 0.14
        elif kind == 1:     # 图 — 威：两声一降一升
            add(sr, call, cursor, bird_note(sr, 3400, 2500, 90, 0.2), 1.0)
            add(sr, call, cursor + 0.18, bird_note(sr, 2500, 3900, 150, 0.2), 1.0)
            cursor += 0.42
        elif kind == 2:     # 颤音串
            for k in range(rng.randint(5, 8)):
                f = 3100 if k % 2 == 0 else 3600
                add(sr, call, cursor, bird_note(sr, f, f * 0.97, 45, 0.15), 0.9)
                cursor += 0.065
        elif kind == 3:     # 低沉的单声
            add(sr, call, cursor, bird_note(sr, 1100, 900, 220, 0.5), 1.0)
            cursor += 0.3
        else:               # 长颤音
            add(sr, call, cursor, bird_note(sr, 4200, 4500, 160, 0.15, vib_hz=38.0, vib_depth=0.06), 1.0)
            cursor += 0.25
        add(sr, out, t, echo(call, sr, taps), 1.0 * dist)
        t += max(cursor, 0.3) + rng.uniform(1.5, 3.4)
    return out


# ----------------------------------------------------------------------------
# 室内
# ----------------------------------------------------------------------------

def synth_fan(sr, rng, total) -> list:
    n = n_of(total, sr)
    w = white(n, rng)
    hum = play(table([(1, 1.0), (2, 0.45), (3, 0.25), (5, 0.12), (7, 0.05)]), n, sr, 100.0)
    airflow = bq(bq(w, sr, 700, 0.7, "bp"), sr, 2600, 0.7, "lp")
    wob = slow_env(n, sr, 0.4, rng)
    w_blade = TWO_PI * 8.8 / sr
    out = [0.0] * n
    for i in range(n):
        am = 1.0 + 0.03 * (wob[i] - 0.5)
        out[i] = 0.16 * hum[i] * am + 0.6 * airflow[i] * (1 + 0.08 * math.sin(w_blade * i)) * am
    return out


def synth_aircon(sr, rng, total) -> list:
    n = n_of(total, sr)
    w = white(n, rng)
    hum = play(table([(1, 0.5), (2, 0.22), (3, 0.1), (6, 0.05)]), n, sr, 60.0)
    airflow = bq(w, sr, 1200, 0.7, "lp")
    tone = bq(w, sr, 300, 1.5, "bp")
    am = slow_env(n, sr, 0.25, rng)
    return [(0.3 * hum[i] + 0.5 * airflow[i] + 0.3 * tone[i]) * (1 + 0.06 * (am[i] - 0.5))
            for i in range(n)]


def synth_washing(sr, rng, total) -> list:
    n = n_of(total, sr)
    w = white(n, rng)
    hum = play(table([(1, 0.6), (2, 0.3), (3, 0.15), (5, 0.06)]), n, sr, 48.0)
    rumble_src = bq(brown(n, rng), sr, 400, 0.7, "lp")
    slosh_src = bq(w, sr, 600, 1.0, "bp")
    thump_src = bq(w, sr, 500, 0.7, "lp")
    rumble = [0.0] * n
    t = 0.0
    k = 0
    while t < total:
        tt = t + rng.uniform(-0.03, 0.03)
        add(sr, rumble, tt, glide(sr, 95, 48, 0.19, ((1, 1), (2, 0.3)), 0.004, 0.06), 0.7)
        piece = seg(thump_src, sr, tt, 0.09, 1.5)
        if piece is not None:
            add(sr, rumble, tt, piece, 0.35)
        slosh = seg(slosh_src, sr, tt, 0.32, 1.2)
        if slosh is not None:
            add(sr, rumble, tt + 0.05, slosh, 0.28)
        m = n_of(1.25, sr)
        i0 = int(max(0.0, tt) * sr)
        for j in range(m):
            idx = i0 + j
            if 0 <= idx < n:
                rumble[idx] += 0.5 * rumble_src[idx] * (0.6 + 0.4 * math.sin(math.pi * j / m) ** 2)
        t += 1.25
        k += 1
    out = [(rumble[i] + 0.14 * hum[i]) for i in range(n)]
    return out


def synth_clock(sr, rng, total) -> list:
    n = n_of(total, sr)
    w = white(n, rng)
    out = scale(bq(brown(n, rng), sr, 200, 0.7, "lp"), 0.02)
    whirr = bq(w, sr, 900, 6, "bp")
    t = 0.0
    even = True
    while t < total + 0.5:
        ping = bell(sr, 3150 if even else 2500, 0.06, ((1, 1.0, 0.026), (2.1, 0.2, 0.012)), 0.0008)
        add(sr, out, t, ping, 0.5 if even else 0.42)
        add(sr, out, t, particle(sr, rng, 2200, 7000, 0.9, 3.0, 5.0), 0.22)
        piece = seg(whirr, sr, t - 0.045, 0.045, 1.0)
        if piece is not None:
            add(sr, out, t - 0.045, piece, 0.05)
        t += 0.5
        even = not even
    return out


def synth_page_turn(sr, rng, total) -> list:
    n = n_of(total, sr)
    w = white(n, rng)
    out = scale(bq(brown(n, rng), sr, 200, 0.7, "lp"), 0.03)
    src1 = bq(w, sr, 1800, 1.2, "bp")
    src2 = bq(w, sr, 4200, 1.2, "bp")
    crackle = bq(w, sr, 6000, 0.8, "hp")
    t = 2.5
    while t < total - 1.0:
        length = n_of(rng.uniform(0.36, 0.56), sr)
        i0 = int(t * sr)
        if i0 + length >= n:
            break
        g = 0.5 * rng.uniform(0.7, 1.0)
        for j in range(length):
            u = j / length
            e1 = smoothstep(u / 0.35) * (1 - smoothstep((u - 0.3) / 0.2))
            e2 = smoothstep((u - 0.42) / 0.25) * (1 - smoothstep((u - 0.62) / 0.38))
            paper = (src1[i0 + j] * e1 + 0.9 * src2[i0 + j] * e2) * g
            if rng.random() < 0.06:
                paper += 0.5 * crackle[i0 + j] * e2 * g
            out[i0 + j] += paper
        t += rng.uniform(3.2, 6.4)
    return out


def synth_train(sr, rng, total) -> list:
    n = n_of(total, sr)
    p = pink(n, rng)
    w = white(n, rng)
    hum = play(table([(1, 0.3), (2, 0.15)]), n, sr, 55.0)
    rumble = bq(p, sr, 500, 0.7, "lp")
    out = [(0.3 * rumble[i] + 0.1 * hum[i]) for i in range(n)]
    period = 1.125
    t = 0.25
    k = 0
    while t < total:
        for off in (0.0, 0.21):
            tt = t + off + rng.uniform(-0.006, 0.006)
            add(sr, out, tt, glide(sr, 95, 52, 0.09, ((1, 1), (2, 0.3)), 0.004, 0.03), 1.3)
            add(sr, out, tt, particle(sr, rng, 1800, 3800, 2.2, 34.0, 4.0), 1.3)
            add(sr, out, tt, bell(sr, 1180, 0.18, ((1, 1.0, 0.14),), 0.001), 0.32)
        if k % 4 == 3:
            add(sr, out, t + 0.6, glide(sr, 70, 40, 0.12, ((1, 1), (2, 0.25)), 0.004, 0.045), 1.6)
        t += period
        k += 1
    return out


def synth_cabin(sr, rng, total) -> list:
    n = n_of(total, sr)
    w = white(n, rng)
    low = bq(brown(n, rng), sr, 450, 0.7, "lp")
    hum = play(table([(1, 0.2), (2, 0.1), (3, 0.06)]), n, sr, 118.0)
    mid = bq(w, sr, 1100, 0.9, "bp")
    am = slow_env(n, sr, 0.2, rng)
    return [(0.8 * low[i] + 0.3 * hum[i] + 0.25 * mid[i]) * (1 + 0.04 * (am[i] - 0.5))
            for i in range(n)]


def synth_humidifier(sr, rng, total) -> list:
    n = n_of(total, sr)
    w = white(n, rng)
    mist = slow_env(n, sr, 0.3, rng)
    low = bq(brown(n, rng), sr, 140, 0.7, "lp")
    air = bq(w, sr, 4500, 0.7, "lp")
    out = [(0.45 * air[i] + 0.25 * low[i] * (1 + mist[i])) for i in range(n)]
    pal = palette(sr, rng, 10, 2000, 5000, 3.0, 4.0, 5.0)
    scatter(out, sr, rng, pal, 1.2, total, 0.02, 0.06, 1.0)
    return out


def synth_heartbeat(sr, rng, total) -> list:
    n = n_of(total, sr)
    out = scale(bq(brown(n, rng), sr, 180, 0.7, "lp"), 0.12)
    t = 0.0
    while t < total + 0.5:
        g = 1.0 + rng.uniform(-0.08, 0.08)
        add(sr, out, t, glide(sr, 54, 38, 0.17, ((1, 1), (2, 0.35)), 0.012, 0.055), 0.9 * g)
        add(sr, out, t + 0.27, glide(sr, 62, 44, 0.15, ((1, 1), (2, 0.3)), 0.012, 0.05), 0.62 * g)
        t += 1.0
    return out


def synth_hair_dryer(sr, rng, total) -> list:
    n = n_of(total, sr)
    w = white(n, rng)
    airflow = bq(w, sr, 4500, 0.7, "lp")
    body = bq(w, sr, 900, 0.8, "bp")
    motor = play(table([(1, 1), (2, 0.6), (3, 0.35), (4, 0.2)]), n, sr, 214.0, am_hz=14.3, am_depth=0.15)
    return [(0.6 * airflow[i] + 0.25 * body[i] + 0.07 * motor[i]) for i in range(n)]


def synth_music_box(sr, rng, total) -> list:
    """原创 8 小节五声音阶摇篮曲（3/4 拍，四分音符 = 60）。前 3 秒留白，给循环交叉淡化用。"""
    c4, a3, g3 = 261.63, 220.0, 196.0
    g4, a4, c5, d5, e5, g5, a5 = 392.0, 440.0, 523.25, 587.33, 659.25, 783.99, 880.0
    bars = [
        [(g4, 1), (a4, 1), (c5, 1)],
        [(a5, 2), (g5, 1)],
        [(e5, 1), (g5, 1), (e5, 1)],
        [(d5, 3)],
        [(c5, 1), (d5, 1), (e5, 1)],
        [(g5, 2), (e5, 1)],
        [(d5, 1), (c5, 1), (d5, 1)],
        [(c5, 3)],
    ]
    bass = [c4, a3, c4, g3, a3, c4, g3, c4]
    partials = ((1, 1.0, 1.5), (3.93, 0.28, 0.5), (8.1, 0.07, 0.22))
    n = n_of(total, sr)
    out = scale(bq(brown(n, rng), sr, 160, 0.7, "lp"), 0.02)
    lead = 3.0
    beat = 1.0
    for bi, notes in enumerate(bars):
        cursor = lead + bi * 3 * beat
        add(sr, out, cursor, bell(sr, bass[bi], 2.6, ((1, 1.0, 1.6), (4, 0.05, 0.3)), 0.01), 0.16)
        for freq, beats in notes:
            s = bell(sr, freq, 2.4, partials, 0.0015)
            add(sr, out, cursor, s, 0.42)
            add(sr, out, cursor, particle(sr, rng, 5000, 9000, 1.0, 3.0, 5.0), 0.03)
            cursor += beats * beat
    return out


def synth_shower(sr, rng, total) -> list:
    n = n_of(total, sr)
    w = white(n, rng)
    hiss = bq(w, sr, 9000, 0.7, "lp")
    mid = bq(w, sr, 2500, 0.7, "bp")
    low = bq(brown(n, rng), sr, 300, 0.7, "lp")
    pipe = bq(w, sr, 190, 8, "bp")
    am = slow_env(n, sr, 0.25, rng)
    out = [(0.5 * hiss[i] + 0.3 * mid[i] + 0.35 * low[i] + 0.08 * pipe[i]) * (1 + 0.08 * (am[i] - 0.5))
           for i in range(n)]
    pal = palette(sr, rng, 20, 2000, 6000, 3.0, 4.0, 5.0)
    scatter(out, sr, rng, pal, 120, total, 0.03, 0.12, 2.0)
    return out


def synth_vinyl(sr, rng, total) -> list:
    n = n_of(total, sr)
    w = white(n, rng)
    hiss = bq(bq(w, sr, 4000, 0.4, "bp"), sr, 8000, 0.7, "lp")
    rumble = bq(brown(n, rng), sr, 60, 0.7, "lp")
    out = [(0.07 * hiss[i] + 0.3 * rumble[i]) for i in range(n)]
    clicks = palette(sr, rng, 30, 1500, 9000, 0.7, 2.5, 5.0)
    scatter(out, sr, rng, clicks, 9, total, 0.02, 0.12, 3.0)
    pops = palette(sr, rng, 6, 200, 3000, 0.7, 6.0, 3.0)
    scatter(out, sr, rng, pops, 0.35, total, 0.15, 0.45, 1.0)
    t = 0.4
    while t < total + 0.5:
        add(sr, out, t, glide(sr, 60, 40, 0.05, ((1, 1),), 0.003, 0.02), 0.06)
        t += 1.75
    return out


def synth_cat_purr(sr, rng, total) -> list:
    n = n_of(total, sr)
    saw = table([(k, 1.0 / k) for k in range(1, 13)])
    purr = play(saw, n, sr, 25.6, am_hz=3.1, am_depth=0.10)
    purr2 = play(saw, n, sr, 25.9)
    raw = [0.7 * purr[i] + 0.5 * purr2[i] for i in range(n)]
    raw = bq(bq(raw, sr, 320, 0.7, "lp"), sr, 30, 0.7, "hp")
    w_b = TWO_PI * 0.4 / sr
    return [raw[i] * (0.6 + 0.4 * (0.5 + 0.5 * math.cos(w_b * i))) for i in range(n)]


# ----------------------------------------------------------------------------
# 纯噪音
# ----------------------------------------------------------------------------

def synth_white(sr, rng, total) -> list:
    return white(n_of(total, sr), rng)


def synth_pink(sr, rng, total) -> list:
    return pink(n_of(total, sr), rng)


def synth_brown(sr, rng, total) -> list:
    return bq(brown(n_of(total, sr), rng), sr, 25, 0.7, "hp")


def synth_gray(sr, rng, total) -> list:
    """灰噪音：按等响曲线的近似把中高频压掉一些，听感上各频段一样响。"""
    x = white(n_of(total, sr), rng)
    x = bq(x, sr, 3000, 0.9, "pk", -7.0)
    x = bq(x, sr, 1500, 1.0, "pk", -3.0)
    x = bq(x, sr, 110, 0.7, "ls", 2.0)
    return bq(x, sr, 9000, 0.7, "hs", -3.0)


def synth_binaural(sr, rng, total, beat_hz: float) -> list:
    """双耳节拍：左耳 220 Hz，右耳 220 + beat；必须戴耳机。垫一层很轻的粉红噪声让声音不那么干。"""
    n = n_of(total, sr)
    left = play(table([(1, 1.0)]), n, sr, 220.0)
    right = play(table([(1, 1.0)]), n, sr, 220.0 + beat_hz)
    bed = scale(bq(pink(n, rng), sr, 900, 0.7, "lp"), 0.06)
    return [[0.5 * left[i] + bed[i] for i in range(n)], [0.5 * right[i] + bed[i] for i in range(n)]]


# ----------------------------------------------------------------------------
# 呼吸提示音（非循环）
# ----------------------------------------------------------------------------

def cue_notes(sr: int, total: float, notes: list) -> list:
    """几个柔和的铃音依次落下：notes = [(起始秒, 频率, 衰减秒), ...]。"""
    out = [0.0] * n_of(total, sr)
    for at, freq, decay in notes:
        partials = ((1, 1, decay), (2, 0.12, decay * 0.45))
        add(sr, out, at, bell(sr, freq, decay * 3.2, partials, 0.02), 1.0)
    return out


def cue_breath_in(sr, rng, total) -> list:
    """吸气：E5 → A5，上行。"""
    return [cue_notes(sr, total, [(0.0, 659.25, 0.22), (0.18, 880.0, 0.3)])]


def cue_breath_out(sr, rng, total) -> list:
    """呼气：A5 → E5，下行。"""
    return [cue_notes(sr, total, [(0.0, 880.0, 0.22), (0.18, 659.25, 0.32)])]


def cue_breath_hold(sr, rng, total) -> list:
    return [bell(sr, 1046.5, 0.3, ((1, 1, 0.08),), 0.01)]


def cue_breath_done(sr, rng, total) -> list:
    out = [0.0] * n_of(total, sr)
    for k, f in enumerate((783.99, 659.25, 523.25)):
        add(sr, out, k * 0.26, bell(sr, f, 1.0, ((1, 1, 0.3), (2, 0.1, 0.12)), 0.01), 0.8)
    return [out]


# ----------------------------------------------------------------------------
# 清单
# ----------------------------------------------------------------------------
# (id, sr, loop_s, xf_s, equal_power, margin_s, fn)
SPECS = [
    # —— 自然 ——
    ("rain_light", SR_HI, 16, 2.0, True, 0.5, lambda sr, rng, t: [synth_rain(sr, rng, t, False)]),
    ("rain_heavy", SR_HI, 16, 2.0, True, 0.5, lambda sr, rng, t: [synth_rain(sr, rng, t, True)]),
    ("thunder", SR_LO, 30, 2.0, True, 10.0, lambda sr, rng, t: [synth_thunder(sr, rng, t)]),
    ("ocean_waves", SR_HI, 30, 2.5, True, 8.0, lambda sr, rng, t: [synth_ocean(sr, rng, t)]),
    ("stream", SR_HI, 14, 2.0, True, 0.5, lambda sr, rng, t: [synth_stream(sr, rng, t)]),
    ("breeze", SR_HI, 20, 3.0, True, 0.5, lambda sr, rng, t: [synth_breeze(sr, rng, t)]),
    ("campfire", SR_HI, 20, 2.0, True, 0.8, lambda sr, rng, t: [synth_fire(sr, rng, t, False)]),
    ("rain_window", SR_HI, 16, 2.0, True, 0.8, lambda sr, rng, t: [synth_rain_window(sr, rng, t)]),
    ("rain_leaves", SR_HI, 14, 2.0, True, 0.5, lambda sr, rng, t: [synth_rain_leaves(sr, rng, t)]),
    ("forest_birds", SR_HI, 28, 2.5, True, 3.0, lambda sr, rng, t: [synth_forest_birds(sr, rng, t)]),
    ("waterfall", SR_HI, 12, 2.0, True, 0.5, lambda sr, rng, t: [synth_waterfall(sr, rng, t)]),
    ("lake_lap", SR_HI, 22, 2.5, True, 1.0, lambda sr, rng, t: [synth_lake(sr, rng, t)]),
    ("eaves_drip", SR_HI, 16, 2.0, True, 0.8, lambda sr, rng, t: [synth_eaves_drip(sr, rng, t)]),
    ("wind_chimes", SR_HI, 28, 3.0, True, 3.5, lambda sr, rng, t: [synth_wind_chimes(sr, rng, t)]),
    ("howling_wind", SR_HI, 24, 3.5, True, 0.5, lambda sr, rng, t: [synth_howling_wind(sr, rng, t)]),
    ("whale_song", SR_LO, 32, 2.5, True, 8.0, lambda sr, rng, t: [synth_whale(sr, rng, t)]),
    # —— 夜晚 ——
    ("crickets", SR_HI, 16, 2.0, True, 1.5, lambda sr, rng, t: [synth_crickets(sr, rng, t)]),
    ("cicadas", SR_HI, 16, 2.5, True, 0.5, lambda sr, rng, t: [synth_cicadas(sr, rng, t)]),
    ("frogs", SR_HI, 22, 2.0, True, 1.0, lambda sr, rng, t: [synth_frogs(sr, rng, t)]),
    ("owl", SR_LO, 36, 2.0, True, 6.0, lambda sr, rng, t: [synth_owl(sr, rng, t)]),
    ("nightingale", SR_HI, 28, 2.5, True, 3.0, lambda sr, rng, t: [synth_nightingale(sr, rng, t)]),
    # —— 室内 ——
    ("fireplace", SR_HI, 20, 2.0, True, 0.8, lambda sr, rng, t: [synth_fire(sr, rng, t, True)]),
    ("fan", SR_HI, 12, 2.0, True, 0.3, lambda sr, rng, t: [synth_fan(sr, rng, t)]),
    ("aircon", SR_LO, 12, 2.0, True, 0.3, lambda sr, rng, t: [synth_aircon(sr, rng, t)]),
    ("washing_machine", SR_HI, 20, 0.5, False, 0.6, lambda sr, rng, t: [synth_washing(sr, rng, t)]),
    ("wall_clock", SR_HI, 8, 0.25, False, 0.3, lambda sr, rng, t: [synth_clock(sr, rng, t)]),
    ("page_turn", SR_HI, 20, 2.0, True, 1.0, lambda sr, rng, t: [synth_page_turn(sr, rng, t)]),
    ("night_train", SR_HI, 18, 0.5, False, 0.6, lambda sr, rng, t: [synth_train(sr, rng, t)]),
    ("cabin_hum", SR_LO, 12, 2.0, True, 0.3, lambda sr, rng, t: [synth_cabin(sr, rng, t)]),
    ("humidifier", SR_HI, 12, 2.0, True, 0.3, lambda sr, rng, t: [synth_humidifier(sr, rng, t)]),
    ("heartbeat", SR_LO, 10, 0.3, False, 0.3, lambda sr, rng, t: [synth_heartbeat(sr, rng, t)]),
    ("hair_dryer", SR_HI, 10, 2.0, True, 0.3, lambda sr, rng, t: [synth_hair_dryer(sr, rng, t)]),
    ("music_box", SR_HI, 28, 2.5, True, 2.5, lambda sr, rng, t: [synth_music_box(sr, rng, t)]),
    ("shower", SR_HI, 12, 2.0, True, 0.3, lambda sr, rng, t: [synth_shower(sr, rng, t)]),
    ("vinyl_crackle", SR_HI, 14, 1.5, True, 0.3, lambda sr, rng, t: [synth_vinyl(sr, rng, t)]),
    ("cat_purr", SR_LO, 10, 0.3, False, 0.3, lambda sr, rng, t: [synth_cat_purr(sr, rng, t)]),
    # —— 纯噪音 ——
    ("white", SR_HI, 8, 1.0, True, 0.2, lambda sr, rng, t: [synth_white(sr, rng, t)]),
    ("pink", SR_HI, 8, 1.0, True, 0.2, lambda sr, rng, t: [synth_pink(sr, rng, t)]),
    ("brown", SR_LO, 8, 1.0, True, 0.2, lambda sr, rng, t: [synth_brown(sr, rng, t)]),
    ("gray", SR_HI, 8, 1.0, True, 0.2, lambda sr, rng, t: [synth_gray(sr, rng, t)]),
    ("binaural_3", SR_LO, 8, 0.25, False, 0.2, lambda sr, rng, t: synth_binaural(sr, rng, t, 3.0)),
    ("binaural_6", SR_LO, 8, 0.25, False, 0.2, lambda sr, rng, t: synth_binaural(sr, rng, t, 6.0)),
]

CUE_SPECS = [
    ("breath_in", cue_breath_in, 1.3),
    ("breath_out", cue_breath_out, 1.5),
    ("breath_hold", cue_breath_hold, 0.4),
    ("breath_done", cue_breath_done, 1.7),
]


# ----------------------------------------------------------------------------
# 收尾：循环交叉淡化 / 归一 / 写文件
# ----------------------------------------------------------------------------

def db(v: float) -> float:
    return 20 * math.log10(v) if v > 0 else -120.0


def loopify(x: list, sr: int, loop_s: float, xf_s: float, equal_power: bool) -> list:
    """out[0] = 尾巴的延续，经过 xf 秒过渡回原开头；out[L-1] 之后接 out[0] 就是原信号的 x[L-1] → x[L]。"""
    L = n_of(loop_s, sr)
    X = n_of(xf_s, sr)
    if len(x) < L + X:
        raise ValueError("source shorter than loop + crossfade")
    out = x[:L]
    for i in range(X):
        t = i / X
        if equal_power:
            w = math.sin(t * math.pi / 2)
            g = math.cos(t * math.pi / 2)
        else:
            w = t
            g = 1 - t
        out[i] = x[i] * w + x[L + i] * g
    return out


def window_rms(x: list, sr: int, seconds: float = 2.0) -> float:
    """最响的一个窗口的 RMS，事件型声音的响度参考。"""
    length = min(len(x), n_of(seconds, sr))
    if length <= 0:
        return 0.0
    best = 0.0
    acc = 0.0
    for i, v in enumerate(x):
        acc += v * v
        if i >= length:
            acc -= x[i - length] * x[i - length]
        if i >= length - 1:
            best = max(best, acc / length)
    return math.sqrt(best)


def finalize(chan: list, sr: int, loop_s: float, xf_s: float, equal_power: bool, loop: bool) -> list:
    if loop:
        chan = loopify(chan, sr, loop_s, xf_s, equal_power)
    chan = bq(chan, sr, 18, 0.7, "hp")
    pk = peak_of(chan) or 1.0
    gain = 10 ** (PEAK_TARGET_DB / 20) / pk
    if loop:
        rms = rms_of(chan)
        if rms > 0:
            gain = min(gain, 10 ** (RMS_TARGET_DB / 20) / rms)
        wr = window_rms(chan, sr)
        if wr > 0:
            gain = min(gain, 10 ** (WINDOW_RMS_TARGET_DB / 20) / wr)
    return [v * gain for v in chan]


def write_wav(path: str, chans: list, sr: int) -> int:
    nch = len(chans)
    n = len(chans[0])
    inter = [0] * (n * nch)
    for c, ch in enumerate(chans):
        for i, v in enumerate(ch):
            inter[i * nch + c] = max(-32768, min(32767, int(round(v * 32767))))
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with wave.open(path, "wb") as f:
        f.setnchannels(nch)
        f.setsampwidth(2)
        f.setframerate(sr)
        f.writeframes(struct.pack("<%dh" % len(inter), *inter))
    return n * nch * 2


def build_one(job: tuple) -> dict:
    """子进程入口：只接收 id 与种子（合成函数是 lambda，跨进程序列化不了），自己回清单里查。"""
    sid, seed = job
    spec = next((s for s in SPECS if s[0] == sid), None)
    if spec is not None:
        sr, loop_s, xf_s, equal_power, margin_s, fn = spec[1:]
        total = loop_s + xf_s + margin_s
        rng = random.Random(seed)
        chans = fn(sr, rng, total)
        chans = [finalize(c, sr, loop_s, xf_s, equal_power, True) for c in chans]
        is_loop = True
    else:
        cue = next(s for s in CUE_SPECS if s[0] == sid)
        fn, total = cue[1], cue[2]
        sr = SR_HI
        loop_s = total
        rng = random.Random(seed)
        chans = [finalize(c, sr, loop_s, 0.0, True, False) for c in fn(sr, rng, total)]
        is_loop = False
    path = os.path.join(OUT_DIR, sid + ".wav")
    size = write_wav(path, chans, sr)
    mono = [0.0] * len(chans[0])
    for ch in chans:
        for i, v in enumerate(ch):
            mono[i] += v
    pk = peak_of(mono)
    # 接缝体检：末帧 → 首帧 的跳变，除以全曲其余位置的最大逐样本跳变。
    # 滴答 / 列车这类按节拍对齐的声音，循环点恰好是下一拍的起始，跳变与其它拍点一样大，比值应 ≤ 1。
    steps = [abs(mono[i] - mono[i - 1]) for i in range(1, len(mono))]
    biggest = max(steps[:-1]) if len(steps) > 1 else 0.0
    seam = steps[-1] / biggest if biggest > 0 else 0.0
    return {
        "id": sid, "sampleRate": sr, "channels": len(chans), "seconds": round(loop_s, 3),
        "loop": is_loop, "bytes": size,
        "peakDb": round(db(pk), 2), "rmsDb": round(db(rms_of(mono)), 2),
        "windowRmsDb": round(db(window_rms(mono, sr)), 2), "seamRatio": round(seam, 3),
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="合成治愈睡眠的环境音素材")
    ap.add_argument("--only", default="", help="只生成这些 id（逗号分隔）")
    ap.add_argument("--list", action="store_true", help="只列出清单")
    ap.add_argument("--workers", type=int, default=max(1, (os.cpu_count() or 2) - 2))
    args = ap.parse_args()

    jobs = [(s[0], 1000 + i) for i, s in enumerate(SPECS)]
    jobs += [(s[0], 2000 + i) for i, s in enumerate(CUE_SPECS)]
    if args.only:
        wanted = set(s.strip() for s in args.only.split(",") if s.strip())
        jobs = [j for j in jobs if j[0] in wanted]
        missing = wanted - {j[0] for j in jobs}
        if missing:
            print("unknown id(s):", ", ".join(sorted(missing)), file=sys.stderr)
            return 2
    if args.list:
        for sid, _ in jobs:
            spec = next((s for s in SPECS if s[0] == sid), None)
            if spec is not None:
                print(f"{sid:18s} {spec[1]} Hz  loop {spec[2]:>5.1f}s  xf {spec[3]:.2f}s")
            else:
                cue = next(s for s in CUE_SPECS if s[0] == sid)
                print(f"{sid:18s} cue {cue[2]:.1f}s")
        print(f"{len(jobs)} files")
        return 0

    t0 = time.time()
    with ProcessPoolExecutor(max_workers=max(1, args.workers)) as pool:
        results = list(pool.map(build_one, jobs))
    results.sort(key=lambda r: r["id"])

    # manifest 与全量清单保持一致（--only 时也保留其余条目）
    manifest_path = os.path.join(OUT_DIR, "manifest.json")
    merged = {}
    if os.path.exists(manifest_path):
        try:
            with open(manifest_path, "r", encoding="utf-8") as f:
                for item in json.load(f).get("files", []):
                    merged[item["id"]] = item
        except (OSError, ValueError):
            pass
    for r in results:
        merged[r["id"]] = r
    order = [s[0] for s in SPECS] + [s[0] for s in CUE_SPECS]
    files = [merged[k] for k in order if k in merged]
    with open(manifest_path, "w", encoding="utf-8") as f:
        json.dump({"generatedBy": "scripts/gen-sounds.py", "files": files}, f, ensure_ascii=False, indent=2)
        f.write("\n")

    print(f"{'id':18s} {'sr':>6s} {'ch':>2s} {'sec':>6s} {'KB':>7s} {'peak':>6s} {'rms':>6s} {'wrms':>6s} seam")
    total_bytes = 0
    for r in results:
        total_bytes += r["bytes"]
        flag = "" if r["seamRatio"] <= 1.05 else "  <-- check seam"
        print(f"{r['id']:18s} {r['sampleRate']:>6d} {r['channels']:>2d} {r['seconds']:>6.1f} "
              f"{r['bytes'] / 1024:>7.0f} {r['peakDb']:>6.1f} {r['rmsDb']:>6.1f} {r['windowRmsDb']:>6.1f} "
              f"{r['seamRatio']:>5.2f}{flag}")
    print(f"{len(results)} files, {total_bytes / 1024 / 1024:.1f} MB, {time.time() - t0:.1f}s")
    return 0


if __name__ == "__main__":
    sys.exit(main())
