# `sections/` — per-section KiCad schematics (tracked, source of truth)

This directory holds one `.kicad_sch` per schematic section
(`antenna.kicad_sch`, `battery_sense.kicad_sch`, `mcu.kicad_sch`, …).
**These files are tracked in git** and are the source of truth — open
them directly in KiCad Eeschema, edit, save in place, and commit. The
SKiDL auto-router only fires for a section if its `.kicad_sch` is
missing (initial seeding); it never overwrites an existing tracked
file unless you pass `--force`.

The `*.kicad_sch` line in `../.gitignore` is overridden for this
directory with `!sections/*.kicad_sch`.

## Workflow

### First time — seed all sections

```bash
cd hardware/eda
uv run python -m pets_tag.per_section_schematic
git add sections/*.kicad_sch
git commit -m "hw(eda): seed section schematics from auto-router"
```

This populates every missing `sections/<name>.kicad_sch` from the
SKiDL auto-router. (Subsequent runs skip files that already exist.)

### Day-to-day — hand-edit a section

```bash
cd hardware/eda
open sections/antenna.kicad_sch       # macOS; or right-click → KiCad Eeschema
# nudge labels, align components, set title block, save (File → Save)
git add sections/antenna.kicad_sch
git commit -m "hw(eda): straighten antenna section labels"
```

The next `uv run python -m pets_tag.per_section_schematic` will skip
`antenna` (file exists, not `--force`) and use the file you just
edited. The consolidated PDF picks up your edited page automatically.

### When the Python source changes substantially

If `pets_tag/antenna.py` gains or loses parts, the tracked
`sections/antenna.kicad_sch` will drift out of sync with the netlist.
Two ways forward:

- **Hand-fix** — open the file, add/remove the changed parts in Eeschema.
- **Re-seed from auto-router** —

  ```bash
  uv run python -m pets_tag.per_section_schematic --force antenna
  ```

  This overwrites the tracked file with a fresh auto-render and you
  commit again. Use this when the delta is large enough that hand-edits
  aren't worth it.

## `pettag_all_sections.kicad_sch` — one-page view of everything

`pettag_all_sections.kicad_sch` is a **derived** consolidated schematic
that merges every per-section file onto a single large page. Each
section sits in its own grid cell with a labelled box around it; nets
that cross between sections connect via same-named global labels (no
wires are drawn between cells — that's the "wrapping point" KiCad
gives us for free). The merger is purely textual — it never invokes
SKiDL — so edits to per-section files flow through on regeneration.

Regenerate:

```bash
cd hardware/eda
uv run python -m pets_tag.consolidate_sections
```

Tracked alongside the per-section files so reviewers can diff it.

## What lives here vs elsewhere

| Path | Source of truth? | Tracked? |
|------|------------------|----------|
| `hardware/eda/sections/<name>.kicad_sch` | **Yes** | **Yes** |
| `hardware/eda/sections/pettag_all_sections.kicad_sch` | No (derived) | **Yes** |
| `hardware/eda/pets_tag/<name>.py` | **Yes** (connectivity) | **Yes** |
| `build/.intermediates/sections/<name>/<name>.pdf` | Derived (consolidate input) | No |
| `build/smart_pet_tag_consolidated.pdf` | Derived (review doc) | No |
| `build/kicad/smart_pet_tag.net` | Derived (PCBnew input) | No |

The SKiDL Python source is the source of truth for **connectivity**
(what's connected to what). The tracked `.kicad_sch` files are the
source of truth for **layout** (where each symbol sits on the page,
how labels are placed, title-block metadata). Both are reviewable in
PRs.
