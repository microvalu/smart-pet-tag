"""Shared output plumbing for the top-level entry scripts.

The entry scripts (`tag.py`, `pilot.py`) chdir into `build/` before
importing SKiDL — that keeps SKiDL's auto-named `<script>.erc` /
`<script>.log` from landing in the source directory, and means
generator outputs end up in `build/` too.

What lands in `build/` per run:

    build/<name>.net               ← KiCad netlist (authoritative)
    build/<name>_clustered.dot     ← Graphviz dot, clustered by subcircuit
                                     (rendered to PNG/SVG by render.sh)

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


def run_generators(build_dir: Path, name: str) -> None:
    """Run ERC, write the netlist, and emit the clustered dot diagram source.

    Caller must already be chdir'd into `build_dir`.
    """
    ERC()

    generate_netlist(file_=f'{name}.net')
    print(f'wrote {build_dir}/{name}.net')

    try:
        out = write_clustered_dot(build_dir, name)
        print(f'wrote {out}')
    except Exception as e:  # pragma: no cover
        print(f'skip  {build_dir}/{name}_clustered.dot  '
              f'({e.__class__.__name__}: {e})')
