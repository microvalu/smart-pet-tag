"""SKiDL encoding of the smart-pet-tag board.

One subcircuit per schematic section, plus a shared `nets` / `parts`
foundation. Top-level scripts in the parent directory (`tag.py`,
`pilot.py`) import from here.
"""

from .antenna import antenna
from .battery_sense import battery_sense
from .imu import imu
from .jtag import swd_header
from .led import led
from .mcu import mcu
from .nets import TagNets, make_nets
from .supply import supply
from .switches import switches
from .usb import usb

__all__ = [
    'antenna',
    'battery_sense',
    'imu',
    'led',
    'mcu',
    'supply',
    'swd_header',
    'switches',
    'usb',
    'TagNets',
    'make_nets',
]
