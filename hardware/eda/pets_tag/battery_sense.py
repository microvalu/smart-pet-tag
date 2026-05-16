"""Battery-sense subcircuit — post-ECO #66 widened target.

Replaces the as-built R14 (1 kΩ) / R15 (300 Ω) divider on P0.24 with a
high-impedance equivalent on P0.04 / AIN2 plus a small SAR S/H reservoir
cap.

  pre-ECO:  I = 3.0 V / (1 kΩ + 300 Ω)   ≈ 2.31 mA continuous from cell+
  post-ECO: I = 3.0 V / (1 MΩ + 300 kΩ)  ≈ 2.31 µA  (1000× lower)

Why P0.04 / AIN2: P0.24 is digital-only on nRF52840; `analogRead()` falls
back to a floating SAADC mux node and returns noise. AIN2 is a real
SAADC input on the same package edge — shortest possible bodge trace.

Why 10 nF: the new Thévenin source impedance is 231 kΩ, just inside the
40 µs TACQ ceiling. The cap gives the SAR S/H a local low-Z reservoir
so the read is robust regardless of cell load.

Tap point: cell-direct (BAT+ before D1 Schottky and Q1 PFET) — the read
reflects cell terminal voltage, not the post-mux rail.
"""

from skidl import subcircuit

from .nets import TagNets
from .parts import c_tmpl, r_tmpl


R_TOP_VALUE = '1M'        # was 1k    — ECO-1
R_BOT_VALUE = '300k'      # was 300R  — ECO-1
C_FILT_VALUE = '10nF'     # new       — ECO-1


@subcircuit
def battery_sense(n: TagNets) -> None:
    r = r_tmpl()
    c = c_tmpl()

    r_top = r(value=R_TOP_VALUE, ref='R14')
    r_bot = r(value=R_BOT_VALUE, ref='R15')
    c_filt = c(value=C_FILT_VALUE, ref='C_BAT_FILT')

    n.bat_plus & r_top & n.p0_04_ain2 & r_bot & n.gnd
    n.p0_04_ain2 & c_filt & n.gnd
