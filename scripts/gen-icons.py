#!/usr/bin/env python3
"""从 AGC 商店图标生成治愈睡眠的桌面 / 启动 / 应用内品牌图标。

唯一素材：design/app-icon-appgallery.png（与 AppGallery 上架资料同一张图）。
应用安装后的图标必须与商店图标一致，所以这里不再单独绘制月牙。

产物（AppScope 与 entry 各一份，module.json5 的 $media:layered_image 解析到 entry）：
  background.png / foreground.png   1024×1024 分层图标
  startIcon.png                      256×256 启动窗图标
  ic_brand_sleep.png                 192×192 应用内品牌标

用法：python3 scripts/gen-icons.py   （依赖 Pillow）
"""
from __future__ import annotations

import os

from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP_MEDIA = os.path.join(ROOT, "AppScope", "resources", "base", "media")
ENTRY_MEDIA = os.path.join(ROOT, "entry", "src", "main", "resources", "base", "media")
SOURCE = os.path.join(ROOT, "design", "app-icon-appgallery.png")
SIZE = 1024
FG_SAFE = 900
RADIUS_RATIO = 13 / 44


def rounded(im: Image.Image, size: int) -> Image.Image:
    out = im.resize((size, size), Image.LANCZOS).convert("RGBA")
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, size - 1, size - 1), radius=int(size * RADIUS_RATIO), fill=255)
    out.putalpha(mask)
    return out


def main() -> None:
    src = Image.open(SOURCE).convert("RGB")
    icon = src.resize((SIZE, SIZE), Image.LANCZOS)
    icon = icon.filter(ImageFilter.UnsharpMask(radius=2, percent=70, threshold=2))
    background = Image.new("RGB", (SIZE, SIZE), src.getpixel((0, 0)))
    foreground = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    safe = icon.resize((FG_SAFE, FG_SAFE), Image.LANCZOS).convert("RGBA")
    foreground.alpha_composite(safe, ((SIZE - FG_SAFE) // 2, (SIZE - FG_SAFE) // 2))

    os.makedirs(APP_MEDIA, exist_ok=True)
    os.makedirs(ENTRY_MEDIA, exist_ok=True)
    for name, im in (("foreground.png", foreground), ("background.png", background)):
        im.save(os.path.join(APP_MEDIA, name))
        im.save(os.path.join(ENTRY_MEDIA, name))

    composed = background.convert("RGBA")
    composed.alpha_composite(foreground)
    rounded(composed, 256).save(os.path.join(ENTRY_MEDIA, "startIcon.png"))
    rounded(composed, 192).save(os.path.join(ENTRY_MEDIA, "ic_brand_sleep.png"))
    print("icons written to", APP_MEDIA, "and", ENTRY_MEDIA)


if __name__ == "__main__":
    main()
