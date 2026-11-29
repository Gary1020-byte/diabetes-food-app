#!/usr/bin/env python3
"""Extract the glyphs NutriAccess actually renders and build the bundled fonts.

The design contract (DESIGN.en.md §3) requires every font to be self-hosted and
every Chinese set to be subsetted "by actual glyph usage".  This script is the
reproducible source of that glyph set and of the font artefacts:

    extract   scan the app sources, write app/assets/fonts/glyphs-app.txt
    build     instance + subset the three families into .ttf (Flutter) and
              .woff2 (Web demo line); large Chinese sets are additionally
              split into unicode-range chunks for the Web
    verify    compare the glyph union with every weight's cmap
              (the missing-glyph report must be empty)

Two more sub-commands keep the two ends of the design system in step:
    css       print the @font-face block of app/assets/design_tokens.css
    tokens    compare the colour tokens of theme.dart and design_tokens.css
              (the parity report must be empty)

Usage (needs fonttools + brotli, e.g. the rk-rebuild fontenv venv):

    python scripts/extract_app_glyphs.py            # extract + build + verify
    python scripts/extract_app_glyphs.py extract
    python scripts/extract_app_glyphs.py build
    python scripts/extract_app_glyphs.py verify
    python scripts/extract_app_glyphs.py css
    python scripts/extract_app_glyphs.py tokens

Glyph sources (in priority order):
  1. app/lib/**/*.dart        — string literals (the UI copy) and the
                                Chinese characters inside them
  2. app/assets/data/*.json   — data driven copy (restaurant names, dish names)
  3. app/assets/config/*.yaml — goal labels and weight provenance notes
  4. a safety set             — full width punctuation, digits, latin,
                                box drawing and block elements

Nothing outside app/assets/fonts/ is written; the `css` and `tokens` sub-commands
only print.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
FONT_DIR = REPO_ROOT / "app" / "assets" / "fonts"
GLYPH_FILE = FONT_DIR / "glyphs-app.txt"

# --- font sources (local, already prepared on this machine) -------------------
FONT_SOURCES = {
    "Baloo 2": Path("/home/gary/orca/workspaces/rk-rebuild/fontsrc/Baloo2-var.ttf"),
    "Nunito": Path("/home/gary/orca/workspaces/rk-rebuild/fontsrc/Nunito-var.ttf"),
    "Noto Sans TC": Path(
        "/home/gary/videos/ai-agents-report/assets/fonts/NotoSansTC-var.ttf"
    ),
}

# family -> (file stem, [(weight, subfamily), ...])
FAMILIES = {
    "Baloo 2": ("Baloo2", [(700, "Bold"), (800, "ExtraBold")]),
    "Nunito": ("Nunito", [(400, "Regular"), (700, "Bold")]),
    "Noto Sans TC": (
        "NotoSansTC",
        [(400, "Regular"), (700, "Bold"), (900, "Black")],
    ),
}

# Latin coverage for Baloo 2 / Nunito: Basic Latin, Latin-1, the punctuation
# the app actually prints (– — ' ' " " … • ° ± × → ↑ ↓ ★ ☆ ● ○ ■ □ ✓ ✗).
LATIN_RANGES = (
    (0x0020, 0x007E),
    (0x00A0, 0x00FF),
    (0x2010, 0x2015),
    (0x2018, 0x201D),
    (0x2026, 0x2026),
    (0x2032, 0x2033),
    (0x2039, 0x203A),
    (0x2044, 0x2044),
    (0x2190, 0x2193),
    (0x2212, 0x2212),
    (0x2215, 0x2215),
    (0x25A0, 0x25CF),
    (0x2605, 0x2606),
    (0x2713, 0x2717),
)

# Safety set: full width punctuation, CJK symbols, digits, latin, blocks.
SAFETY_CHARS = (
    "　"
    "，。、；：？！"
    "「」『』（）〔〕【】〈〉《》"
    "・…—～－＿／＼｜＋＝％＃＠＆＊"
    "＋－×÷±≤≥≠≈∼"
    "°′″‰§¶©®™"
    "、。〃々〆〇〈〉《》「」『』【】〒"
    "！？｡｢｣､･"
    "“”‘’"
    "‹›«»"
    "–—―‑"
    "…"
    "←↑→↓↔"
    "★☆●○◆◇■□▲△▼▽◐◑◒◓"
    "✓✔✗✘×√"
    "─│┌┐└┘├┤┬┴┼"
    "░▒▓█▀▄▌▐■□"
    "₀₁₂₃₄₅₆₇₈₉"
    "一二三四五六七八九十百千萬億零"
    "．，"
    "％"
    "㎡"
)

# Characters that are rendered by the Latin fonts; they still stay in the
# Chinese subset so that the fallback chain never shows a tofu box.
ASCII_PRINTABLE = "".join(chr(c) for c in range(0x20, 0x7F))


# --------------------------------------------------------------------------- #
# extraction
# --------------------------------------------------------------------------- #
DART_STRING_RE = re.compile(
    r'(?P<raw>r)?(?P<q>\'\'\'|"""|"|\')(?P<body>(?:\\.|(?!\1).)*?)(?P=q)',
    re.DOTALL,
)


def dart_string_literals(text: str) -> list[str]:
    """Return the body of every Dart string literal in *text*."""
    out: list[str] = []
    for match in DART_STRING_RE.finditer(text):
        body = match.group("body")
        if match.group("raw"):
            out.append(body)
        else:
            body = re.sub(r"\\u\{([0-9A-Fa-f]+)\}", lambda m: chr(int(m.group(1), 16)), body)
            body = re.sub(r"\\u([0-9A-Fa-f]{4})", lambda m: chr(int(m.group(1), 16)), body)
            body = re.sub(r"\\[nrt]", " ", body)
            out.append(body)
    return out


def collect_dart_chars() -> set[str]:
    chars: set[str] = set()
    for path in sorted((REPO_ROOT / "app" / "lib").rglob("*.dart")):
        text = path.read_text(encoding="utf-8")
        for literal in dart_string_literals(text):
            chars.update(literal)
    return chars


def collect_data_chars() -> set[str]:
    """Characters of the data driven copy (restaurant / dish / ingredient names)."""
    chars: set[str] = set()
    for path in sorted((REPO_ROOT / "app" / "assets" / "data").glob("*.json")):
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except json.JSONDecodeError:
            continue
        chars.update(json.dumps(data, ensure_ascii=False))
    for path in sorted((REPO_ROOT / "app" / "assets" / "config").glob("*.yaml")):
        chars.update(path.read_text(encoding="utf-8"))
    return chars


def source_coverage(family: str) -> set[int]:
    """Code points the source font can actually draw."""
    from fontTools.ttLib import TTFont

    font = TTFont(str(FONT_SOURCES[family]))
    return set(font.getBestCmap().keys())


def glyph_universe() -> set[str]:
    """Every character the app may put on screen.

    Characters that no bundled font can draw are dropped: a request for a
    missing glyph would only produce a tofu box.
    """
    chars: set[str] = set()
    chars.update(collect_dart_chars())
    chars.update(collect_data_chars())
    chars.update(SAFETY_CHARS)
    chars.update(ASCII_PRINTABLE)
    # never ship control characters
    chars = {c for c in chars if ord(c) >= 0x20 and c not in "\x7f\u200b\u200c\u200d"}
    drawable = source_coverage("Noto Sans TC")
    return {c for c in chars if ord(c) < 0x80 or ord(c) in drawable}


def codepoints(chars: set[str]) -> list[int]:
    return sorted({ord(c) for c in chars})


def write_glyph_file(chars: set[str]) -> None:
    FONT_DIR.mkdir(parents=True, exist_ok=True)
    lines = sorted({c for c in chars if ord(c) > 0x7F})
    header = [
        "# NutriAccess AI — the Chinese glyphs the app actually renders.",
        "# Generated by scripts/extract_app_glyphs.py (extract).",
        "# Sources: app/lib/**/*.dart string literals, app/assets/data/*.json,",
        "#          app/assets/config/*.yaml, plus the safety set.",
        "# One character per line, sorted by code point.",
        "",
    ]
    GLYPH_FILE.write_text("\n".join(header + lines) + "\n", encoding="utf-8")


# --------------------------------------------------------------------------- #
# font building
# --------------------------------------------------------------------------- #
def latin_codepoints(family: str) -> list[int]:
    """The Latin subset of *family*: the wanted ranges the source can draw."""
    cps: set[int] = set()
    for lo, hi in LATIN_RANGES:
        cps.update(range(lo, hi + 1))
    return sorted(cps & source_coverage(family))


def build_family(
    family: str,
    stem: str,
    weights: list[tuple[int, str]],
    unicodes: list[int],
    chunk_limit: int = 58_000,
) -> list[dict]:
    """Instance, subset and write one .ttf plus one .woff2 per weight."""
    from fontTools import subset
    from fontTools.ttLib import TTFont
    from fontTools.varLib import instancer

    source = FONT_SOURCES[family]
    results: list[dict] = []
    for weight, subfamily in weights:
        font = TTFont(str(source))
        instancer.instantiateVariableFont(
            font, {"wght": weight}, inplace=True, updateFontNames=False
        )
        _set_names(font, family, subfamily, weight)
        font["OS/2"].usWeightClass = weight

        ttf = _subset(font, unicodes)
        ttf_path = FONT_DIR / f"{stem}-{weight}.ttf"
        ttf.save(str(ttf_path))
        ttf_bytes = ttf_path.stat().st_size

        woff = TTFont(str(ttf_path))
        woff.flavor = "woff2"
        woff_path = FONT_DIR / f"{stem}-{weight}.woff2"
        woff.save(str(woff_path))
        woff_bytes = woff_path.stat().st_size

        results.append(
            {
                "family": family,
                "weight": weight,
                "subfamily": subfamily,
                "ttf": ttf_path.name,
                "ttf_bytes": ttf_bytes,
                "woff2": woff_path.name,
                "woff2_bytes": woff_bytes,
                "glyphs": len(unicodes),
            }
        )

        if woff_bytes > chunk_limit:
            # Chinese sets are large: split the Web file into unicode-range
            # chunks so that every single file stays under the 60KB budget.
            for chunk in _chunk_web(TTFont, stem, weight, ttf_path, unicodes, chunk_limit):
                results.append(chunk)
    return results


def _subset(font, unicodes: list[int]):
    from fontTools import subset

    options = subset.Options()
    options.layout_features = ["kern", "liga", "ccmp", "locl", "mark", "mkmk"]
    options.name_IDs = ["*"]
    options.notdef_outline = True
    options.recalc_bounds = True
    options.drop_tables += ["DSIG"]
    subsetter = subset.Subsetter(options=options)
    subsetter.populate(unicodes=unicodes)
    subsetter.subset(font)
    return font


def _set_names(font, family: str, subfamily: str, weight: int) -> None:
    """Write the family / subfamily names without inventing a new family."""
    name = font["name"]
    postscript = family.replace(" ", "") + "-" + subfamily
    for platform, encoding, language in (
        (3, 1, 0x409),
        (1, 0, 0),
    ):
        name.setName(family, 1, platform, encoding, language)
        name.setName(subfamily, 2, platform, encoding, language)
        name.setName(f"{family} {subfamily}", 4, platform, encoding, language)
        name.setName(postscript, 6, platform, encoding, language)
        name.setName(family, 16, platform, encoding, language)
        name.setName(subfamily, 17, platform, encoding, language)


def _chunk_web(TTFont, stem: str, weight: int, ttf_path: Path, unicodes: list[int], limit: int):
    """Split one weight into unicode-range chunks under the size budget."""
    size = 400
    while size >= 40:
        chunks = _chunk_web_once(TTFont, stem, weight, ttf_path, unicodes, size, limit)
        if chunks is not None:
            return chunks
        size //= 2
    return []


def _chunk_web_once(TTFont, stem, weight, ttf_path, unicodes, size, limit):
    chunks: list[dict] = []
    index = 1
    for start in range(0, len(unicodes), size):
        piece = unicodes[start : start + size]
        font = TTFont(str(ttf_path))
        _subset(font, piece)
        path = FONT_DIR / f"{stem}-{weight}-{index}.woff2"
        font.flavor = "woff2"
        font.save(str(path))
        size_on_disk = path.stat().st_size
        if size_on_disk > limit:
            path.unlink()
            return None
        chunks.append(
            {
                "family": _family_of(stem),
                "weight": weight,
                "subfamily": _subfamily_of(weight),
                "woff2": path.name,
                "woff2_bytes": size_on_disk,
                "unicode_range": _unicode_range(piece),
                "glyphs": len(piece),
                "chunk": index,
            }
        )
        index += 1
    return chunks


def _family_of(stem: str) -> str:
    for family, (family_stem, _) in FAMILIES.items():
        if family_stem == stem:
            return family
    raise KeyError(stem)


def _subfamily_of(weight: int) -> str:
    for _, weights in FAMILIES.values():
        for w, sub in weights:
            if w == weight:
                return sub
    raise KeyError(weight)


def _unicode_range(piece: list[int]) -> str:
    """CSS unicode-range for a sorted codepoint list."""
    spans: list[str] = []
    start = prev = piece[0]
    for cp in piece[1:]:
        if cp == prev + 1:
            prev = cp
            continue
        spans.append(_span(start, prev))
        start = prev = cp
    spans.append(_span(start, prev))
    return ", ".join(spans)


def _span(lo: int, hi: int) -> str:
    if lo == hi:
        return f"U+{lo:04X}"
    return f"U+{lo:04X}-{hi:04X}"


# --------------------------------------------------------------------------- #
# verification
# --------------------------------------------------------------------------- #
def verify() -> int:
    """Every glyph of the union must exist in every weight's cmap.

    The Latin families are checked against the Latin subset list, the Chinese
    family against the whole glyph universe.  The report must be empty.
    """
    universe = glyph_universe()
    tc_wanted = sorted({ord(c) for c in universe if ord(c) > 0x7F})
    failures = 0
    for family, (stem, weights) in FAMILIES.items():
        wanted = latin_codepoints(family) if family != "Noto Sans TC" else tc_wanted
        for weight, _ in weights:
            path = FONT_DIR / f"{stem}-{weight}.ttf"
            if not path.exists():
                print(f"MISSING FILE {path.name}")
                failures += 1
                continue
            from fontTools.ttLib import TTFont

            font = TTFont(str(path))
            cmap = font.getBestCmap()
            missing = [cp for cp in wanted if cp not in cmap]
            print(
                f"{path.name}: cmap={len(cmap)} wanted={len(wanted)} "
                f"missing={len(missing)}"
                + (f" -> {[hex(cp) for cp in missing]}" if missing else " -> OK (no missing glyphs)")
            )
            failures += len(missing)
    print(f"missing-glyph failures: {failures}")
    return 0 if failures == 0 else 1


# --------------------------------------------------------------------------- #
# the Web token sheet
# --------------------------------------------------------------------------- #
# The CSS name of every Dart colour token.  One token, one name, one value on
# both sides — the parity check below compares them.
TOKEN_NAMES = {
    "DsColors.bg": "--bg",
    "DsColors.surface": "--surface",
    "DsColors.fg": "--fg",
    "DsColors.muted": "--muted",
    "DsColors.border": "--border",
    "DsColors.borderStrong": "--border-strong",
    "DsColors.accent": "--accent",
    "DsColors.accentSoft": "--accent-soft",
    "DsColors.accentDeep": "--accent-deep",
    "DsColors.surfaceSunk": "--surface-sunk",
    "DsColors.inkSoft": "--ink-soft",
    "DsColors.good": "--good",
    "DsColors.star": "--star",
    "DsColors.leaf": "--leaf",
    "DsColors.apricot": "--apricot",
    "DsColors.lilac": "--lilac",
    "DsColors.sky": "--sky",
    "DsColors.coral": "--coral",
    "DsColors.mapTone": "--map-tone",
    "DsColors.cta": "--cta",
    "DsColors.ctaHover": "--cta-hover",
    "DsColors.ctaActive": "--cta-active",
    "DsColors.onWhite": "--on-white",
    "DsLight.good": "--light-good",
    "DsLight.caution": "--light-caution",
    "DsLight.avoid": "--light-avoid",
    "DsLight.neutral": "--light-neutral",
    "DsSwitches.off": "--switch-off",
    "DsSwitches.on": "--switch-on",
}


def css_font_faces() -> str:
    """The @font-face block of the token sheet, generated from the fonts."""
    from fontTools.ttLib import TTFont

    out: list[str] = []
    for family, (stem, weights) in FAMILIES.items():
        for weight, _ in weights:
            chunks = sorted(FONT_DIR.glob(f"{stem}-{weight}-*.woff2"))
            if chunks:
                for path in chunks:
                    font = TTFont(str(path))
                    codes = sorted(font.getBestCmap().keys())
                    out.append(
                        "@font-face {\n"
                        f"  font-family: '{family}';\n"
                        f"  src: url('fonts/{path.name}') format('woff2'), "
                        f"url('assets/fonts/{path.name}') format('woff2');\n"
                        f"  font-weight: {weight};\n"
                        "  font-style: normal;\n"
                        f"  unicode-range: {_unicode_range(codes)};\n"
                        "  font-display: swap;\n"
                        "}"
                    )
                continue
            path = FONT_DIR / f"{stem}-{weight}.woff2"
            out.append(
                "@font-face {\n"
                f"  font-family: '{family}';\n"
                f"  src: url('fonts/{path.name}') format('woff2'), "
                f"url('assets/fonts/{path.name}') format('woff2');\n"
                f"  font-weight: {weight};\n"
                "  font-style: normal;\n"
                "  font-display: swap;\n"
                "}"
            )
    return "\n".join(out)


def dart_tokens() -> dict[str, str]:
    """The colour tokens of theme.dart, as CSS names."""
    text = (REPO_ROOT / "app" / "lib" / "ui" / "theme.dart").read_text(encoding="utf-8")
    values: dict[tuple[str, str], str] = {}
    aliases: list[tuple[str, str, str, str]] = []
    for class_name in ("DsColors", "DsLight", "DsSwitches"):
        block = re.search(
            rf"class {class_name} \{{(.*?)\n\}}", text, re.DOTALL
        )
        if block is None:
            continue
        body = block.group(1)
        for name, value in re.findall(
            r"static const Color (\w+) = Color\(0x([0-9A-Fa-f]{8})\);", body
        ):
            values[(class_name, name)] = "#" + value[2:].lower()
        for name, ref, ref_name in re.findall(
            r"static const Color (\w+) = (Ds\w+)\.(\w+);", body
        ):
            aliases.append((class_name, name, ref, ref_name))
    for class_name, name, ref, ref_name in aliases:
        value = values.get((ref, ref_name))
        if value is not None:
            values[(class_name, name)] = value
    tokens: dict[str, str] = {}
    for (class_name, name), value in values.items():
        key = f"{class_name}.{name}"
        if key in TOKEN_NAMES:
            tokens[TOKEN_NAMES[key]] = value
    return tokens


def css_tokens() -> dict[str, str]:
    """The colour tokens of the CSS token sheet."""
    path = REPO_ROOT / "app" / "assets" / "design_tokens.css"
    text = path.read_text(encoding="utf-8")
    tokens: dict[str, str] = {}
    for name, value in re.findall(r"^\s*(--[a-z0-9-]+):\s*(#[0-9a-fA-F]{6})\s*;", text, re.MULTILINE):
        tokens[name] = value.lower()
    return tokens


def check_tokens() -> int:
    """Every token must have the same value on both sides."""
    dart = dart_tokens()
    css = css_tokens()
    failures = 0
    print(f"{'token':<18}{'dart':<10}{'css':<10}result")
    for name in sorted(set(dart) | set(css)):
        left = dart.get(name, "-")
        right = css.get(name, "-")
        ok = left == right and left != "-"
        if not ok:
            failures += 1
        print(f"{name:<18}{left:<10}{right:<10}{'OK' if ok else 'MISMATCH'}")
    print(f"token parity failures: {failures}")
    return 0 if failures == 0 else 1


# --------------------------------------------------------------------------- #
def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "command",
        nargs="?",
        default="all",
        choices=["all", "extract", "build", "verify", "css", "tokens"],
    )
    args = parser.parse_args(argv)

    if args.command in ("all", "extract"):
        chars = glyph_universe()
        write_glyph_file(chars)
        cjk = {c for c in chars if ord(c) > 0x2E80}
        print(
            f"glyph universe: {len(chars)} characters "
            f"({len(cjk)} CJK) -> {GLYPH_FILE.relative_to(REPO_ROOT)}"
        )
        if args.command == "extract":
            return 0

    if args.command in ("all", "build"):
        universe = glyph_universe()
        tc_unicodes = codepoints(universe)
        for family, (stem, weights) in FAMILIES.items():
            unicodes = (
                tc_unicodes if family == "Noto Sans TC" else latin_codepoints(family)
            )
            for row in build_family(family, stem, weights, unicodes):
                if "ttf" in row:
                    print(
                        f"{row['ttf']}: {row['ttf_bytes']:,} B  "
                        f"{row['woff2']}: {row['woff2_bytes']:,} B  "
                        f"glyphs={row['glyphs']}"
                    )
                else:
                    print(
                        f"{row['woff2']}: {row['woff2_bytes']:,} B  "
                        f"glyphs={row['glyphs']}  chunk {row['chunk']}"
                    )
        if args.command == "build":
            return 0

    if args.command == "css":
        print(css_font_faces())
        return 0

    if args.command == "tokens":
        return check_tokens()

    return verify()


if __name__ == "__main__":
    sys.exit(main())
