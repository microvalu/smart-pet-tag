"""J-LINK / SWD header — 5-pin SWD test points for nRF52840 programming.

Pinout matches the J-LINK section of `SCH_Schematic1_2026-04-28.pdf`:
    1 = VDDH (Vtarget reference)
    2 = SWDIO
    3 = SWDCLK
    4 = nRESET
    5 = GND

No ECO changes — debug header is correct as-is.
"""

from skidl import Part, subcircuit

from .nets import TagNets


@subcircuit
def swd_header(n: TagNets) -> None:
    j = Part('Connector_Generic', 'Conn_01x05',
             value='SWD-5P',
             ref='J_SWD',
             footprint='Connector_PinHeader_1.27mm:PinHeader_1x05_P1.27mm_Vertical')
    j[1] += n.vddh
    j[2] += n.swdio
    j[3] += n.swdclk
    j[4] += n.nreset
    j[5] += n.gnd
