# `hardware/eda/` — code-based EDA

Full encoding of `../pcb/SCH_Schematic1_2026-04-28.pdf` in
[SKiDL](https://devbisme.github.io/skidl/), with ECO #66 (widened-scope)
fixes baked in. The board revision is reviewable as code (diffs, PRs,
tests) rather than as a binary `.epro` from EasyEDA.

## Why SKiDL (vs JITX / Zener / PCBDL)

Picked for this repo because:

- **Python** — same language ecosystem as our existing scripts; no new
  toolchain to teach reviewers.
- **Open source, no vendor lock-in** — output is a KiCad netlist; KiCad
  is free and version-controllable.
- **Mature** (~8 years), stable API, fits the small-team
  PR-review-on-GitHub culture.
- Round-trips into KiCad for layout / PDF export so the proposed board can
  still be fabbed normally.

The trade-off vs JITX is **no auto-place / auto-route / auto-part-selection** —
fine for a tag-size design with one MCU + one IMU + USB-C.

## Directory layout

```
hardware/eda/
├── pyproject.toml                  uv-managed deps
├── uv.lock                         lock file (committed)
├── tag.py                  ← top-level entry — wires every subcircuit
├── pilot.py            ← smoke test (SUPPLY + battery-sense only)
├── pets_tag/                       ← circuit modules (one per schematic section)
│   ├── __init__.py                 public API re-exports
│   ├── nets.py                     pin-map / top-level net registry
│   ├── parts.py                    shared R / C / L templates
│   ├── build.py                    chdir(build/) helper + run_generators()
│   ├── intermediates.py            where SKiDL's transient *.erc / *.log /
│   │                               *_sklib.py / *.dot land (build/.intermediates/)
│   ├── supply.py                   CR2477 + Q1 + LDO + Schottky
│   ├── battery_sense.py            ECO-1 — high-Z divider on P0.04
│   ├── mcu.py                      nRF52840 + DC/DC + crystals + NFC tie-down
│   ├── imu.py                      MPU-6050 + I²C pullups + opt. power switch
│   ├── usb.py                      USB-C + USBLC6 + SMF5.0A
│   ├── switches.py                 RESET / USER / BOOT
│   ├── led.py                      LED1
│   ├── antenna.py                  CA-C03 + pi-network match
│   ├── jtag.py                     SWD header
│   ├── clustered_dot.py            groups parts by hiertuple → cluster_* boxes
│   │                               in the diagram_clustered.{png,svg} render
│   ├── per_section_schematic.py    experimental: SKiDL auto-router per
│   │                               subcircuit, one subprocess per section
│   ├── consolidate_sections.py     merges sections/*.kicad_sch → one whole-board
│   │                               sheet via same-named global_labels (no wires)
│   ├── consolidate.py              merges per-section PDFs from
│   │                               build/.intermediates/sections/ → one review PDF
│   └── title_block.py              rewrites Date/Rev/Company/Comments on
│                                   SKiDL-emitted .kicad_sch before export
└── build/                          generated outputs (gitignored)
```

| Section | ECO items baked in |
|---------|--------------------|
| `pets_tag/supply.py`        | ECO-3/9/10/11 (bench-audit notes only) |
| `pets_tag/battery_sense.py` | **ECO-1** |
| `pets_tag/mcu.py`           | **ECO-2, ECO-7, ECO-8** |
| `pets_tag/imu.py`           | **ECO-4, ECO-5, ECO-6** |
| `pets_tag/usb.py`           | — |
| `pets_tag/switches.py`      | — |
| `pets_tag/led.py`           | — |
| `pets_tag/antenna.py`       | — (VNA-tune on assembled board) |
| `pets_tag/jtag.py`          | — |

ECO numbering matches the widened scope of issue #66
(`hardware/firmware/POWER_TODO.md` references the parent issue #59).

## Install + run

Python deps managed by [`uv`](https://docs.astral.sh/uv/). Install once
(`brew install uv` or `curl -LsSf https://astral.sh/uv/install.sh | sh`),
then:

```bash
cd hardware/eda
uv sync                                  # creates .venv/, installs from uv.lock
uv run python tag.py             # full board → build/kicad/smart_pet_tag.net
# or, for the smaller SUPPLY+sense smoke test:
uv run python pilot.py
```

Outputs (all under `build/`, gitignored — regenerate from source):

| Path | Purpose |
|------|---------|
| `build/kicad/<name>.net` | KiCad netlist — import into KiCad for layout. |
| `hardware/eda/sections/<name>.kicad_sch` | Per-section schematics — **tracked in git**. Open in Eeschema, edit, commit. The auto-router only seeds files that don't exist yet. See [sections/README.md](sections/README.md). |
| `build/diagram_clustered.{png,svg}` | Rendered topology overview, EasyEDA-style boxed sections (from `render.sh`). |
| `build/smart_pet_tag_consolidated.pdf` | **Main review deliverable** — 10-page document, one section per page with engineer title block. |
| `build/.intermediates/` | Hidden: SKiDL's `*.erc`, `*.log`, `*_sklib.py`, Graphviz `.dot` source, kicad-cli per-section `.pdf`/`.svg` exports (inputs to consolidate). Safe to delete. |

Point KiCad at `build/kicad/`; share `build/smart_pet_tag_consolidated.pdf`
or `build/diagram_clustered.png` with reviewers. Everything else under
`build/` is transient.

Earlier revisions also emitted `generate_svg()`'s netlistsvg output
(plus its `*.svg_skin.svg` + `*.svg.json` palette files), `generate_dot()`'s
flat dot, and the dot/fdp/neato variant rendered diagrams. They were
dropped — the clustered view is the one that actually got used for
review; the rest was build-directory clutter without review value.

`uv.lock` is committed for reproducibility — `uv sync` is exact.

### Render a visual diagram

**Quick path (always works, install graphviz once)**:

```bash
brew install graphviz   # one time
./render.sh             # full board → build/diagram_clustered.{svg,png}
./render.sh pilot       # SUPPLY + sense only
open build/diagram_clustered.png   # EasyEDA-style section-box view
```

Only `diagram_clustered.{svg,png}` is emitted — `fdp` over a section-grouped
dot, EasyEDA-style labelled section boxes (SUPPLY, MCU, SENSOR, USB, …).
Earlier revisions also rendered flat `dot`, `fdp`, and `neato` variants;
they were dropped because the clustered layout was the only one we
actually reviewed off of (see "What gets written" above).

The clustered diagram is generated by `pets_tag/clustered_dot.py`,
which walks the SKiDL circuit, groups parts by their `node.hiertuple`
(the subcircuit they were created in), and emits one
`subgraph cluster_*` block per section with a labelled box around it —
mirroring the SUPPLY / MCU / sensor / USB sections on the as-built
EasyEDA page. Global rails (GND, VDDH, V_USB, BAT_PLUS) collapse to
per-cluster stubs so the signal nets stay legible.

`netlistsvg` is **not** recommended for circuits this size — the SKiDL
default SVG output gets cluttered and dark; the clustered render via
`render.sh` is much more readable.

**Per-section KiCad schematics (engineer-reviewable, slow)**:

For real schematic-style images per section — proper resistor /
capacitor / MOSFET symbols, A4 title block, exportable as PDF — opt
in to the per-section render:

```bash
./render.sh tag sections
# or directly:
uv run python -m pets_tag.per_section_schematic
# or one section only:
uv run python -m pets_tag.per_section_schematic supply
```

Section schematics live tracked in the source tree at
[hardware/eda/sections/](sections/) — see [sections/README.md](sections/README.md)
for the edit-in-place workflow. The auto-router only fires for
sections whose `.kicad_sch` is missing; tracked files are returned
as-is. Pass `--force` to overwrite a tracked file with a fresh
auto-render. The kicad-cli `.svg`/`.pdf` exports for consolidate
are hidden under `build/.intermediates/sections/<name>/`. About 7 of 9 sections route cleanly with a
90 s budget each; **`mcu` and `imu` typically fail or time out**
because SKiDL's auto-router struggles past ~15 parts. For those
sections, fall back to:

- the clustered diagram from `render.sh` (topology only), or
- importing `build/kicad/smart_pet_tag.net` into KiCad Eeschema and
  laying the section out by hand (gold-standard fab-quality path;
  one-time cost per board revision).

Each successful per-section render is a real KiCad schematic — you
can open the `.kicad_sch` directly in Eeschema, edit it, re-export.

### Prerequisite: KiCad symbol libraries

SKiDL's `Part('Device', 'R', …)` calls resolve through KiCad's symbol
libraries on disk. **Install KiCad 7+** so the libraries land at the
standard location:

```bash
brew install --cask kicad      # macOS
# then export so SKiDL can find them (add to your shell rc):
export KICAD_SYMBOL_DIR="/Applications/KiCad/KiCad.app/Contents/SharedSupport/symbols"
export KICAD6_SYMBOL_DIR="$KICAD_SYMBOL_DIR"
export KICAD7_SYMBOL_DIR="$KICAD_SYMBOL_DIR"
export KICAD8_SYMBOL_DIR="$KICAD_SYMBOL_DIR"
export KICAD9_SYMBOL_DIR="$KICAD_SYMBOL_DIR"
export KICAD_FOOTPRINT_DIR="/Applications/KiCad/KiCad.app/Contents/SharedSupport/footprints"
export KICAD7_FOOTPRINT_DIR="$KICAD_FOOTPRINT_DIR"
export KICAD8_FOOTPRINT_DIR="$KICAD_FOOTPRINT_DIR"
```

(Linux installs typically need `KICAD_SYMBOL_DIR=/usr/share/kicad/symbols`.)
Without these set, `uv run python pilot.py` exits with
`FileNotFoundError: Can't open file: Device.` — that's the symbol cache
miss, not a code bug.

Where a part isn't in the stock KiCad libs, the SKiDL `Part(...)` call
uses a **pin-compatible stock symbol** with the manufacturer part
number in the `value` field. Substitute the real symbol once a KiCad
project for this board exists. Current stand-ins:

| In code | Stand-in symbol | Real BOM P/N (`value=`) | Why this symbol |
|---------|-----------------|-------------------------|-----------------|
| `U7` | `Regulator_Linear:TLV70012_SOT23-5` | `BU33TD3WG-TR` | Identical SOT-23-5 pinout (1=IN, 2=GND, 3=EN, 4=NC, 5=OUT) — netlist + footprint correct. |
| `Q1` | `Device:Q_PMOS` | `RRR030P03TL-VB` | Generic P-MOSFET; pins G/S/D match the real part's SOT-23 layout. |
| `D1` | `Device:D_Schottky` | `1N5819WS` | Stock Schottky symbol. |
| `H1` | `Device:Battery_Cell` | `CR2477` | Stock cell symbol. |

## Adding / updating dependencies

```bash
uv add some-package              # adds to pyproject.toml + uv.lock + installs
uv add --dev some-dev-tool       # dev-only dep
uv lock --upgrade-package skidl  # refresh one package's pin
uv sync                          # re-materialize venv from lock
```

Commit both `pyproject.toml` **and** `uv.lock` in the same change.

## Mapping to the as-built schematic

Each SKiDL `Part(...)` call carries the `ref=` of the same component on
`hardware/pcb/SCH_Schematic1_2026-04-28.pdf` so reviewers can cross-walk
the code against the existing schematic side-by-side.

| `ref` | Old value (2026-04-28) | New value (the proposed revision) | ECO ref |
|-------|------------------------|---------------------|---------|
| R14   | 1 kΩ                   | **1 MΩ**            | ECO-1   |
| R15   | 300 Ω                  | **300 kΩ**          | ECO-1   |
| C_BAT_FILT (new) | —           | **10 nF**           | ECO-1   |
| (sense pin) | P0.24 (digital)  | **P0.04 / AIN2**    | ECO-1   |
| L4    | 10 nH (RF-scale)       | **10 µH**           | ECO-2   |
| C9    | 1 pF (typo)            | **1 µF**            | ECO-8   |
| R_NFC1 / R_NFC2 (new) | —      | **100 Ω each, to GND** | ECO-7 |
| R16 / R17 (AUX bus) | 4.7 kΩ each | **removed**       | ECO-5   |
| R12 / R13 (I²C bus) | 4.7 kΩ each | **10 kΩ each**     | ECO-6   |
| Q_MPU + R_MPU_PU (new) | —     | optional load switch  | ECO-4 (off by default) |
| Q1    | RRR030P03TL-VB         | (same — gate biasing audit) | ECO-3 |
| U7    | BU33TD3WG-TR           | (same — `TLV70012_SOT23-5` stand-in symbol) | — |
| D1    | 1N5819WS               | (same; optional swap to PMEG2010CT) | ECO-10 |
| U18   | 100 µF                 | 100 µF, low-leakage MLCC | ECO-9 |

## Vision (out of pilot scope)

If this workflow sticks, extensions worth pursuing in future PRs:

- Encode the MCU pin map in SKiDL and **assert** against
  `hardware/firmware/config.h` constants in `test/firmware/` so the
  hardware/firmware pin-map contract becomes machine-checked.
- Define a `pet_tag()` top-level that absorbs all subcircuits, so
  the entire board is one Python program.
- CI step that runs `python pilot.py && python -m skidl erc`
  on every PR touching `hardware/eda/`.
