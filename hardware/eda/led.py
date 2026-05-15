"""LED section — single status LED on P1.00.

R4 = 1 kΩ current-limit. ~1.5 mA when on at 3 V VDDH; firmware only
blinks LED1 on events (no idle indicator), so average contribution is
near zero. No ECO changes.
"""

from skidl import Part, subcircuit

from nets import TagNets


@subcircuit
def led(n: TagNets) -> None:
    led1 = Part('Device', 'LED',
                value='LED-Red-0603',
                ref='LED1',
                footprint='LED_SMD:LED_0603_1608Metric')
    r4 = Part('Device', 'R',
              value='1k',
              ref='R4',
              footprint='Resistor_SMD:R_0402_1005Metric')

    # LED1 active high: P1.00 → R4 → LED anode, cathode to GND.
    n.p1_00_led1 & r4 & led1['A']
    led1['K'] += n.gnd
