"""Battery-sense subcircuit (post-ECO #66 widened).

Replaces the existing R14 (1 kΩ) / R15 (300 Ω) divider on P0.24 with a
high-impedance equivalent on P0.04 / AIN2, plus a small SAR sample-and-hold
reservoir cap from the midpoint to GND.

Why the change:
  pre-ECO:  I = 3.0 V / (1 kΩ + 300 Ω) ≈ 2.31 mA continuous from cell+
  post-ECO: I = 3.0 V / (1 MΩ + 300 kΩ) ≈ 2.31 µA — 1000× lower.

Why P0.04 / AIN2: P0.24 is digital-only on nRF52840; analogRead() falls
back to a floating SAADC mux node and returns noise. AIN2 is a real SAADC
input on the same package edge — shortest possible bodge trace.

Why the 10 nF cap: the new divider's Thévenin source impedance is 231 kΩ,
inside the 40 µs TACQ ceiling but only just; the cap gives the SAR S/H a
local low-Z reservoir so the read is robust regardless of cell load.

Tap point: cell-direct (BAT+ before D1 Schottky and Q1 PFET), so the
reading reflects the cell terminal voltage, not the post-power-mux rail.
"""

from skidl import Part, subcircuit, TEMPLATE


R_TOP_VALUE = '1M'        # was 1k — ECO-1
R_BOT_VALUE = '300k'      # was 300R — ECO-1
C_FILT_VALUE = '10nF'     # new — ECO-1 (SAR S/H reservoir)


@subcircuit
def battery_sense(bat_plus, ain, gnd):
    """High-impedance battery divider with S/H cap.

    Args:
        bat_plus: cell-direct rail (BAT+, pre-D1, pre-Q1).
        ain:      SAADC analog input net (must map to a real AINn pin;
                  the pilot wires this to P0.04 / AIN2).
        gnd:      ground.
    """
    r_tmpl = Part(
        'Device', 'R',
        dest=TEMPLATE,
        footprint='Resistor_SMD:R_0402_1005Metric',
    )
    c_tmpl = Part(
        'Device', 'C',
        dest=TEMPLATE,
        footprint='Capacitor_SMD:C_0402_1005Metric',
    )

    r_top = r_tmpl(value=R_TOP_VALUE, ref='R14')
    r_bot = r_tmpl(value=R_BOT_VALUE, ref='R15')
    c_filt = c_tmpl(value=C_FILT_VALUE, ref='C_BAT_FILT')

    bat_plus & r_top & ain & r_bot & gnd
    ain & c_filt & gnd
