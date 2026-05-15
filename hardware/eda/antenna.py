"""Antenna section — chip antenna + pi-network match.

Mirrors `SCH_Schematic1_2026-04-28.pdf` ANT section. The matching network
values (L1 = 3.9 nH, C1 = 0.8 pF, C2 = 0.5 pF, C3 = NC) are tuned for the
CA-C03 antenna at 2.4 GHz GHz with the existing PCB stackup. **These
values must be re-validated on the v2 board with a VNA** — RF matching
is layout-sensitive, not a pure schematic property.

No ECO changes here (values left as-is); the matching is a measurement
problem, not a redesign target.

R20 = 0 Ω serves as a place-holder series element for matching access; it
can be lifted during VNA bring-up to break the chain.
"""

from skidl import Net, Part, TEMPLATE, subcircuit

from nets import TagNets


@subcircuit
def antenna(n: TagNets, ant_pin: Net) -> None:
    """Connect the MCU's `ANT` pin through the matching network to the chip antenna.

    Args:
        n:       top-level nets (uses GND).
        ant_pin: net coming out of the MCU's `ANT` pin (see `mcu.py`).
    """
    r = Part('Device', 'R', dest=TEMPLATE,
             footprint='Resistor_SMD:R_0402_1005Metric')
    c = Part('Device', 'C', dest=TEMPLATE,
             footprint='Capacitor_SMD:C_0402_1005Metric')
    l = Part('Device', 'L', dest=TEMPLATE,
             footprint='Inductor_SMD:L_0402_1005Metric')

    # Internal nodes of the matching network
    n1 = Net('ANT_N1')   # between L1 and the antenna feed
    feed = Net('ANT_FEED')

    # ant_pin → C1 shunt → L1 series → C2 shunt → R20 (0Ω) → antenna
    c(value='0.8pF', ref='C1')[1, 2] += ant_pin, n.gnd
    l(value='3.9nH', ref='L1')[1, 2] += ant_pin, n1
    c(value='0.5pF', ref='C2')[1, 2] += n1, n.gnd
    # C3 not populated (footprint exists for future tuning)
    r(value='0R', ref='R20')[1, 2] += n1, feed

    # Chip antenna (CA-C03) — 2 pad: feed + GND.
    ant = Part('Device', 'Antenna',
               value='CA-C03',
               ref='ANT1',
               footprint='RF_Antenna:Johanson_2450AT43A100')
    ant[1] += feed
