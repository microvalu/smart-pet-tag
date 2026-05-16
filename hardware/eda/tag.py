"""Top-level entry — full smart-pet-tag board.

Wires every subcircuit in the `pets_tag` package and emits a KiCad
netlist + diagram under `build/`. ECO #66 (widened-scope) fixes are
baked into the individual modules — see each module's docstring or the
mapping table in README.md.

Run:
    uv run python tag.py
"""

# IMPORTANT: chdir into build/.intermediates/ BEFORE importing skidl so its
# global logger writes `<script>.erc` / `<script>.log` and the per-library
# `<script>_sklib.py` cache into that hidden subdir rather than cluttering
# the top of build/ (the deliverables live there). Python keeps sys.path[0]
# pointing at the script's original directory, so `from pets_tag import …`
# still resolves after the chdir.
import os
from pathlib import Path

_SCRIPT_DIR = Path(__file__).resolve().parent
BUILD_DIR = _SCRIPT_DIR / 'build'
BUILD_DIR.mkdir(parents=True, exist_ok=True)

from pets_tag.intermediates import intermediates_dir  # noqa: E402
os.chdir(intermediates_dir(BUILD_DIR))

from skidl import Net  # noqa: E402

from pets_tag import (  # noqa: E402
    antenna,
    battery_sense,
    imu,
    led,
    make_nets,
    mcu,
    supply,
    swd_header,
    switches,
    usb,
)
from pets_tag.build import run_generators  # noqa: E402

NAME = 'smart_pet_tag'


def assemble() -> None:
    n = make_nets()

    supply(n)
    battery_sense(n)
    usb(n)
    mcu(n)
    imu(n, with_load_switch=False)   # flip True once firmware companion lands
    switches(n)
    led(n)
    swd_header(n)

    # The MCU subcircuit creates a Net('ANT'); antenna.py picks it up here
    # so it doesn't need to know which MCU pin it sits on.
    antenna(n, Net.get('ANT'))


def main() -> None:
    assemble()
    run_generators(BUILD_DIR, NAME)


if __name__ == '__main__':
    main()
