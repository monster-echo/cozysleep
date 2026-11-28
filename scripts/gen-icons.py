#!/usr/bin/env python3
"""生成「治愈睡眠」应用图标（治愈 COZY 系列）。

设计规范（docs/design-system v1.1 §1）：治愈系列 = 云朵角标，位于图标右下 1/4；
治愈睡眠品牌色 = 夜蓝 #6C7BD9，产品符号 = 月牙。

产物（同时写入 AppScope 与 entry —— module.json5 的 $media:layered_image 解析到 entry
自己的 media 目录，只改 AppScope 不生效）：
  background.png / foreground.png   1024×1024 分层图标
  startIcon.png                      256×256 启动窗图标（两层合成 + 自带圆角）
  ic_brand_sleep.png                 192×192 应用内品牌标（设置页 / 隐私弹窗用）
  release/logo_1024.png              应用市场 1024 品牌图（release/ 已 gitignore）

用法：python3 scripts/gen-icons.py   （依赖 Pillow）
"""
from __future__ import annotations

import math
import os
import sys

from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP_MEDIA = os.path.join(ROOT, "AppScope", "resources", "base", "media")
ENTRY_MEDIA = os.path.join(ROOT, "entry", "src", "main", "resources", "base", "media")
RELEASE_DIR = os.path.join(ROOT, "release")

SIZE = 1024
SS = 4                      # 超采样倍数（抗锯齿）
W = SIZE * SS

NIGHT_LIGHT = (0x6F, 0x7D, 0xE0, 255)   # 夜蓝亮部
NIGHT = (0x4B, 0x58, 0xB2, 255)         # 品牌夜蓝
NIGHT_DEEP = (0x1B, 0x20, 0x44, 255)    # 深夜蓝黑
MOON = (0xF6, 0xEC, 0xD2, 255)          # 暖白月色（不用纯白）

WHITE = (255, 255, 255, 255)
CLOUD = (0x5B, 0x6A, 0xC7, 255)


def s(v: float) -> int:
    """设计坐标（1024 画布）→ 超采样画布坐标。"""
    return round(v * SS)


def lerp(a: int, b: int, t: float) -> int:
    return round(a + (b - a) * t)


def mix(c1, c2, t: float):
    t = max(0.0, min(1.0, t))
    return tuple(lerp(c1[i], c2[i], t) for i in range(4))


def linear_gradient(size: int, angle_deg: float = 135.0) -> Image.Image:
    """左上 → 右下的三段渐变（渐变是低频信号：小画布算完再放大）。"""
    n = 256
    img = Image.new("RGBA", (n, n))
    px = img.load()
    rad = math.radians(angle_deg)
    dx, dy = math.sin(rad), -math.cos(rad)
    half = (n - 1) / 2
    denom = abs(dx) * half + abs(dy) * half or 1.0
    for y in range(n):
        for x in range(n):
            t = ((x - half) * dx + (y - half) * dy + denom) / (2 * denom)
            if t <= 0.55:
                c = mix(NIGHT_LIGHT, NIGHT, t / 0.55)
            else:
                c = mix(NIGHT, NIGHT_DEEP, (t - 0.55) / 0.45)
            px[x, y] = c
    return img.resize((size, size), Image.BICUBIC)


def soft_glow(size: int, center, radius: float, color, peak_alpha: int) -> Image.Image:
    """柔和径向高光：先在低分辨率算 alpha 再放大。"""
    n = 128
    small = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    px = small.load()
    cx, cy, r = center[0] * n, center[1] * n, radius * n
    for y in range(n):
        for x in range(n):
            d = math.hypot(x + 0.5 - cx, y + 0.5 - cy)
            a = max(0.0, min(1.0, 1.0 - d / r))
            if a > 0:
                px[x, y] = (color[0], color[1], color[2], round(peak_alpha * a * a))
    return small.resize((size, size), Image.BICUBIC)


def build_background() -> Image.Image:
    bg = linear_gradient(W)
    bg.alpha_composite(soft_glow(W, (0.22, 0.18), 0.42, (0xB8, 0xC2, 0xF2), 120))
    return bg


def build_foreground() -> Image.Image:
    fg = Image.new("RGBA", (W, W), (0, 0, 0, 0))

    # 月牙：大圆减去偏移圆（阴影层再垫一层，做出厚度）
    big = Image.new("L", (W, W), 0)
    ImageDraw.Draw(big).ellipse([s(250), s(236), s(630), s(616)], fill=255)
    cut = Image.new("L", (W, W), 0)
    ImageDraw.Draw(cut).ellipse([s(330), s(176), s(686), s(532)], fill=255)

    moon = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    moon.paste(MOON, (0, 0), big)
    moon.paste((0, 0, 0, 0), (0, 0), cut)
    fg.alpha_composite(moon)

    # 几颗小星星
    d = ImageDraw.Draw(fg)
    for (cx, cy, r) in [(606, 214, 15), (688, 318, 10), (560, 150, 9), (700, 210, 6)]:
        d.ellipse([s(cx - r), s(cy - r), s(cx + r), s(cy + r)], fill=MOON)

    # 系列角标：右下 1/4 的白色圆角方 + 云朵
    d.rounded_rectangle([s(602), s(602), s(832), s(832)], radius=s(66), fill=WHITE)
    d.rounded_rectangle([s(650), s(742), s(784), s(772)], radius=s(15), fill=CLOUD)
    d.ellipse([s(662), s(700), s(716), s(754)], fill=CLOUD)
    d.ellipse([s(694), s(680), s(756), s(752)], fill=CLOUD)
    d.ellipse([s(736), s(704), s(784), s(752)], fill=CLOUD)
    return fg


def rounded_mask(size: int, radius_ratio: float) -> Image.Image:
    m = Image.new("L", (size, size), 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, size - 1, size - 1],
                                        radius=round(size * radius_ratio), fill=255)
    return m


def main() -> int:
    bg = build_background().resize((SIZE, SIZE), Image.LANCZOS)
    fg = build_foreground().resize((SIZE, SIZE), Image.LANCZOS)

    for media in (APP_MEDIA, ENTRY_MEDIA):
        os.makedirs(media, exist_ok=True)
        bg.convert("RGB").save(os.path.join(media, "background.png"))
        fg.save(os.path.join(media, "foreground.png"))
    os.makedirs(RELEASE_DIR, exist_ok=True)

    composed = Image.alpha_composite(bg, fg)
    icon = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    icon.paste(composed, (0, 0), rounded_mask(SIZE, 0.2225))
    icon.resize((256, 256), Image.LANCZOS).save(os.path.join(ENTRY_MEDIA, "startIcon.png"))
    icon.resize((192, 192), Image.LANCZOS).save(os.path.join(ENTRY_MEDIA, "ic_brand_sleep.png"))
    icon.save(os.path.join(RELEASE_DIR, "logo_1024.png"))
    print("icons written to", APP_MEDIA, "and", ENTRY_MEDIA)
    return 0


if __name__ == "__main__":
    sys.exit(main())
