"""Shared output plumbing for the top-level entry scripts.

The entry scripts (`tag.py`, `pilot.py`) chdir into
`build/.intermediates/` before importing SKiDL so its global logger's
`<script>.erc` / `<script>.log` / `<script>_sklib.py` land there instead
of cluttering the top of `build/`.

Output layout after a full run:

    build/
      kicad/                                ← point KiCad at this dir
        <name>.net                          ← netlist (import into PCBnew)
        sections/<sect>/<sect>.kicad_sch    ← per-section schematics
        sections/<sect>/<sect>.{pdf,svg}    ← exports of those schematics
      diagram_clustered.{svg,png}           ← topology overview (render.sh)
      smart_pet_tag_consolidated.pdf        ← multi-page review document
      .intermediates/                       ← hidden noise (.dot, .erc, .log)

Other SKiDL renderers (`generate_svg`, the flat `generate_dot`,
`generate_schematic`) are intentionally **not** called — they emit
junk (netlistsvg's `*.svg_skin.svg` + `*.svg.json` palettes, or
broken routings on dense circuits) that just clutters the build
directory without adding review value. The clustered dot diagram
covers topology review; the per-section auto-route covers schematic
review. See `pets_tag/per_section_schematic.py`.
"""

from __future__ import annotations

from pathlib import Path

from skidl import ERC, generate_netlist

from .clustered_dot import write_clustered_dot
from .intermediates import intermediates_dir


KICAD_DIR_NAME = 'kicad'


def kicad_dir(build_dir: Path) -> Path:
    """Return `build_dir/kicad/`, creating it if it doesn't exist."""
    d = build_dir / KICAD_DIR_NAME
    d.mkdir(parents=True, exist_ok=True)
    return d


def run_generators(build_dir: Path, name: str) -> None:
    """Run ERC, write the netlist, and emit the clustered dot diagram source.

    Caller must already be chdir'd into `intermediates_dir(build_dir)` so
    SKiDL's auto-named log files land there. The netlist is written to
    `build_dir/kicad/<name>.net` (where the engineer points KiCad), the
    dot file to `.intermediates/` (an intermediate fed to `render.sh`).
    """
    ERC()

    netlist = kicad_dir(build_dir) / f'{name}.net'
    generate_netlist(file_=str(netlist))
    print(f'wrote {netlist}')

    try:
        out = write_clustered_dot(intermediates_dir(build_dir), name)
        print(f'wrote {out}')
    except Exception as e:  # pragma: no cover
        print(f'skip  {name}_clustered.dot  '
              f'({e.__class__.__name__}: {e})')
