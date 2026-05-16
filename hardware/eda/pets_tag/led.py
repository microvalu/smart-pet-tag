"""LED section — single status LED on P1.00.

R4 = 1 kΩ current-limit. ~1.5 mA when on at 3 V VDDH; firmware only
blinks LED1 on events (no idle indicator), so average contribution is
near zero. No ECO changes.
"""

from skidl import Part, subcircuit

from .nets import TagNets
from .parts import r_tmpl


@subcircuit
def led(n: TagNets) -> None:
    # Short `value=` so the rendered schematic doesn't crowd the symbol
    # (the footprint identifier belongs in `footprint=`, not `value=`).
    led1 = Part('Device', 'LED',
                value='Red',
                ref='LED1',
                footprint='LED_SMD:LED_0603_1608Metric')
    r4 = r_tmpl()(value='1k', ref='R4')

    # LED1 active high: P1.00 → R4 → LED anode, cathode to GND.
    n.p1_00_led1 & r4 & led1['A']
    led1['K'] += n.gnd
