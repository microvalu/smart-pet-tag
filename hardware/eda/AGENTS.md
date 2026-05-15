# `hardware/eda/` — agent notes

Scoped guardrails for any agent editing files in this directory. Read
[../../AGENTS.md](../../AGENTS.md) first.

## What lives here

Code-based EDA pilot for the **v2 board revision**. SKiDL Python source
that emits KiCad netlists. See [README.md](README.md) for scope.

This is **not** the source of truth for the current (2026-04-28) board —
that remains `../pcb/SCH_Schematic1_2026-04-28.pdf` and the EasyEDA
project it was exported from. The SKiDL files describe the **proposed
v2 design** with ECO #66's changes already baked in.

## Hard rules

1. **No auto-generated artifacts in Git.** `build/`, `__pycache__/`,
   `.venv/`, `*.log`, `*.erc`, and any `*.net` / `*.kicad_sch` outputs
   are gitignored. Regenerate from source. **Exception**: `uv.lock` IS
   committed (it's the lock file, not an artifact).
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

- **Subcircuits** decorated with `@subcircuit` go in their own module
  (`supply.py`, `battery_sense.py`, …). Top-level `pets_tag_v2_pilot.py`
  imports and wires them together.
- **Nets** that cross subcircuit boundaries are passed as arguments,
  not declared globally. (Exception: `GND` if the SKiDL idiom proves
  cleaner.)
- **Footprints** declared inline on each `Part(...)` — `Resistor_SMD:R_0402_1005Metric`
  unless the BOM says otherwise.

## When you touch this directory

- Run `uv run python pets_tag_v2_pilot.py` locally to confirm it still
  generates a netlist with no errors. Requires KiCad symbol libs on
  disk and `KICAD_SYMBOL_DIR` exported — see [README.md](README.md#prerequisite-kicad-symbol-libraries).
- If you change a refdes value (R14 = 1M → R14 = 470k, etc.), update
  the mapping table in [README.md](README.md#mapping-to-the-as-built-schematic).
- Cross-reference the issue your change ties to (e.g. ECO-1 in #66) in
  the commit message.
