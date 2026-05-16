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

from skidl import ERC, generate_dot, generate_netlist, generate_svg

from .clustered_dot import write_clustered_dot


def run_generators(build_dir: Path, name: str) -> None:
    """Run ERC + the fast/reliable renderers SKiDL ships, plus the clustered dot.

    Caller must already be chdir'd into `build_dir`. Outputs land at:

        build_dir/<name>.net                  ← KiCad netlist (authoritative)
        build_dir/<name>.svg                  ← netlistsvg-rendered SVG
        build_dir/<name>.dot                  ← flat Graphviz dot
        build_dir/<name>_clustered.dot        ← clustered Graphviz dot

    The full-board `generate_schematic()` is intentionally **not** called
    here. SKiDL's auto-router takes 30+ seconds per subcircuit and
    routinely produces broken layouts on circuits this dense — the
    output isn't fab-quality. Engineers reviewing the design should:

        - import `<name>.net` into KiCad Eeschema for a real schematic
          (manual one-time layout per board revision), or
        - read `<name>_clustered.dot` rendered by render.sh for a fast
          topology overview with one labelled box per @subcircuit.

    See `pets_tag/per_section_schematic.py` for the experimental
    per-section auto-route path that's opt-in via that script.
    """
    ERC()

    # Authoritative output — always runs first so the .net lands even
    # if any renderer below explodes.
    generate_netlist(file_=f'{name}.net')
    print(f'wrote {build_dir}/{name}.net')

    for fn, ext, label in [
        (lambda: generate_svg(file_=f'{name}.svg'),
         'svg', 'SVG (netlistsvg)'),
        (lambda: generate_dot(file_=f'{name}.dot'),
         'dot', 'Graphviz dot (flat)'),
    ]:
        try:
            fn()
            print(f'wrote {build_dir}/{name}.{ext}  ({label})')
        except Exception as e:  # pragma: no cover - renderer maturity varies
            print(f'skip  {build_dir}/{name}.{ext}  ({label}: {e.__class__.__name__}: {e})')

    # Clustered dot — labelled section boxes mirroring the EasyEDA page.
    try:
        out = write_clustered_dot(build_dir, name)
        print(f'wrote {out}  (Graphviz dot, clustered by subcircuit)')
    except Exception as e:  # pragma: no cover
        print(f'skip  {build_dir}/{name}_clustered.dot  '
              f'(clustered dot: {e.__class__.__name__}: {e})')
