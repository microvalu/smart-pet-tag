"""Experimental per-section schematic rendering — **opt-in, slow, unreliable**.

When you really want a section-by-section schematic (USB / SUPPLY / MCU /
…) without manually laying out anything in KiCad, this module drives
SKiDL's experimental auto-router **one subcircuit at a time** in
isolated subprocesses with a per-section timeout. Sections that route
cleanly get a `.kicad_sch` (openable in KiCad Eeschema, exportable to
SVG/PDF via kicad-cli); sections that fail get skipped without blocking
the rest of the pipeline.

Why this is not part of the default `tag.py` flow:

- SKiDL's auto-router takes ~30 s per ~10-component section and routinely
  produces RoutingFailure on dense sections (MCU is 25+ parts).
- Output quality, when it succeeds, is not fab-grade — engineers
  reviewing for production should treat it as a connectivity sketch.

For real schematics: import `build/kicad/smart_pet_tag.net` into KiCad
and arrange manually (the standard EE workflow for an ECO-driven
revision).

Usage:

    cd hardware/eda
    uv run python -m pets_tag.per_section_schematic         # all sections
    uv run python -m pets_tag.per_section_schematic supply  # one section
    uv run python -m pets_tag.per_section_schematic --force # regen over edits

Section schematics live tracked in the source tree at
`hardware/eda/sections/<name>.kicad_sch`. The auto-router only runs
when that file is missing (or `--force` is passed); otherwise the
tracked file wins and is returned as-is. Auto-router scratch
(`.rpt`, `_sklib.py`, kicad-cli `.svg`/`.pdf` exports for consolidate)
lives in `build/.intermediates/sections/<name>/`.
"""

from __future__ import annotations

import multiprocessing as mp
import os
import shutil
import subprocess
import sys
from collections.abc import Callable
from pathlib import Path

from skidl import Net


KICAD_CLI_CANDIDATES = [
    '/Applications/KiCad/KiCad.app/Contents/MacOS/kicad-cli',  # macOS default
    '/usr/bin/kicad-cli',                                       # Linux apt/rpm
    '/usr/local/bin/kicad-cli',                                 # Linux brew
]

# Hard cap per section. SKiDL's router has been observed at ~30 s on a
# 9-part subcircuit; cap at 90 s so the MCU section (the densest) has a
# fighting chance without locking the workflow.
PER_SECTION_TIMEOUT_S = 90.0

# The canonical, engineer-editable home for per-section schematics.
# Tracked in git: when `sections/<name>.kicad_sch` exists, the
# auto-render is **skipped** and that file is the source of truth.
# Pass `--force` to regenerate over an existing file.
SECTIONS_DIR = Path(__file__).resolve().parent.parent / 'sections'


def _sections() -> dict[str, Callable[[object], None]]:
    """Import the section subcircuits lazily so this module can be
    imported without forcing the full SKiDL part-library load.
    """
    from . import (
        antenna,
        battery_sense,
        imu,
        led,
        mcu,
        supply,
        swd_header,
        switches,
        usb,
    )
    return {
        'supply':        lambda n: supply(n),
        'battery_sense': lambda n: battery_sense(n),
        'mcu':           lambda n: mcu(n),
        'imu':           lambda n: imu(n),
        'usb':           lambda n: usb(n),
        'switches':      lambda n: switches(n),
        'led':           lambda n: led(n),
        'antenna':       lambda n: antenna(n, Net('ANT')),
        'swd_header':    lambda n: swd_header(n),
    }


def _render_one(name: str, section_dir: str) -> None:
    """Worker entry — runs inside a multiprocessing subprocess.

    Creates a fresh SKiDL Circuit, assembles the named section into it,
    chdir's into `section_dir`, and calls `Circuit.generate_schematic()`.
    SKiDL writes to `<cwd>/<script_name>.kicad_sch`; the dedicated
    section directory keeps section files from colliding.

    Schematic options chosen for readability (avoiding the cramped /
    overlapping output of the defaults):

    - `auto_stub=True` — dense nets become labels and GND/VDDH/V_USB
      get proper KiCad power symbols. Massively reduces wire spaghetti
      and prevents the "label bubble on top of a component" overlap.
      SKiDL's docs explicitly recommend this for any subcircuit with
      power nets touching most parts.
    - `pt_to_pt_mult=2` — multiplier on inter-component distance in
      the force-directed placer. Default 1 packs parts tightly; 2
      gives roughly double the breathing room between components and
      labels. Tried 3 — too sparse, page ballooned to A0 and the
      decoupling cap row broke apart into vertical scatter. 2 is the
      sweet spot we found empirically.
    - `auto_stub_max_wire_dist=4000` — let the placer keep slightly
      longer wires before converting them to floating labels. Default
      2000 (mils) was triggering label-promotion for short, easily
      routable connections inside a cluster of caps.
    - `flatness=1.0` — flatten this single subcircuit into one sheet
      (no nested wrapping `.kicad_sch`).
    - `retries=3` — extra routing attempts; SKiDL's internal expansion
      ladder (1.0 → 1.5 → 2.25) gives more space on each retry.

    Note: `expansion_factor` is NOT a passable kwarg — SKiDL's own loop
    passes it positionally to `node.place()` and would double-bind.
    `pt_to_pt_mult` is the supported substitute for "make it wider".
    """
    from skidl import Circuit  # local — subprocess imports fresh
    from . import make_nets

    os.chdir(section_dir)
    sections = _sections()
    if name not in sections:
        raise SystemExit(f'unknown section: {name}')

    c = Circuit()
    with c:
        n = make_nets()
        sections[name](n)
        c.generate_schematic(
            auto_stub=True,
            pt_to_pt_mult=2,
            # Default 2000 mils was triggering auto-stub on short wires (caps
            # near MCU pins); raising to 8000 lets the router keep moderate-
            # distance wires as drawn wires rather than label pairs (which
            # caused "Q1_GATE appears twice" overlap-style duplicates in the
            # supply section at pt_to_pt_mult=2.5).
            auto_stub_max_wire_dist=8000,
            compress_before_place=False,
            flatness=1.0,
            retries=3,
        )


def _find_kicad_cli() -> str | None:
    found = shutil.which('kicad-cli')
    if found:
        return found
    for path in KICAD_CLI_CANDIDATES:
        if os.path.isfile(path) and os.access(path, os.X_OK):
            return path
    return None


def section_workdir(build_dir: Path, name: str) -> Path:
    """Per-section scratch directory under `build/.intermediates/sections/<name>/`.

    SKiDL writes its `.kicad_sch` + `.rpt` + `_sklib.py` here when the
    subprocess chdir's in; `kicad-cli sch export` writes the per-section
    SVG/PDF here too. The final `.kicad_sch` (the only file the engineer
    cares about per section) is moved out to
    `build/kicad/sections/<name>.kicad_sch` by `render_section`;
    everything left in here is noise consumed by `consolidate.py` and
    otherwise ignored.
    """
    from .intermediates import intermediates_dir
    d = intermediates_dir(build_dir) / 'sections' / name
    d.mkdir(parents=True, exist_ok=True)
    return d


def render_section(name: str, build_dir: Path, *, force_auto: bool = False) -> Path | None:
    """Render one section with a hard timeout.

    The canonical location for every section is `sections/<name>.kicad_sch`
    in the source tree — tracked in git, opened directly in KiCad
    Eeschema, edited in place, committed. This function:

      - If `sections/<name>.kicad_sch` already exists and `force_auto`
        is False: returns that path immediately. The tracked file is
        the source of truth; the auto-router never overwrites it.
      - Otherwise: runs the SKiDL auto-router in
        `build/.intermediates/sections/<name>/` (a scratch workdir so
        `.rpt`/`_sklib.py`/etc. stay out of the source tree), then
        moves the produced `.kicad_sch` to `sections/<name>.kicad_sch`
        so subsequent runs treat the freshly-seeded file as canonical.

    The subsequent SVG/PDF export in `main()` writes to the workdir,
    where `consolidate.py` picks them up.

    Returns the path to the tracked `.kicad_sch` on success, or None
    on timeout / routing failure.
    """
    SECTIONS_DIR.mkdir(parents=True, exist_ok=True)
    target = SECTIONS_DIR / f'{name}.kicad_sch'

    # --- Tracked file wins by default ------------------------------------
    if target.is_file() and not force_auto:
        print(f'using  {target}  (tracked source-of-truth; auto-render skipped)')
        return target

    workdir = section_workdir(build_dir, name)

    # Wipe any prior attempt so we don't pick up a stale file by mtime.
    for old in workdir.glob('*'):
        if old.is_file():
            old.unlink()
    if target.exists():
        target.unlink()

    # `fork` lets the worker inherit the parent's interpreter state. We
    # noticed SKiDL's router occasionally hits a `KeyError: 'pop from an
    # empty set'` in a fresh `spawn` interpreter on small sections that
    # route cleanly in-process; fork avoids that edge case.
    ctx = mp.get_context('fork')
    proc = ctx.Process(target=_render_one, args=(name, str(workdir)))
    proc.start()
    proc.join(timeout=PER_SECTION_TIMEOUT_S)

    if proc.is_alive():
        proc.terminate()
        proc.join(5)
        if proc.is_alive():
            proc.kill()
        print(f'skip  {name} (timeout after {PER_SECTION_TIMEOUT_S}s)')
        return None
    if proc.exitcode != 0:
        print(f'skip  {name} (exit code {proc.exitcode})')
        return None

    # With `flatness=1.0` SKiDL emits a single `<script>.kicad_sch` —
    # the whole section in one sheet. Without flatness it would split
    # into `<script>.kicad_sch` (wrapping sheet) + `<script>_<sub>1.kicad_sch`
    # (drawing). Prefer the subcircuit drawing when present, otherwise
    # use the flat sheet. Either way we move to `sections/<name>.kicad_sch`.
    drawings = list(workdir.glob(f'*_{name}1.kicad_sch'))
    if drawings:
        source = drawings[0]
    else:
        # Find the freshest top-level .kicad_sch that we just produced.
        flats = sorted(workdir.glob('*.kicad_sch'),
                       key=lambda p: p.stat().st_mtime,
                       reverse=True)
        flats = [p for p in flats if not p.name.endswith(f'_{name}1.kicad_sch')]
        if not flats:
            print(f'skip  {name} (no .kicad_sch produced)')
            return None
        source = flats[0]

    source.rename(target)

    # Rewrite the title block with engineer-facing metadata (Title, Date,
    # Rev, Company, ECO description). Only applied on auto-render seeds —
    # once the engineer takes ownership of the file, the title block is
    # theirs to maintain (they can re-run with --force to reset it).
    from .title_block import apply_engineer_title_block
    apply_engineer_title_block(target, name)

    print(f'wrote  {target}')
    return target


def export_image(kicad_cli: str, sch: Path, fmt: str, out_dir: Path) -> Path | None:
    """Run `kicad-cli sch export <fmt>` with -o pointed at the OUTPUT file
    (not a directory — that path syntax produces silently-wrong filenames).

    The export lands in `out_dir`, which is the per-section workdir under
    `build/.intermediates/sections/<name>/`. We deliberately do *not*
    drop SVG/PDF next to the `.kicad_sch` in `hardware/eda/sections/`
    so the tracked source-of-truth directory only contains the
    `.kicad_sch` files. The exports are intermediates consumed by
    `consolidate.py`.
    """
    out = out_dir / f'{sch.stem}.{fmt}'
    cmd = [kicad_cli, 'sch', 'export', fmt, '-o', str(out), str(sch)]
    try:
        subprocess.run(cmd, check=True, capture_output=True, text=True, timeout=60)
    except subprocess.CalledProcessError as e:
        print(f'skip  {out.name} ({e.stderr.strip()[:120]})')
        return None
    except subprocess.TimeoutExpired:
        print(f'skip  {out.name} (timeout)')
        return None
    if not out.exists():
        # kicad-cli's svg export pluralises the output for multi-sheet files;
        # match whichever it produced last.
        candidates = sorted(out_dir.glob(f'{sch.stem}*.{fmt}'),
                            key=lambda p: p.stat().st_mtime,
                            reverse=True)
        return candidates[0] if candidates else None
    return out


def main() -> None:
    """CLI entry.

    Usage:
        python -m pets_tag.per_section_schematic                # all sections
        python -m pets_tag.per_section_schematic supply mcu     # subset
        python -m pets_tag.per_section_schematic --force        # regen over tracked files
        python -m pets_tag.per_section_schematic --force supply # both

    Sections live tracked at `hardware/eda/sections/<name>.kicad_sch`.
    By default the auto-router only runs for sections whose file
    doesn't exist yet (initial seeding). `--force` re-runs the
    auto-router and overwrites the tracked file — handy when the
    Python source has changed substantially and you'd rather restart
    from a fresh seed than hand-edit.
    """
    args = sys.argv[1:]
    force_auto = False
    if '--force' in args:
        args.remove('--force')
        force_auto = True

    build_dir = Path(__file__).resolve().parent.parent / 'build'
    build_dir.mkdir(parents=True, exist_ok=True)

    targets = args or list(_sections())

    kicad_cli = _find_kicad_cli()
    if kicad_cli is None:
        print('warning: kicad-cli not found — .kicad_sch files will be '
              'produced but no SVG/PDF export will run.')

    for name in targets:
        sch = render_section(name, build_dir, force_auto=force_auto)
        if sch is None or kicad_cli is None:
            continue
        sec_workdir = section_workdir(build_dir, name)
        for fmt in ('svg', 'pdf'):
            out = export_image(kicad_cli, sch, fmt, sec_workdir)
            if out:
                print(f'wrote  {out}')

    # Once everything's rendered, glue per-section PDFs into one
    # consolidated review document (skips if pypdf or section files
    # aren't there).
    try:
        from .consolidate import consolidate
        consolidate(build_dir)
    except Exception as e:
        print(f'skip  consolidate ({e.__class__.__name__}: {e})')


if __name__ == '__main__':
    main()
