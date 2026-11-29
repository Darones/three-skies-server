#!/usr/bin/env python3
"""Audit every character that reaches the game UI against the real cmap of the
fonts the UI actually loads.

Why: Godot draws a character that is absent from the FontFile as a tofu box.
Philosopher ships a small cmap (538 codepoints) and the project configures no
fallback chain, so any decorative glyph (diamonds, arrows, ticks, stars) has to
be checked against the TTF before it is put into a label.

What it does, with no Godot and no hardcoded character ranges:
  1. finds the UI fonts: project.godot theme -> Theme .tres -> FontFile .ttf/.otf,
     plus every res://*.ttf/.otf preloaded from game scripts;
  2. reads the fallback chain from the font .import files (fallbacks=[...]);
  3. reads the *runtime* fallback chain (FALLBACK_PATHS in scripts/ui_fonts.gd,
     the UiFonts autoload) and treats it as appended to every UI font, because
     that is what the game does at startup - without this step the audit would
     report glyphs the web build actually draws;
  4. extracts the strings that are shown in UI: string literals in game scripts
     (comments and log calls skipped) and text-ish properties in .tscn/.tres;
  5. checks each character against the effective cmap of every font in the
     chain: the font's own cmap plus the runtime fallbacks'.

Usage:
    python tools/font_coverage_audit.py
    python tools/font_coverage_audit.py --fix-report
    python tools/font_coverage_audit.py --all          # also tools/, addons/, server/
    python tools/font_coverage_audit.py --strict       # also fail on partly covered

Exit code: 0 when every UI character is covered by the font chain, 1 otherwise.
"""

from __future__ import annotations

import argparse
import os
import re
import sys
from collections import defaultdict, OrderedDict

try:
    from fontTools.ttLib import TTFont, TTLibError
except ImportError:  # pragma: no cover - guidance path
    sys.stderr.write(
        "ERROR: fontTools is not installed.\n"
        "Install it with:\n"
        "    python -m pip install fonttools\n"
    )
    raise SystemExit(2)

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

FONT_EXTS = (".ttf", ".otf", ".woff", ".woff2")

# Autoload that appends a symbol-font fallback chain to every UI font at startup.
UI_FONT_SCRIPT = os.path.join("scripts", "ui_fonts.gd")

# Directories never scanned for UI text (vendored, generated, archival).
SKIP_DIRS = {
    ".godot", ".git", ".gigacode", ".gigacode_vsc", ".claude", ".summer",
    "docs", "backups", "build", "generated_images", "ui_shots", "perf_logs",
    "godot-mcp-toolkit-src", "node_modules", "__pycache__",
}
# Extra directories that hold non-shipping code / diagnostics.
NON_GAME_DIRS = {"tools", "addons", "server", "tests"}

# Scene/resource properties that end up as visible text.
UI_PROPS = {
    "text", "tooltip_text", "placeholder_text", "items", "title",
    "hint_tooltip", "bbcode_text", "script_string",
}

# Calls whose string arguments are logs, not UI.
LOG_CALLS = (
    "print", "printt", "prints", "printraw", "printerr", "print_debug",
    "print_stack", "push_warning", "push_error", "push_log", "assert",
)
LOG_CALL_RE = re.compile(
    r"^\s*(?:%s)\s*\(" % "|".join(re.escape(c) for c in LOG_CALLS)
)

# Decorative glyphs the UI is expected to draw through the fallback chain.
# The runtime chain is checked against this list with --required so a font swap
# cannot silently reintroduce tofu squares in the web build.
REQUIRED_GLYPHS = (
    "→←↑↓↔"      # arrows
    "★☆"         # stars
    "◆◇■□▲▼▶◀"   # geometric shapes
    "●○"         # filled/hollow circles
    "✓✔✗✕"       # ticks and crosses
    "⚠"          # warning
    "≤≥≈−"       # math
)

ASSET_PATH_RE = re.compile(
    r"^(?:res|user|root)://|"
    r"^(?:[\w./-]+)\.(?:gd|tscn|tres|ttf|otf|png|jpg|jpeg|webp|svg|"
    r"ogg|wav|mp3|glb|gltf|res|import|json|cfg|godot)$",
    re.IGNORECASE,
)

_ESCAPES = {"n": "\n", "t": "\t", "r": "\r", "0": "\0", "\\": "\\",
            '"': '"', "'": "'", "a": "\a", "b": "\b", "f": "\f", "v": "\v"}


def unescape(raw: str) -> str:
    """Decode Godot/Python-ish escapes so cmap lookups see the real codepoint."""
    out = []
    i = 0
    n = len(raw)
    while i < n:
        ch = raw[i]
        if ch != "\\" or i + 1 >= n:
            out.append(ch)
            i += 1
            continue
        nxt = raw[i + 1]
        if nxt == "u" and i + 6 <= n:
            try:
                out.append(chr(int(raw[i + 2:i + 6], 16)))
                i += 6
                continue
            except ValueError:
                pass
        if nxt == "U" and i + 10 <= n:
            try:
                out.append(chr(int(raw[i + 2:i + 10], 16)))
                i += 10
                continue
            except ValueError:
                pass
        if nxt == "x" and i + 4 <= n:
            try:
                out.append(chr(int(raw[i + 2:i + 4], 16)))
                i += 4
                continue
            except ValueError:
                pass
        out.append(_ESCAPES.get(nxt, nxt))
        i += 2
    return "".join(out)


# --------------------------------------------------------------------------- #
# Fonts
# --------------------------------------------------------------------------- #

def rel(path: str) -> str:
    return os.path.relpath(path, PROJECT_ROOT).replace("\\", "/")


def to_path(res_path: str) -> str:
    """res://scripts/x.gd -> absolute Windows-friendly path."""
    if res_path.startswith("res://"):
        return os.path.join(PROJECT_ROOT, res_path[len("res://"):].replace("/", os.sep))
    return res_path


FONT_REF_RE = re.compile(
    r'(?:path\s*=\s*"|preload\(\s*"|load\(\s*")'
    r'((?:res://)[^"\']+?\.(?:ttf|otf|woff2?))"',
    re.IGNORECASE,
)


def _iter_files(roots, exts, include_non_game):
    for root in roots:
        root = os.path.join(PROJECT_ROOT, root)
        if not os.path.exists(root):
            continue
        for dirpath, dirnames, filenames in os.walk(root):
            dirnames[:] = [
                d for d in dirnames
                if d not in SKIP_DIRS
                and (include_non_game or d not in NON_GAME_DIRS
                     or os.path.abspath(dirpath) != PROJECT_ROOT)
            ]
            for name in filenames:
                if name.endswith(exts):
                    yield os.path.join(dirpath, name)


def find_font_refs(include_non_game: bool):
    """All res:// font references with the place they were found."""
    refs = OrderedDict()
    sources = _iter_files(["."], (".gd", ".tscn", ".tres", ".godot"),
                          include_non_game)
    for path in sources:
        try:
            text = open(path, encoding="utf-8-sig", errors="replace").read()
        except OSError:
            continue
        for match in FONT_REF_RE.finditer(text):
            line = text.count("\n", 0, match.start()) + 1
            refs.setdefault(match.group(1), []).append(f"{rel(path)}:{line}")
    return refs


def read_fallbacks(font_path: str):
    """Fallbacks configured in the .import file (Godot stores them there)."""
    import_file = font_path + ".import"
    if not os.path.exists(import_file):
        return []
    try:
        text = open(import_file, encoding="utf-8-sig", errors="replace").read()
    except OSError:
        return []
    # Godot writes fallbacks=["res://a.ttf", "res://b.ttf"] (sometimes wrapped
    # over several lines), or null when the chain is empty.
    match = re.search(r"^fallbacks\s*=\s*(\[.*?\]|null|\"\")\s*$", text,
                      re.MULTILINE | re.DOTALL)
    if not match:
        return []
    value = match.group(1).strip()
    if value in ("[]", "null", '""'):
        return []
    return re.findall(r'"(res://[^"]+)"', value)


def runtime_fallback_chain():
    """The chain scripts/ui_fonts.gd (UiFonts autoload) appends at runtime.

    The autoload mutates the cached FontFile instances, so *every* UI font ends
    up with these fallbacks - including the ones that only exist as a
    preload() in a script, and in the web export where there are no system fonts.
    """
    script = os.path.join(PROJECT_ROOT, UI_FONT_SCRIPT)
    if not os.path.exists(script):
        return []
    try:
        text = open(script, encoding="utf-8-sig", errors="replace").read()
    except OSError:
        return []
    block = re.search(r"^const\s+FALLBACK_PATHS\b[^=]*=\s*\[(.*?)\]", text,
                      re.MULTILINE | re.DOTALL)
    if not block:
        return []
    chain = []
    for match in re.finditer(r'"(res://[^"]+\.(?:ttf|otf|woff2?))"',
                             block.group(1), re.IGNORECASE):
        if match.group(1) not in chain:
            chain.append(match.group(1))
    return chain


def theme_default_font():
    """project.godot theme/custom -> Theme .tres default_font."""
    project = os.path.join(PROJECT_ROOT, "project.godot")
    theme_path = None
    if os.path.exists(project):
        text = open(project, encoding="utf-8-sig", errors="replace").read()
        match = re.search(r'^theme/custom\s*=\s*"([^"]+)"', text, re.MULTILINE)
        if match:
            theme_path = match.group(1)
    chain = []
    if theme_path:
        theme_file = to_path(theme_path)
        if os.path.exists(theme_file):
            tres = open(theme_file, encoding="utf-8-sig", errors="replace").read()
            for m in re.finditer(r'^default_font\s*=\s*ExtResource\("([^"]+)"\)',
                                 tres, re.MULTILINE):
                ext = re.search(
                    r'\[ext_resource[^\]]*?id="%s"[^\]]*?path="([^"]+)"|'
                    r'\[ext_resource[^\]]*?path="([^"]+)"[^\]]*?id="%s"'
                    % (re.escape(m.group(1)), re.escape(m.group(1))),
                    tres)
                if ext:
                    chain.append(ext.group(1) or ext.group(2))
    return theme_path, chain


def load_cmap(font_path: str):
    try:
        font = TTFont(font_path, fontNumber=0, lazy=True)
    except (TTLibError, OSError) as exc:
        sys.stderr.write(f"WARNING: cannot read {rel(font_path)}: {exc}\n")
        return None
    try:
        codepoints = set()
        for table in font["cmap"].tables:
            codepoints |= set(table.cmap.keys())
        return codepoints
    finally:
        font.close()


# --------------------------------------------------------------------------- #
# Text extraction
# --------------------------------------------------------------------------- #

def iter_string_literals(line: str):
    """Yield raw literal bodies in one source line, skipping # comments."""
    i, n = 0, len(line)
    while i < n:
        ch = line[i]
        if ch == "#":
            return
        if ch in "\"'":
            quote = ch
            i += 1
            start = i
            buf = []
            while i < n:
                c = line[i]
                if c == "\\" and i + 1 < n:
                    buf.append(line[i:i + 2])
                    i += 2
                    continue
                if c == quote:
                    yield "".join(buf) if buf else line[start:i]
                    i += 1
                    break
                buf.append(c)
                i += 1
            else:
                # Unterminated (multi-line literal): take the rest.
                yield "".join(buf)
                return
            continue
        i += 1


def gd_ui_strings(path: str):
    """(line_no, decoded_string) for string literals that can reach the UI."""
    try:
        text = open(path, encoding="utf-8-sig", errors="replace").read()
    except OSError:
        return
    for line_no, line in enumerate(text.splitlines(), 1):
        stripped = line.lstrip()
        if stripped.startswith("#"):
            continue
        if LOG_CALL_RE.match(line):
            continue
        for raw in iter_string_literals(line):
            value = unescape(raw)
            if not value:
                continue
            if ASSET_PATH_RE.match(value.strip()):
                continue
            # Pure format/pattern strings carry no glyphs of their own.
            if all(c in "%sdfx+-,.0123456789 " for c in value):
                continue
            yield line_no, value


TSCN_PROP_RE = re.compile(r'^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.+)$')


def tscn_ui_strings(path: str):
    try:
        text = open(path, encoding="utf-8-sig", errors="replace").read()
    except OSError:
        return
    for line_no, line in enumerate(text.splitlines(), 1):
        stripped = line.lstrip()
        if stripped.startswith(("#", ";")):
            continue
        match = TSCN_PROP_RE.match(line)
        if not match or match.group(1) not in UI_PROPS:
            continue
        for raw in iter_string_literals(match.group(2)):
            value = unescape(raw)
            if value and not ASSET_PATH_RE.match(value.strip()):
                yield line_no, value


def collect_ui_text(include_non_game: bool):
    """Yield (file, line, char) for every character that can hit the UI."""
    roots = ["scripts", "scenes", "ui", "assets"]
    if include_non_game:
        roots += sorted(NON_GAME_DIRS)
    for root in roots:
        for path in _iter_files([root], (".gd", ".tscn", ".tres"),
                                include_non_game):
            reader = gd_ui_strings if path.endswith(".gd") else tscn_ui_strings
            for line_no, value in reader(path):
                for ch in value:
                    yield rel(path), line_no, ch


# --------------------------------------------------------------------------- #
# Main
# --------------------------------------------------------------------------- #

def is_printable_glyph(ch: str) -> bool:
    if ch in "\n\t\r\0\ufeff":
        return False
    return not (0xD800 <= ord(ch) <= 0xDFFF)


def build_chains(include_non_game: bool):
    """(theme_res, chains, runtime) - each chain entry is one UI font.

    A chain entry is (res_path, abs_path, effective_cps, import_fallbacks),
    where effective_cps is the font's own cmap plus every runtime fallback the
    UiFonts autoload appends to it. `runtime` is [(res_path, codepoints)] for
    the fallback fonts themselves, used only for the report header.
    """
    theme_res, theme_chain = theme_default_font()
    refs = find_font_refs(include_non_game)

    runtime = []
    runtime_union = set()
    for res_path in runtime_fallback_chain():
        abs_path = to_path(res_path)
        if not os.path.exists(abs_path):
            sys.stderr.write(f"WARNING: runtime fallback not on disk: {res_path}\n")
            continue
        cps = load_cmap(abs_path)
        if cps is not None:
            runtime.append((res_path, cps))
            runtime_union |= cps

    chains = []
    seen = set()

    def add(res_path, extra=()):
        if res_path in seen:
            return
        seen.add(res_path)
        abs_path = to_path(res_path)
        if not os.path.exists(abs_path):
            sys.stderr.write(f"WARNING: font not on disk: {res_path}\n")
            return
        cps = load_cmap(abs_path)
        if cps is not None:
            chains.append((res_path, abs_path, cps | runtime_union, list(extra)))

    # The theme font plus whatever fallbacks it declares is the real chain.
    for res_path in theme_chain:
        abs_path = to_path(res_path)
        own = load_cmap(abs_path) if os.path.exists(abs_path) else None
        chain_fallbacks = read_fallbacks(abs_path)
        if own is not None:
            chains.append((res_path, abs_path, own | runtime_union,
                           chain_fallbacks))
            seen.add(res_path)
            for fb in chain_fallbacks:
                add(fb)
    # Any other font the scripts load explicitly (bold variants etc.).
    for res_path in refs:
        add(res_path)
    return theme_res, chains, runtime


def main(argv=None):
    global PROJECT_ROOT
    parser = argparse.ArgumentParser(
        description="Check UI text against the real cmap of the UI fonts.")
    parser.add_argument("--fix-report", action="store_true",
                        help="summary per character: how often and where")
    parser.add_argument("--all", action="store_true",
                        help="also scan tools/, addons/, server/, tests/")
    parser.add_argument("--strict", action="store_true",
                        help="fail when a glyph is missing from some fonts of "
                             "the chain, not only from all of them")
    parser.add_argument("--required", action="store_true",
                        help="also fail when a REQUIRED_GLYPHS symbol is not "
                             "covered by any font of the chain")
    parser.add_argument("--root", default=PROJECT_ROOT,
                        help="project root (default: parent of this script)")
    args = parser.parse_args(argv)

    PROJECT_ROOT = os.path.abspath(args.root)

    theme_res, chains, runtime = build_chains(args.all)
    if not chains:
        sys.stderr.write("ERROR: no UI font found "
                         "(project.godot theme/custom or preload(\"res://*.ttf\")).\n")
        return 2

    print(f"project: {PROJECT_ROOT}")
    print(f"theme:   {theme_res or '<none>'}")
    if runtime:
        total = len(set().union(*(c for _, c in runtime)))
        names = ", ".join(r.rsplit("/", 1)[-1] for r, _ in runtime)
        print(f"runtime fallbacks (scripts/ui_fonts.gd): {names} "
              f"({total} codepoints, appended to every UI font)")
    else:
        print("runtime fallbacks (scripts/ui_fonts.gd): none - "
              "the web build will draw tofu for glyphs outside the font")
    for res_path, abs_path, cps, fallbacks in chains:
        fb = ", ".join(fallbacks) if fallbacks else "none"
        print(f"font:    {res_path}  ({len(cps)} codepoints in the full chain, "
              f"import fallbacks: {fb})")
    sizes = {len(c) for _, _, c, _ in chains}
    if len(sizes) > 1:
        print("note:    fonts of the chain have different coverage; "
              "characters are checked per font.")
    print()

    # Which fonts have each character.
    coverage = defaultdict(dict)   # char -> {res_path: bool}
    occurrences = defaultdict(list)  # char -> [(file, line)]
    for file_name, line_no, ch in collect_ui_text(args.all):
        if not is_printable_glyph(ch):
            continue
        occurrences[ch].append((file_name, line_no))
        if ch not in coverage:
            for res_path, _, cps, _ in chains:
                coverage[ch][res_path] = ord(ch) in cps

    def font_label(res_path):
        return res_path.rsplit("/", 1)[-1]

    full_missing = defaultdict(list)
    partial_missing = defaultdict(list)
    for ch, places in occurrences.items():
        have = coverage[ch]
        if not any(have.values()):
            full_missing[ch].extend(places)
        elif not all(have.values()):
            partial_missing[ch].extend(places)

    # ---- detailed listing -------------------------------------------------
    for ch in sorted(full_missing, key=lambda c: (ord(c), full_missing[c])):
        seen = set()
        for file_name, line_no in sorted(set(full_missing[ch])):
            seen.add((file_name, line_no))
            print(f"{file_name}:{line_no}: U+{ord(ch):04X} {ch!r} "
                  f"missing in {', '.join(font_label(r) for r in coverage[ch])}")

    for ch in sorted(partial_missing, key=lambda c: (ord(c), partial_missing[c])):
        where_ok = [font_label(r) for r, ok in coverage[ch].items() if ok]
        where_no = [font_label(r) for r, ok in coverage[ch].items() if not ok]
        for file_name, line_no in sorted(set(partial_missing[ch])):
            print(f"{file_name}:{line_no}: U+{ord(ch):04X} {ch!r} "
                  f"missing in {', '.join(where_no)} (present in "
                  f"{', '.join(where_ok)})")

    # ---- summary ----------------------------------------------------------
    hidden = "" if args.all else " (tools/, addons/, server/ not scanned)"
    print()
    print(f"unique characters in UI text: {len(occurrences)}")
    print(f"missing from every UI font:   {len(full_missing)}"
          f"  -> {sum(len(v) for v in full_missing.values())} place(s){hidden}")
    print(f"missing from part of chain:   {len(partial_missing)}"
          f"  -> {sum(len(v) for v in partial_missing.values())} place(s)")

    required_missing = []
    if args.required:
        union = set()
        for _, _, cps, _ in chains:
            union |= cps
        required_missing = [ch for ch in REQUIRED_GLYPHS if ord(ch) not in union]
        print()
        print(f"required decorative glyphs: {len(REQUIRED_GLYPHS)}"
              f"  -> {len(required_missing)} not covered")
        if required_missing:
            print("  missing: " + " ".join(f"{ch} (U+{ord(ch):04X})"
                                           for ch in required_missing))

    if args.fix_report:
        print()
        if not full_missing and not partial_missing:
            print("fix report: nothing to fix")
        else:
            print("fix report (character -> uses, files):")
            merged = {}
            for ch, places in full_missing.items():
                merged[ch] = (places, "ALL")
            for ch, places in partial_missing.items():
                merged[ch] = (places, "PARTIAL")
            for ch in sorted(merged, key=lambda c: (-len(merged[c][0]), ord(c))):
                places, kind = merged[ch]
                files = sorted({p[0] for p in places})
                print(f"  U+{ord(ch):04X} {ch!r:4} {len(places):3}x  {kind:7} "
                      f"{'; '.join(files)}")

    if full_missing or (args.strict and partial_missing) or required_missing:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
