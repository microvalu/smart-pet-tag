"""Top-level — full smart-pet-tag v2 board, encoded in SKiDL.

Migrates `SCH_Schematic1_2026-04-28.pdf` into code with the widened
ECO #66 fixes baked in. Generates a KiCad netlist + dot diagram for
review and layout.

ECO summary (see hardware/eda/README.md for refdes mapping):
  - ECO-1: battery-sense divider 1k/300R → 1M/300k + 10nF S/H + reroute
           to P0.04/AIN2 (in battery_sense.py)
  - ECO-2: DC/DC inductor L4 10 nH → 10 µH (in mcu.py)
  - ECO-3: Q1 gate-bias audit note (in supply.py — values unchanged
           pending bench verification of the as-built topology)
  - ECO-4: optional MPU power switch (in imu.py — off by default)
  - ECO-5: AUX-bus pullups R16/R17 removed (in imu.py)
  - ECO-6: I²C pullups R12/R13 4.7k → 10k (in imu.py)
  - ECO-7: NFC pins tied to GND through 100 Ω (in mcu.py)
  - ECO-8: DCCH cap C9 1 pF → 1 µF (in mcu.py)
"""

from pathlib import Path

from skidl import (
    ERC,
    generate_dot,
    generate_netlist,
    generate_schematic,
    generate_svg,
)

from antenna import antenna
from battery_sense import battery_sense
from imu import imu
from jtag import swd_header
from led import led
from mcu import mcu
from nets import make_nets
from switches import switches
from supply import supply
from usb import usb


BUILD_DIR = Path(__file__).resolve().parent / 'build'
NETLIST_PATH = BUILD_DIR / 'smart_pet_tag_v2.net'
SVG_PATH = BUILD_DIR / 'smart_pet_tag_v2.svg'
SCH_PATH = BUILD_DIR / 'smart_pet_tag_v2.kicad_sch'
DOT_PATH = BUILD_DIR / 'smart_pet_tag_v2.dot'


def build() -> None:
    n = make_nets()

    supply(n.v_usb, n.vddh, n.bat_plus, n.gnd)
    battery_sense(n.bat_plus, n.p0_04_ain2, n.gnd)
    usb(n)
    mcu(n)
    imu(n, with_load_switch=False)   # flip to True once firmware companion lands
    switches(n)
    led(n)
    swd_header(n)

    # Antenna gets the ANT net from the MCU symbol (created inside mcu()).
    # Re-grab it by name so antenna.py doesn't have to know about MCU pins.
    from skidl import Net
    antenna(n, Net.get('ANT'))


def main() -> None:
    BUILD_DIR.mkdir(parents=True, exist_ok=True)
    build()
    ERC()

    generate_netlist(file_=str(NETLIST_PATH))
    print(f'wrote {NETLIST_PATH}')

    for fn, path, label in [
        (lambda: generate_svg(file_=str(SVG_PATH)), SVG_PATH, 'SVG'),
        (lambda: generate_schematic(file_=str(SCH_PATH)), SCH_PATH, 'KiCad schematic'),
        (lambda: generate_dot(file_=str(DOT_PATH)), DOT_PATH, 'Graphviz dot'),
    ]:
        try:
            fn()
            print(f'wrote {path}  ({label})')
        except Exception as e:
            print(f'skip  {path}  ({label}: {e.__class__.__name__}: {e})')


if __name__ == '__main__':
    main()
