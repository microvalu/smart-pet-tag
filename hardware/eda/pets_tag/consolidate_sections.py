"""Merge every `sections/<name>.kicad_sch` into one sheet — no cross-section wires.

Cross-section connectivity comes for free: KiCad treats same-named
`(global_label ...)` instances as electrically connected without any
visible wire. The per-section schematics already carry such labels
(GND, V_USB, P1.00_LED1, …), so concatenating the sections on a single
large sheet — each section translated to its own grid cell — yields a
whole-board view where every "wire" between sections is just a pair of
matching labels. That's the "wrapping point" we lean on.

Output: `sections/pettag_all_sections.kicad_sch`. Tracked alongside the
per-section files. Re-generate with:

    cd hardware/eda
    uv run python -m pets_tag.consolidate_sections

This module is **purely textual** — it never invokes SKiDL. It reads
the existing per-section `.kicad_sch` files (the engineer-editable
source of truth) and emits a merged view. Edits to the per-section
files flow through automatically; the consolidated file is a derived
review document but is tracked in git so reviewers can diff it.
"""

from __future__ import annotations

import re
import uuid
from pathlib import Path


SECTIONS_DIR = Path(__file__).resolve().parent.parent / 'sections'
OUTPUT_NAME = 'pettag_all_sections.kicad_sch'

# 3×3 grid laid out by function:
#   power-in row    : supply, battery_sense, usb
#   compute row     : mcu (densest — pads the cell), imu, switches
#   io / debug row  : led, antenna, swd_header
#
# Order is (row-major) — i'th section goes into cell (i // COLS, i % COLS).
SECTION_ORDER = [
    'supply', 'battery_sense', 'usb',
    'mcu', 'imu', 'switches',
    'led', 'antenna', 'swd_header',
]
COLS = 3

# Human-readable title to draw on each section's surrounding box. The
# box is drawn from the section's translated bounding-box + padding so
# the title sits just outside the parts.
SECTION_TITLES = {
    'supply':        'SUPPLY — 3.3 V LDO + filtering',
    'battery_sense': 'BATTERY SENSE — 1:2 divider on VBAT',
    'usb':           'USB — Type-C receptacle + ESD',
    'mcu':           'MCU — nRF52840 + decoupling',
    'imu':           'IMU — MPU-6050 (I²C)',
    'switches':      'SWITCHES — wake / mode push-buttons',
    'led':           'STATUS LED — on P1.00',
    'antenna':       'ANTENNA — 2.4 GHz chip + π-match',
    'swd_header':    'SWD HEADER — 5-pin debug',
}

BOX_PADDING = 10.0   # mm — space between section content and its outer box
TITLE_HEIGHT = 6.0   # mm — gap above the box reserved for the title text
TITLE_TEXT_MM = 3.5  # mm — font size for the section title

# Cell size in mm. Sized to fit the densest section (MCU ≈ 262×205mm)
# with breathing room; smaller sections sit at the top-left of their cell.
CELL_W = 290.0
CELL_H = 230.0
MARGIN = 20.0  # page margin around the grid

# 'User' paper sized to fit the 3×3 grid plus margins. KiCad accepts
# `(paper "User" width height)` with millimetres; per-section files use
# "A4" but A4 is too small for the merged view. We don't use a named
# A-size + 'landscape' because some KiCad versions reject that on the
# top-level sheet.
PAPER_W = COLS * CELL_W + 2 * MARGIN
PAPER_H = 3 * CELL_H + 2 * MARGIN  # 3 rows in our layout


def fmt_num(v: float) -> str:
    """Format a number for KiCad — drop trailing zeros, no scientific."""
    if v == int(v):
        return str(int(v))
    return f'{v:.6f}'.rstrip('0').rstrip('.')


def find_balanced_block(text: str, start: int) -> int:
    """Return index *one past* the close-paren of the s-expression that
    begins at `text[start] == '('`. Skips parens inside double-quoted
    strings (KiCad property values can contain '(')."""
    assert text[start] == '('
    depth = 0
    in_str = False
    escape = False
    for j in range(start, len(text)):
        c = text[j]
        if escape:
            escape = False
            continue
        if in_str:
            if c == '\\':
                escape = True
            elif c == '"':
                in_str = False
            continue
        if c == '"':
            in_str = True
        elif c == '(':
            depth += 1
        elif c == ')':
            depth -= 1
            if depth == 0:
                return j + 1
    raise ValueError('unbalanced parens')


def iter_top_children(text: str):
    """Yield (key, block_text) for each immediate child of the outer
    `(kicad_sch ...)`. Each block_text is the *exact* substring, so
    formatting/quoting is preserved."""
    m = re.search(r'\(\s*kicad_sch\b', text)
    if not m:
        raise ValueError('not a kicad_sch file')
    pos = m.end()
    end_outer = find_balanced_block(text, m.start())
    while pos < end_outer - 1:
        while pos < end_outer - 1 and text[pos].isspace():
            pos += 1
        if pos >= end_outer - 1 or text[pos] != '(':
            break
        block_end = find_balanced_block(text, pos)
        block = text[pos:block_end]
        km = re.match(r'\(\s*([A-Za-z_][\w\.\-]*)', block)
        key = km.group(1) if km else ''
        yield key, block
        pos = block_end


def translate_world_coords(block: str, dx: float, dy: float) -> str:
    """Add (dx, dy) to every `(at X Y[ A])` and `(xy X Y)` inside `block`.

    Called only on body items (outside lib_symbols), so every coord here
    is a world-space coord — no relative coords inside symbol primitives
    to worry about.
    """
    def at_sub(m: re.Match) -> str:
        x = float(m.group(1)) + dx
        y = float(m.group(2)) + dy
        rest = m.group(3) or ''
        return f'(at {fmt_num(x)} {fmt_num(y)}{rest})'

    def xy_sub(m: re.Match) -> str:
        x = float(m.group(1)) + dx
        y = float(m.group(2)) + dy
        return f'(xy {fmt_num(x)} {fmt_num(y)})'

    block = re.sub(
        r'\(at\s+(-?[\d.]+)\s+(-?[\d.]+)((?:\s+-?[\d.]+)?)\s*\)',
        at_sub, block)
    block = re.sub(
        r'\(xy\s+(-?[\d.]+)\s+(-?[\d.]+)\s*\)',
        xy_sub, block)
    return block


_PATH_UUID_RE = re.compile(r'\(path\s+"/[0-9a-fA-F-]{36}"')


def rewrite_instance_paths(block: str, new_uuid: str) -> str:
    """Rewrite `(path "/<old-section-uuid>"` → `(path "/<new_uuid>"`
    so all symbol-instances resolve against the consolidated sheet
    rather than their original per-section sheet UUIDs."""
    return _PATH_UUID_RE.sub(f'(path "/{new_uuid}"', block)


def extract_lib_symbol_entries(lib_block: str):
    """Yield (name, entry_text) for each `(symbol "Name" ... )` inside
    a `(lib_symbols ...)` block."""
    m = re.match(r'\(\s*lib_symbols\b', lib_block)
    pos = m.end() if m else 1
    end = len(lib_block) - 1  # before the outer ')'
    while pos < end:
        while pos < end and lib_block[pos].isspace():
            pos += 1
        if pos >= end or lib_block[pos] != '(':
            break
        block_end = find_balanced_block(lib_block, pos)
        entry = lib_block[pos:block_end]
        nm = re.match(r'\(\s*symbol\s+"([^"]+)"', entry)
        if nm:
            yield nm.group(1), entry
        pos = block_end


def body_bbox(body_texts: list[str]) -> tuple[float, float, float, float]:
    """Bounding box (xmin, ymin, xmax, ymax) over every world-space
    `(at X Y …)` and `(xy X Y)` in the given body item texts."""
    pat = re.compile(r'\((?:at|xy)\s+(-?[\d.]+)\s+(-?[\d.]+)')
    xmin = ymin = float('inf')
    xmax = ymax = float('-inf')
    for txt in body_texts:
        for m in pat.finditer(txt):
            x = float(m.group(1)); y = float(m.group(2))
            if x < xmin: xmin = x
            if y < ymin: ymin = y
            if x > xmax: xmax = x
            if y > ymax: ymax = y
    return xmin, ymin, xmax, ymax


HEADER_KEYS = {
    'version', 'generator', 'generator_version',
    'uuid', 'paper', 'title_block', 'lib_symbols',
    'sheet_instances', 'symbol_instances',
}


def section_frame(name: str, x0: float, y0: float, x1: float, y1: float) -> str:
    """Return s-expression text for a polyline-box + text label that wrap
    the section's content. `(x0, y0)`–`(x1, y1)` is the translated content
    bbox; the box is drawn `BOX_PADDING` mm outside it and the title sits
    just above the top edge."""
    bx0 = x0 - BOX_PADDING
    by0 = y0 - BOX_PADDING
    bx1 = x1 + BOX_PADDING
    by1 = y1 + BOX_PADDING

    title = SECTION_TITLES.get(name, name.upper())
    label_x = bx0 + 2.0
    label_y = by0 - 1.5  # 1.5 mm above the box's top edge

    box_uuid = str(uuid.uuid4())
    text_uuid = str(uuid.uuid4())

    box = (
        '(polyline\n'
        '    (pts\n'
        f'      (xy {fmt_num(bx0)} {fmt_num(by0)})\n'
        f'      (xy {fmt_num(bx1)} {fmt_num(by0)})\n'
        f'      (xy {fmt_num(bx1)} {fmt_num(by1)})\n'
        f'      (xy {fmt_num(bx0)} {fmt_num(by1)})\n'
        f'      (xy {fmt_num(bx0)} {fmt_num(by0)})\n'
        '    )\n'
        '    (stroke (width 0.3) (type default))\n'
        '    (fill (type none))\n'
        f'    (uuid {box_uuid})\n'
        '  )'
    )
    text = (
        f'(text "{title}"\n'
        f'    (at {fmt_num(label_x)} {fmt_num(label_y)} 0)\n'
        '    (effects\n'
        f'      (font (size {fmt_num(TITLE_TEXT_MM)} {fmt_num(TITLE_TEXT_MM)}) (bold yes))\n'
        '      (justify left bottom)\n'
        '    )\n'
        f'    (uuid {text_uuid})\n'
        '  )'
    )
    return box + '\n  ' + text


def build() -> str:
    root_uuid = str(uuid.uuid4())
    merged_lib: dict[str, str] = {}
    out_body_blocks: list[str] = []

    for idx, name in enumerate(SECTION_ORDER):
        sch_file = SECTIONS_DIR / f'{name}.kicad_sch'
        if not sch_file.is_file():
            print(f'skip  {name} (no file)')
            continue

        text = sch_file.read_text()

        section_body: list[str] = []
        lib_block_text: str | None = None
        for key, block in iter_top_children(text):
            if key == 'lib_symbols':
                lib_block_text = block
            elif key in HEADER_KEYS:
                continue
            else:
                section_body.append(block)

        if lib_block_text:
            for symname, entry in extract_lib_symbol_entries(lib_block_text):
                # First definition wins; sections share Device:R, power:GND,
                # etc. and the definitions are identical across files.
                merged_lib.setdefault(symname, entry)

        # Compute the section's source bbox, then shift its top-left to
        # the grid cell assigned to this section. Reserve TITLE_HEIGHT
        # mm at the top of the cell for the section's title text.
        xmin, ymin, xmax, ymax = body_bbox(section_body)
        if xmin == float('inf'):
            continue  # empty section, nothing to place
        col = idx % COLS
        row = idx // COLS
        target_x = MARGIN + col * CELL_W + BOX_PADDING
        target_y = MARGIN + row * CELL_H + TITLE_HEIGHT + BOX_PADDING
        dx = target_x - xmin
        dy = target_y - ymin

        translated = [translate_world_coords(b, dx, dy) for b in section_body]
        translated = [rewrite_instance_paths(b, root_uuid) for b in translated]
        out_body_blocks.extend(translated)

        # Frame + title for the section — drawn around the translated bbox.
        out_body_blocks.append(section_frame(
            name, xmin + dx, ymin + dy, xmax + dx, ymax + dy))

    # Assemble the merged lib_symbols block.
    lib_entries = '\n    '.join(merged_lib[k] for k in sorted(merged_lib))

    title_block = (
        '(title_block\n'
        '    (title "Smart Pet Tag v2 — All Sections (Consolidated)")\n'
        '    (date "2026-05-16")\n'
        '    (rev "v2 (ECO #66 widened)")\n'
        '    (company "Smart Pet Tag")\n'
        '    (comment 1 "Auto-merged from sections/*.kicad_sch — '
        'each section sits in its own grid cell.")\n'
        '    (comment 2 "Cross-section nets connect via same-named '
        'global labels; no wires cross between cells.")\n'
        '    (comment 3 "Regenerate: uv run python -m '
        'pets_tag.consolidate_sections")\n'
        '    (comment 4 "Source: hardware/eda/pets_tag/'
        'consolidate_sections.py")\n'
        '  )'
    )

    out = (
        '(kicad_sch\n'
        '  (version 20230409)\n'
        '  (generator "skidl")\n'
        '  (generator_version "2.2.3")\n'
        f'  (uuid {root_uuid})\n'
        f'  (paper "User" {fmt_num(PAPER_W)} {fmt_num(PAPER_H)})\n'
        f'  {title_block}\n'
        f'  (lib_symbols\n    {lib_entries}\n  )\n'
        '  '
        + '\n  '.join(out_body_blocks)
        + '\n  (sheet_instances\n'
        '    (path "/"\n      (page "1")\n    )\n'
        '  )\n'
        ')\n'
    )
    return out


def main() -> None:
    out_path = SECTIONS_DIR / OUTPUT_NAME
    text = build()
    out_path.write_text(text)
    print(f'wrote {out_path}  ({out_path.stat().st_size:,} bytes)')


if __name__ == '__main__':
    main()
