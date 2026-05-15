"""Shared output plumbing for the top-level entry scripts.

The entry scripts (`tag.py`, `pilot.py`) chdir into `build/` before
importing SKiDL — that keeps SKiDL's auto-named `<script>.erc` /
`<script>.log` from landing in the source directory, and means
generator outputs end up in `build/` too. This module is the small
helper that runs ERC + every renderer SKiDL ships, in the right order,
with try/skip per renderer so the authoritative `.net` always lands
even if `generate_svg` or `generate_schematic` fail.
"""

from __future__ import annotations

from pathlib import Path

from skidl import ERC, generate_dot, generate_netlist, generate_schematic, generate_svg


def run_generators(build_dir: Path, name: str) -> None:
    """Run ERC + every renderer SKiDL ships.

    Caller must already be chdir'd into `build_dir`. Outputs land at
    `build_dir/<name>.{net,svg,kicad_sch,dot}`.
    """
    ERC()

    # The authoritative output — always runs first so the .net lands
    # even if a renderer below explodes.
    generate_netlist(file_=f'{name}.net')
    print(f'wrote {build_dir}/{name}.net')

    for fn, ext, label in [
        (lambda: generate_svg(file_=f'{name}.svg'),
         'svg', 'SVG'),
        (lambda: generate_schematic(file_=f'{name}.kicad_sch'),
         'kicad_sch', 'KiCad schematic'),
        (lambda: generate_dot(file_=f'{name}.dot'),
         'dot', 'Graphviz dot'),
    ]:
        try:
            fn()
            print(f'wrote {build_dir}/{name}.{ext}  ({label})')
        except Exception as e:  # pragma: no cover - renderer maturity varies
            print(f'skip  {build_dir}/{name}.{ext}  ({label}: {e.__class__.__name__}: {e})')
