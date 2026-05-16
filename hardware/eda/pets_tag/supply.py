"""SUPPLY block — CR2477 power path with USB-C OR-ing mux.

Two source rails feed VDDH:

  - **Battery path**: CR2477 → Q1 (P-FET, ideal-diode-like switch) → VDDH.
    When V_USB is absent, R1 (10 kΩ) pulls Q1's gate to GND so the P-FET
    fully enhances (Rds(on) ~30 mΩ). U18 100 µF bulk cap rides BLE TX
    bursts.
  - **USB path**: V_USB (5 V) → BU33TD3WG-TR LDO (U7, 3.3 V) → D1
    Schottky → VDDH. R2 (1 kΩ) pulls Q1's gate up toward V_USB so the
    cell is disconnected while USB is plugged.

ECO audits expressed here (no schematic value changes — these are bench
verifications, the values stay where they were):

  - **ECO-3**: confirm Q1's gate biasing turns the P-FET fully on under
    battery-only operation. If wrong, the cell sources VDDH through the
    body diode (0.3-0.5 V drop) — both efficiency loss and #26-style
    brownout-under-TX-load.
  - **ECO-9**: U18 must be a low-leakage MLCC or low-leakage tantalum.
    Aluminum electrolytic at 100 µF would leak 10-100 µA and negate
    most of the cell budget.
  - **ECO-10** (optional): D1 1N5819WS → PMEG2010CT swap if the ~1-10 µA
    reverse leak at warm temps shows up in field measurements.
  - **ECO-11**: verify V_USB rail discharges to GND when cable is
    unplugged so the LDO doesn't parasitically draw from the cell.

DC/DC inductor work (ECO-2/8) lives in `mcu.py` since DCC/DCCH are MCU
pins.
"""

from skidl import Net, Part, subcircuit

from .nets import TagNets
from .parts import c_tmpl, r_tmpl


@subcircuit
def supply(n: TagNets) -> None:
    r = r_tmpl()
    c = c_tmpl()

    # --- Cell + bulk cap ---
    cr2477 = Part(
        'Device', 'Battery_Cell',
        value='CR2477',
        ref='H1',
        footprint='Battery:BatteryHolder_Keystone_1058_1x2477',
    )
    cr2477[1] += n.bat_plus
    cr2477[2] += n.gnd

    u18 = c(
        value='100uF',
        ref='U18',
        footprint='Capacitor_SMD:C_1206_3216Metric',
    )  # ECO-9: must be low-leakage MLCC / tantalum, NOT aluminum electrolytic.
    u18[1] += n.bat_plus
    u18[2] += n.gnd

    # --- Battery-side P-FET (ideal-diode-like switch) ---
    # KiCad `Q_PMOS` symbol — pin numbers are letters G/S/D.
    q1 = Part(
        'Device', 'Q_PMOS',
        value='RRR030P03TL-VB',
        ref='Q1',
        footprint='Package_TO_SOT_SMD:SOT-23',
    )
    q1_gate = Net('Q1_GATE')
    q1['G'] += q1_gate
    q1['S'] += n.bat_plus
    q1['D'] += n.vddh

    # ECO-3 audit: confirm this gate-bias topology turns Q1 fully ON when
    # V_USB == 0 V and OFF when V_USB ≈ 5 V at the lowest expected cell V.
    q1_gate & r(value='10k', ref='R1') & n.gnd
    q1_gate & r(value='1k',  ref='R2') & n.v_usb

    # --- USB LDO branch ---
    # BU33TD3WG-TR isn't in stock KiCad libs; `TLV70012_SOT23-5` has the
    # identical SOT-23-5 pinout (1=IN, 2=GND, 3=EN, 4=NC, 5=OUT) so the
    # netlist + footprint stay correct. `value=` carries the real P/N.
    u7 = Part(
        'Regulator_Linear', 'TLV70012_SOT23-5',
        value='BU33TD3WG-TR',
        ref='U7',
        footprint='Package_TO_SOT_SMD:SOT-23-5',
    )
    ldo_out = Net('LDO_OUT')
    u7['IN'] += n.v_usb
    u7['GND'] += n.gnd
    u7['EN'] += n.v_usb     # always-on while USB plugged (BU33: STBY pin)
    u7['OUT'] += ldo_out

    c(value='4.7uF', ref='C24')[1, 2] += n.v_usb, n.gnd
    c(value='4.7uF', ref='C23')[1, 2] += ldo_out, n.gnd

    # --- OR-ing Schottky from LDO output to VDDH ---
    d1 = Part(
        'Device', 'D_Schottky',
        value='1N5819WS',                # ECO-10 candidate: PMEG2010CT
        ref='D1',
        footprint='Diode_SMD:D_SOD-323',
    )
    d1['A'] += ldo_out
    d1['K'] += n.vddh
