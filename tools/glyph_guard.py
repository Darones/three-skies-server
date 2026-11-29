"""Guard: UI strings must only use glyphs the bundled Philosopher font has.

The game ships a single display font (Philosopher). Anything outside its
coverage renders as a tofu square in every label, so symbols such as
U+25C6 BLACK DIAMOND, arrows, dingbats or emoji must never reach a UI string.

Usage:
    python tools/glyph_guard.py            # scan, exit 1 on findings
    python tools/glyph_guard.py --list     # same, plus the scanned files

Only real UI strings are checked: GDScript comments (`#`) and .tscn comment
lines are stripped first, and dev-only tooling (tools/, docs/, server/) is not
scanned. Supported punctuation stays allowed: ×  …  —  ·  №  ₽.
"""

from __future__ import annotations

import argparse
import sys
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

SCAN_DIRS = ("scripts", "scenes", "ui")
SCAN_SUFFIXES = {".gd", ".tscn", ".tres"}
SKIP_DIR_PARTS = {"tools", "docs", "addons", "server", "build", "backups", "art", "assets", "audio"}

# Ranges the font does not cover and that have no business in a label.
BLOCKED_RANGES: tuple[tuple[int, int], ...] = (
    (0x2190, 0x21FF),  # arrows
    (0x25A0, 0x25FF),  # geometric shapes (◆ ◇ ● ○ ■ ▲ ▼ …)
    (0x2600, 0x27BF),  # dingbats, checks, stars (✓ ✦ ⚔ …)
    (0x2B00, 0x2BFF),  # more arrows / stars
    (0x1F300, 0x1FFFF),  # emoji and pictographs
)

# Individually blocked chars outside those ranges.
BLOCKED_CHARS: dict[int, str] = {
    0x2212: "minus sign (use a hyphen)",
    0x2699: "gear",
    0xFE0F: "emoji variation selector",
}

# Kept for documentation/tests: these are supported by Philosopher.
ALLOWED_PUNCTUATION = "×…—·№₽"


@dataclass(frozen=True)
class Problem:
    path: Path
    line: int
    char: str

    @property
    def codepoint(self) -> int:
        return ord(self.char)

    def format(self, root: Path = ROOT) -> str:
        try:
            shown = self.path.relative_to(root)
        except ValueError:
            shown = self.path
        return "%s:%d: U+%04X '%s'" % (
            str(shown).replace("\\", "/"),
            self.line,
            self.codepoint,
            self.char,
        )


def _blocked_reason(codepoint: int) -> str | None:
    for low, high in BLOCKED_RANGES:
        if low <= codepoint <= high:
            return "outside U+%04X-U+%04X" % (low, high)
    return BLOCKED_CHARS.get(codepoint)


def _iter_files(root: Path) -> list[Path]:
    files: list[Path] = []
    for name in SCAN_DIRS:
        base = root / name
        if not base.is_dir():
            continue
        for path in sorted(base.rglob("*")):
            if not path.is_file() or path.suffix.lower() not in SCAN_SUFFIXES:
                continue
            if any(part in SKIP_DIR_PARTS for part in path.relative_to(root).parts):
                continue
            files.append(path)
    return files


def _split_code(line: str, quote: str) -> tuple[str, str]:
    """Return (code part, open-quote state) for one GDScript line.

    `quote` is "", "'", '"', or a triple-quote marker. Everything after an
    unquoted `#` is a comment and is dropped.
    """
    out: list[str] = []
    i = 0
    n = len(line)
    while i < n:
        ch = line[i]
        if quote:
            if len(quote) == 1:
                out.append(ch)
                if ch == "\\" and i + 1 < n:
                    out.append(line[i + 1])
                    i += 2
                    continue
                if ch == quote:
                    quote = ""
                i += 1
                continue
            if line.startswith(quote, i):
                out.append(quote)
                i += 3
                quote = ""
                continue
            out.append(ch)
            i += 1
            continue
        if ch in ("'", '"'):
            if line.startswith(ch * 3, i):
                quote = ch * 3
                out.append(quote)
                i += 3
                continue
            quote = ch
            out.append(ch)
            i += 1
            continue
        if ch == "#":
            break
        out.append(ch)
        i += 1
    return "".join(out), quote


def _scan_gd(path: Path) -> list[Problem]:
    problems: list[Problem] = []
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return problems
    quote = ""
    for number, raw in enumerate(text.splitlines(), 1):
        # A line that only opens/closes a docstring still needs the state kept.
        code, quote = _split_code(raw, quote)
        seen: set[int] = set()
        for ch in code:
            cp = ord(ch)
            if cp < 0x80 or cp in seen:
                continue
            if _blocked_reason(cp) is None:
                continue
            seen.add(cp)
            problems.append(Problem(path, number, ch))
    return problems


def _scan_tscn(path: Path) -> list[Problem]:
    problems: list[Problem] = []
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return problems
    for number, raw in enumerate(text.splitlines(), 1):
        stripped = raw.lstrip()
        if stripped.startswith(";") or stripped.startswith("#"):
            continue
        seen: set[int] = set()
        for ch in raw:
            cp = ord(ch)
            if cp < 0x80 or cp in seen:
                continue
            if _blocked_reason(cp) is None:
                continue
            seen.add(cp)
            problems.append(Problem(path, number, ch))
    return problems


def scan(root: Path = ROOT) -> list[Problem]:
    problems: list[Problem] = []
    for path in _iter_files(root):
        if path.suffix.lower() == ".gd":
            problems.extend(_scan_gd(path))
        else:
            problems.extend(_scan_tscn(path))
    return problems


def main(argv: list[str] | None = None) -> int:
    # Windows consoles default to cp1251/cp866 and would crash while printing
    # a blocked glyph; the guard must report, not raise.
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except (AttributeError, OSError):
        pass
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--root", default=str(ROOT), help="project root (default: repo)")
    parser.add_argument("--list", action="store_true", help="print the scanned files")
    args = parser.parse_args(argv)

    root = Path(args.root).resolve()
    if args.list:
        for path in _iter_files(root):
            print("SCAN", path.relative_to(root))
    problems = scan(root)
    for problem in problems:
        print(problem.format(root))
    if problems:
        print(
            "GLYPH_GUARD_FAIL: %d unsupported Philosopher glyph(s). "
            "Draw the shape instead of typing a symbol." % len(problems)
        )
        return 1
    print("GLYPH_GUARD_OK: no unsupported glyphs in UI strings")
    return 0


if __name__ == "__main__":
    sys.exit(main())
