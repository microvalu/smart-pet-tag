# `hardware/eda/` — code-based EDA

Full encoding of `../pcb/SCH_Schematic1_2026-04-28.pdf` in
[SKiDL](https://devbisme.github.io/skidl/), with ECO #66 (widened-scope)
fixes baked in. The v2 board revision is reviewable as code (diffs, PRs,
tests) rather than as a binary `.epro` from EasyEDA.

## Why SKiDL (vs JITX / Zener / PCBDL)

Picked for this repo because:

- **Python** — same language ecosystem as our existing scripts; no new
  toolchain to teach reviewers.
- **Open source, no vendor lock-in** — output is a KiCad netlist; KiCad
  is free and version-controllable.
- **Mature** (~8 years), stable API, fits the small-team
  PR-review-on-GitHub culture.
- Round-trips into KiCad for layout / PDF export so the v2 board can
  still be fabbed normally.

The trade-off vs JITX is **no auto-place / auto-route / auto-part-selection** —
fine for a tag-size design with one MCU + one IMU + USB-C.

## Module layout

| Module | What it encodes | ECO items baked in |
|--------|-----------------|--------------------|
| `nets.py` | Top-level / pin-map net registry — single source of truth | — |
| `supply.py` | CR2477 + Q1 P-FET mux + BU33TD3WG LDO + D1 Schottky | ECO-3/9/10/11 audit notes |
| `battery_sense.py` | High-Z divider 1 MΩ/300 kΩ + 10 nF S/H on P0.04 | **ECO-1** |
| `mcu.py` | nRF52840 + VDDH-mode DC/DC + crystals + decoupling + NFC tie-down | **ECO-2, ECO-7, ECO-8** |
| `imu.py` | MPU-6050, I²C pullups, optional MPU power switch | **ECO-4, ECO-5, ECO-6** |
| `usb.py` | USB-C jack + USBLC6 ESD + SMF5.0A TVS + CC pulldowns | — |
| `switches.py` | RESET / USER / BOOT push-buttons | — |
| `led.py` | LED1 + 1 kΩ limit on P1.00 | — |
| `antenna.py` | CA-C03 chip antenna + pi-network match | — (VNA-tune on assembled board) |
| `jtag.py` | 5-pin SWD test header | — |
| `pets_tag_v2.py` | **Top-level entry** — wires every module | — |

ECO numbering matches the widened scope of issue #66
(`hardware/firmware/POWER_TODO.md` references the parent issue #59).

`pets_tag_v2_pilot.py` remains as a smaller two-subcircuit smoke test
(SUPPLY + battery-sense only), useful when iterating on those blocks in
isolation without paying for the full board's ERC pass.

## Install + run

Python deps managed by [`uv`](https://docs.astral.sh/uv/). Install once
(`brew install uv` or `curl -LsSf https://astral.sh/uv/install.sh | sh`),
then:

```bash
cd hardware/eda
uv sync                                  # creates .venv/, installs from uv.lock
uv run python pets_tag_v2.py             # full board → build/smart_pet_tag_v2.*
# or, for the smaller SUPPLY+sense smoke test:
uv run python pets_tag_v2_pilot.py
```

Outputs (all under `build/`, gitignored — regenerate from source):

| File | Renderer | Purpose |
|------|----------|---------|
| `smart_pet_tag_v2_pilot.net` | `generate_netlist()` (always works) | Authoritative netlist — import into KiCad for layout. |
| `smart_pet_tag_v2_pilot.dot` | `generate_dot()` (always works) | Graphviz source — render with `dot -Tpng …` or `-Tsvg`. |
| `smart_pet_tag_v2_pilot.svg` | `generate_svg()` (needs `netlistsvg`) | Logic-style SVG schematic. |
| `smart_pet_tag_v2_pilot.kicad_sch` | `generate_schematic()` (often fails) | KiCad schematic — SKiDL auto-router is experimental; expect `RoutingFailure` on most circuits. |

The pilot keeps going if any renderer fails — the `.net` always lands.

`uv.lock` is committed for reproducibility — `uv sync` is exact.

### Render a visual diagram

**Quick path (always works, install graphviz once)**:

```bash
brew install graphviz   # one time
dot -Tpng build/smart_pet_tag_v2_pilot.dot -o build/diagram.png
dot -Tsvg build/smart_pet_tag_v2_pilot.dot -o build/diagram.svg
open build/diagram.png
```

Shows each component as a labeled box and each net as a junction with
pin-name edges. Not a polished schematic — a connectivity graph good
enough for "did this resistor get connected to the right pin?" review.

**Polished path (logic-style SVG via netlistsvg)**:

```bash
brew install node             # one time, if you don't have npm
npm install -g netlistsvg     # one time
uv run python pets_tag_v2_pilot.py   # now writes build/.../*.svg
open build/smart_pet_tag_v2_pilot.svg
```

> ⚠️ **Don't open `*.svg_skin.svg`** — that's the SVG symbol palette
> SKiDL drops as an intermediate when `netlistsvg` is missing. It's not
> your circuit; it's a soup of disconnected resistors / caps / etc.
> Either install `netlistsvg` (above) or use the graphviz path.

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
Without these set, `uv run python pets_tag_v2_pilot.py` exits with
`FileNotFoundError: Can't open file: Device.` — that's the symbol cache
miss, not a code bug.

Where a part isn't in the stock KiCad libs, the SKiDL `Part(...)` call
uses a **pin-compatible stock symbol** with the manufacturer part
number in the `value` field. Substitute the real symbol once the v2
KiCad project exists. Current stand-ins:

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

| `ref` | Old value (2026-04-28) | New value (this v2) | ECO ref |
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
- Define a `pet_tag_v2()` top-level that absorbs all subcircuits, so
  the entire board is one Python program.
- CI step that runs `python pets_tag_v2_pilot.py && python -m skidl erc`
  on every PR touching `hardware/eda/`.
