#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Проверяет набор иконок магазина: имена, 512×512, WebP, альфа, поля.

Запуск из корня проекта:
    python tools/check_icon_set.py

Код возврата 1, если чего-то не хватает или иконка обрезана по краю.
"""
from __future__ import annotations

import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
ICON_DIR = ROOT / "ui" / "shop" / "weapons"

# Ровно те имена, которые будет искать каталог магазина.
EXPECTED = [
    "sword_2handed",
    "axe_2handed",
    "crossbow_2handed",
    "bow",
    "staff",
    "skeleton_blade",
    "skeleton_axe",
    "skeleton_staff",
    "skeleton_crossbow",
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
MIN_MARGIN = 8  # px: иконка не должна липнуть к краю 512×512


def main() -> int:
    problems: list[str] = []
    print(f"{'file':34} {'size':9} {'mode':5} {'bbox':22} {'margin':6} {'KB':>6}")
    for slug in EXPECTED:
        path = ICON_DIR / f"{slug}.webp"
        if not path.exists():
            problems.append(f"нет файла {path.name}")
            print(f"{path.name:34} MISSING")
            continue
        with Image.open(path) as img:
            size = img.size
            fmt = img.format
            bbox = img.convert("RGBA").getchannel("A").getbbox()
        if bbox is None:
            problems.append(f"{path.name}: полностью прозрачная")
            print(f"{path.name:34} EMPTY")
            continue
        margin = min(bbox[0], bbox[1], size[0] - bbox[2], size[1] - bbox[3])
        print(
            f"{path.name:34} {str(size):9} {fmt or '?':5} {str(bbox):22} "
            f"{margin:6} {path.stat().st_size / 1024:6.1f}"
        )
        if size != (512, 512):
            problems.append(f"{path.name}: размер {size}, нужен 512×512")
        if fmt != "WEBP":
            problems.append(f"{path.name}: формат {fmt}, нужен WEBP")
        if margin < MIN_MARGIN:
            problems.append(f"{path.name}: поле {margin} px < {MIN_MARGIN} (обрезка)")

    extra = sorted(p.name for p in ICON_DIR.glob("*.webp") if p.stem not in EXPECTED)
    if extra:
        print("лишние webp в папке:", ", ".join(extra))
    print(f"icons={len(EXPECTED)} problems={len(problems)}")
    for problem in problems:
        print("  !", problem)
    return 0 if not problems else 1


if __name__ == "__main__":
    raise SystemExit(main())
