# `curated_sections/` — manually-laid-out schematics

When SKiDL's auto-router produces a layout that needs hand-tuning
(label overlap, components not where you want them, etc.), drop the
manually-edited `.kicad_sch` here. The per-section pipeline will skip
the auto-render for any section that has a file in this directory and
use the curated version instead — preserving your alignment work
across regenerations.

## Workflow

1. **Seed the layout** from the auto-render:

   ```bash
   cd hardware/eda
   uv run python -m pets_tag.per_section_schematic antenna
   ```

   This writes `build/kicad/sections/antenna/antenna.kicad_sch` (gitignored).

2. **Open in KiCad Eeschema** and drag things into place:

   ```bash
   open build/kicad/sections/antenna/antenna.kicad_sch
   ```

   Common edits: nudge global labels off component bodies, straighten
   wires, align symbols on a grid, set the title block to taste.

3. **Save to curated_sections/** (File → Save As → this directory,
   keep the filename `antenna.kicad_sch`):

   ```
   curated_sections/antenna.kicad_sch
   ```

4. **Re-run the pipeline** — `antenna` is now sourced from the curated
   file. Every other section still auto-renders. The consolidated PDF
   picks up your edited antenna page automatically.

5. **Commit**: `git add curated_sections/antenna.kicad_sch`. The
   `*.kicad_sch` gitignore has an explicit whitelist for this
   directory, so the file goes into git.

## When the curated file goes stale

If the Python source (`pets_tag/antenna.py`) changes — new part added,
ECO value swap — the curated file no longer matches the netlist. Two
options:

- **Quick re-render and re-edit** — delete the curated file, run the
  auto-render to seed, drag things back into place, save back.
- **Force a one-off auto-render without touching the curated file** —
  `uv run python -m pets_tag.per_section_schematic --force antenna`
  uses the auto-router output for *this* invocation only; the next
  run without `--force` falls back to the curated version.

## What lives here vs in `build/`

| Path | Source of truth? | Tracked? |
|------|------------------|----------|
| `curated_sections/<name>.kicad_sch` | **Yes**, when present | **Yes** |
| `build/kicad/sections/<name>/<name>.kicad_sch` | Only when no curated file | No (build artifact) |
| `build/kicad/sections/<name>/<name>.pdf` | Always derived from the source above | No |

Engineers reviewing the design only need to read what's under
`curated_sections/` (for hand-tuned sections) plus the Python sources
under `pets_tag/` (for auto-rendered sections). Everything in
`build/` is regenerable.
