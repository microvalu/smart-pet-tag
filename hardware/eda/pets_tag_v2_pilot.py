"""Top-level pilot — wires the SUPPLY block to the post-ECO battery-sense.

Generates a KiCad netlist for the two subcircuits that ECO #66 (widened)
touches. The remainder of the v2 board (MCU, IMU, antenna, USB-C jack,
switches, LEDs) stays hand-drawn in KiCad for the first spin and gets
migrated module-by-module across later revisions.

Usage:
    cd hardware/eda
    python -m venv .venv && source .venv/bin/activate
    pip install -r requirements.txt
    mkdir -p build
    python pets_tag_v2_pilot.py
    # → build/smart_pet_tag_v2_pilot.net (KiCad netlist; import into KiCad)
"""

from pathlib import Path

from skidl import ERC, Net, generate_netlist

from battery_sense import battery_sense
from supply import supply


BUILD_DIR = Path(__file__).resolve().parent / 'build'
NETLIST_PATH = BUILD_DIR / 'smart_pet_tag_v2_pilot.net'


def build() -> None:
    """Instantiate top-level nets and wire the pilot subcircuits."""
    v_usb = Net('V_USB')
    vddh = Net('VDDH')
    bat_plus = Net('BAT_PLUS')      # cell-direct, pre-D1/Q1
    p0_04_ain2 = Net('P0.04_AIN2')  # post-ECO sense pin (was P0.24)
    gnd = Net('GND')

    supply(v_usb, vddh, bat_plus, gnd)
    battery_sense(bat_plus, p0_04_ain2, gnd)


def main() -> None:
    BUILD_DIR.mkdir(parents=True, exist_ok=True)
    build()
    ERC()
    generate_netlist(file_=str(NETLIST_PATH))
    print(f'wrote {NETLIST_PATH}')


if __name__ == '__main__':
    main()
