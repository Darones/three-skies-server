#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Собирает контактный лист иконок магазина для приёмки: docs/qa-icons/sheet.png.

Запуск из корня проекта (после tools/RenderShopIcons.tscn):
    python tools/make_icon_sheet.py

Лист — тёмный, как карточки магазина в лобби: прозрачные WebP кладутся
на плашку #12161f, под каждой иконкой подпись со слагом и именем файла.
"""
from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
ICON_DIR = ROOT / "ui" / "shop" / "weapons"
OUT = ROOT / "docs" / "qa-icons" / "sheet.png"

WEAPONS = [
    "sword_2handed",
    "axe_2handed",
    "crossbow_2handed",
    "bow",
    "staff",
    "skeleton_blade",
    "skeleton_axe",
    "skeleton_staff",
    "skeleton_crossbow",
]
SHIELDS = [
    "shield_round",
    "shield_spikes",
    "shield_square",
    "shield_badge",
    "shield_round_barbarian",
    "skeleton_shield_large_a",
    "skeleton_shield_large_b",
    "skeleton_shield_small_a",
    "skeleton_shield_small_b",
]

CELL_W = 300
CELL_H = 330
ICON = 250
COLS = 6
PAD = 16
HEADER = 62
BG = (18, 22, 31)
PLATE = (26, 32, 44)
TEXT = (208, 218, 232)
DIM = (128, 142, 165)
ACCENT = (232, 168, 96)


def _font(size: int, bold: bool = False) -> ImageFont.FreeTypeFont:
    names = ["segoeuib.ttf", "arialbd.ttf"] if bold else ["segoeui.ttf", "arial.ttf"]
    for name in names:
        for base in (Path("C:/Windows/Fonts"), Path("/usr/share/fonts/truetype/dejavu")):
            path = base / name
            if path.exists():
                return ImageFont.truetype(str(path), size)
    return ImageFont.load_default()


def main() -> int:
    slugs = WEAPONS + SHIELDS
    missing = [s for s in slugs if not (ICON_DIR / f"{s}.webp").exists()]
    if missing:
        print("[sheet] нет иконок:", ", ".join(missing))
        return 1

    rows = (len(slugs) + COLS - 1) // COLS
    width = COLS * CELL_W + PAD
    height = HEADER + rows * CELL_H + PAD
    sheet = Image.new("RGB", (width, height), BG)
    draw = ImageDraw.Draw(sheet)

    title = _font(26, True)
    label = _font(17)
    sub = _font(14)
    draw.text((PAD + 4, 12), "Магазин: иконки оружия и щитов (паки KayKit)", font=title, fill=TEXT)
    draw.text(
        (PAD + 4, 40),
        "512×512, прозрачный фон, WebP q88 · ui/shop/weapons/ · рендер tools/RenderShopIcons.tscn",
        font=sub,
        fill=DIM,
    )

    for index, slug in enumerate(slugs):
        col = index % COLS
        row = index // COLS
        x = PAD + col * CELL_W
        y = HEADER + row * CELL_H
        draw.rounded_rectangle([x, y, x + CELL_W - 10, y + CELL_H - 10], radius=10, fill=PLATE)
        icon = Image.open(ICON_DIR / f"{slug}.webp").convert("RGBA")
        icon.thumbnail((ICON, ICON), Image.LANCZOS)
        sheet.paste(icon, (x + (CELL_W - 10 - icon.width) // 2, y + 8), icon)
        draw.text((x + 14, y + CELL_H - 56), slug, font=label, fill=TEXT)
        kind = "щит" if slug in SHIELDS else "оружие"
        draw.text((x + 14, y + CELL_H - 32), f"{slug}.webp · {kind}", font=sub, fill=DIM)
        if index < len(WEAPONS):
            draw.rectangle([x, y, x + 4, y + CELL_H - 10], fill=ACCENT)

    OUT.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(OUT, "PNG")
    print(f"[sheet] {OUT} {sheet.size[0]}x{sheet.size[1]} {OUT.stat().st_size} B, {len(slugs)} иконок")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
