"""Consolidate per-section PDFs into one multi-page review document.

Run after `per_section_schematic.py` has populated
`build/.intermediates/sections/<name>/<name>.pdf` (kicad-cli exports).
The per-section PDFs are intermediates — user-facing `kicad/sections/<name>/`
only holds the `.kicad_sch` itself; the rendered PDF is consumed here
and not surfaced separately.

The consolidated PDF is one page per schematic section (each section's
title block makes it self-contained), preceded by a one-page overview
showing the clustered topology diagram. Engineers can scroll through
the whole design as a single document instead of opening 9 files.

Output: `build/smart_pet_tag_consolidated.pdf` (top of `build/`, not
inside `kicad/`, because the consolidated PDF is a review artifact
and not something you'd import back into KiCad).
"""

from __future__ import annotations

import shutil
import subprocess
from pathlib import Path

from pypdf import PdfWriter

from .intermediates import intermediates_dir
from .title_block import SECTION_TITLES


# Order pages so power flows top-to-bottom in the document. The first
# four blocks form the supply chain (cell → MCU); the rest are the
# functional blocks hanging off VDDH / the MCU.
SECTION_ORDER = (
    'supply',
    'battery_sense',
    'mcu',
    'imu',
    'usb',
    'switches',
    'led',
    'antenna',
    'swd_header',
)

OVERVIEW_SOURCE = 'diagram_clustered.png'   # produced by render.sh
OUTPUT_NAME = 'smart_pet_tag_consolidated.pdf'


def _overview_to_pdf(build_dir: Path) -> Path | None:
    """Convert the clustered-diagram PNG into a single-page PDF for the cover.

    The intermediate PDF lands in `build/.intermediates/` so the
    final `smart_pet_tag_consolidated.pdf` is the only PDF the user
    sees at the top of `build/`.
    """
    png = build_dir / OVERVIEW_SOURCE
    if not png.is_file():
        return None
    pdf = intermediates_dir(build_dir) / 'diagram_clustered.pdf'
    # macOS `sips` ships system-wide; cross-platform fallback below.
    try:
        subprocess.run(
            ['sips', '-s', 'format', 'pdf', str(png), '--out', str(pdf)],
            check=True, capture_output=True, timeout=30,
        )
        return pdf
    except (FileNotFoundError, subprocess.CalledProcessError, subprocess.TimeoutExpired):
        return None


def consolidate(build_dir: Path) -> Path | None:
    """Merge per-section PDFs (+ optional overview) into one multi-page PDF."""
    sections_pdf_dir = intermediates_dir(build_dir) / 'sections'
    if not sections_pdf_dir.is_dir():
        print('skip  consolidate (no build/.intermediates/sections/ yet — run per_section_schematic first)')
        return None

    writer = PdfWriter()

    overview = _overview_to_pdf(build_dir)
    if overview is not None:
        writer.append(str(overview), outline_item='Overview — section topology')

    found_any = False
    for name in SECTION_ORDER:
        sect_pdf = sections_pdf_dir / name / f'{name}.pdf'
        if not sect_pdf.is_file():
            print(f'skip  {name} (no {sect_pdf.name})')
            continue
        title = SECTION_TITLES.get(name, name.upper())
        writer.append(str(sect_pdf), outline_item=title)
        found_any = True

    if not found_any:
        print('skip  consolidate (no per-section PDFs found)')
        return None

    out = build_dir / OUTPUT_NAME
    with out.open('wb') as f:
        writer.write(f)
    writer.close()
    print(f'wrote {out}  ({len(SECTION_ORDER) + (1 if overview else 0)} pages with outline)')
    return out


def main() -> None:
    build_dir = Path(__file__).resolve().parent.parent / 'build'
    consolidate(build_dir)


if __name__ == '__main__':
    main()
