# `hardware/eda/` — agent notes

Scoped guardrails for any agent editing files in this directory. Read
[../../AGENTS.md](../../AGENTS.md) first.

## What lives here

Code-based EDA for the **board revision**. SKiDL Python source that
emits KiCad netlists + diagrams. See [README.md](README.md) for scope.

This is **not** the source of truth for the current (2026-04-28) board —
that remains `../pcb/SCH_Schematic1_2026-04-28.pdf` and the EasyEDA
project it was exported from. The SKiDL files describe the **proposed
proposed design** with ECO #66's widened-scope changes already baked in.

Top-level entry: `tag.py`. Subcircuits live in `pets_tag/`,
one module per schematic section. The smaller `pilot.py`
covers SUPPLY + battery-sense only and is useful when iterating on those
blocks without paying for the full board's ERC pass.

## Hard rules

1. **No auto-generated artifacts in Git.** `build/`, `__pycache__/`,
   `.venv/`, `*.log`, `*.erc`, and any `*.net` outputs are gitignored.
   Regenerate from source. **Exceptions**:
   - `uv.lock` (lock file, reproducibility).
   - `sections/*.kicad_sch` — per-section schematics are the
     **engineer-editable source of truth** for layout. Tracked in git;
     opened directly in Eeschema; edited in place; committed. The
     SKiDL auto-router only seeds files that don't exist yet (and
     `--force` over-writes). See [sections/README.md](sections/README.md).
2. **`uv` is the package manager.** Don't introduce `pip`, `poetry`,
   `pipenv`, or hand-edit `pyproject.toml`'s `dependencies` list. Use
   `uv add <pkg>` / `uv lock --upgrade-package <pkg>`. Commit
   `pyproject.toml` and `uv.lock` together.
3. **Refdes parity.** Every `Part(...)` that maps to a component on
   the 2026-04-28 schematic must carry the same `ref=` (e.g. `R14`,
   `Q1`, `U7`). New parts get a clear `ref=` prefix (`C_BAT_FILT`,
   `R_NFC_GND`, …) so reviewers can see what's new vs revised.
4. **Values are explicit, not implied.** Resistors / caps use SKiDL's
   `value='1M'` / `'10nF'` strings, not bare numerics. Avoids unit
   confusion that caused ECO-1 in the first place (1 kΩ vs 1 MΩ).
5. **Pin assignments must match firmware.** If a `Net('P0.04_AIN2')`
   appears here, [../firmware/config.h](../firmware/config.h) must
   reference the same physical pin. Pin-map drift is the same class of
   bug as the hard-contract drifts called out in the root `AGENTS.md`.
6. **No commented-out code.** Removed parts get deleted; revision
   history is in Git, not in comments.

## Conventions

- **Subcircuits** decorated with `@subcircuit` live in `pets_tag/<section>.py`,
  one module per schematic section. Every subcircuit takes a single
  `TagNets` argument (defined in `pets_tag/nets.py`).
- **Shared part templates** live in `pets_tag/parts.py` (`r_tmpl`,
  `c_tmpl`, `l_tmpl`). Use them instead of re-declaring `Part('Device',
  'R', dest=TEMPLATE, …)` in every module. Override `footprint=` at the
  call site for off-default packages.
- **Imports inside `pets_tag/`** are relative (`from .nets import …`,
  `from .parts import …`). Top-level scripts in the parent directory
  import via `from pets_tag import …`.
- **Nets** that cross subcircuit boundaries belong on `TagNets` — add a
  field rather than threading raw `Net(...)` objects through arguments.

## When you touch this directory

- Run `uv run python tag.py` locally to confirm the full board
  still generates a netlist with **0 errors**. Requires KiCad symbol
  libs on disk and `KICAD_SYMBOL_DIR` exported — see
  [README.md](README.md#prerequisite-kicad-symbol-libraries).
- If you change a refdes value (R14 = 1M → R14 = 470k, etc.), update
  the mapping table in [README.md](README.md#mapping-to-the-as-built-schematic).
- Cross-reference the issue your change ties to (e.g. ECO-1 in #66) in
  the commit message.
