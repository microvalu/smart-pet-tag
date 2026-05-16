"""Where SKiDL's transient outputs land.

The entry scripts (`tag.py`, `pilot.py`) chdir into this directory
before importing SKiDL so that the global logger's auto-named
`<script>.erc` / `<script>.log`, plus the per-library cache
`<script>_sklib.py`, plus the Graphviz `*.dot` we feed to `render.sh`,
all land in `build/.intermediates/` instead of cluttering `build/`.

`build/` itself stays small: just the deliverables the engineer
actually opens (`*.net`, `diagram_clustered.{png,svg}`,
`smart_pet_tag_consolidated.pdf`, `sections/`).
"""

from __future__ import annotations

from pathlib import Path


DIR_NAME = '.intermediates'


def intermediates_dir(build_dir: Path) -> Path:
    """Return `build_dir/.intermediates/`, creating it if it doesn't exist."""
    d = build_dir / DIR_NAME
    d.mkdir(parents=True, exist_ok=True)
    return d
