"""SUPPLY block — CR2477 power path with USB-C OR-ing mux.

Two source rails feed VDDH:

  - **Battery path**: CR2477 → Q1 (P-FET, ideal-diode-like switch) → VDDH.
    When V_USB is absent, R1 (10 kΩ) pulls Q1's gate to GND so the P-FET
    fully enhances (Rds(on) ~30 mΩ) and the cell feeds VDDH directly. The
    100 µF bulk cap (U18) sits across the cell to ride out BLE TX bursts.

  - **USB path**: V_USB (5 V) → BU33TD3WG-TR LDO (U7, 3.3 V) → D1 Schottky
    OR-ing diode → VDDH. When V_USB is present, R2 (1 kΩ) pulls Q1's gate
    up toward V_USB so the P-FET turns off and disconnects the cell.

ECO items expressed (or audited) here:
  - **ECO-3**: gate biasing of Q1 — confirm VGS ≤ -1.5 V on battery at the
    lowest operating cell voltage (~2.4 V cutoff). If wrong, the cell
    sources VDDH through Q1's body diode (0.3-0.5 V drop) → both efficiency
    loss and #26-style brownout-under-TX-load.
  - **ECO-9**: U18 must be a low-leakage MLCC (X5R / X7R) or low-leakage
    tantalum. 100 µF aluminum electrolytic would leak 10-100 µA and negate
    a chunk of the budget.
  - **ECO-10** (optional): D1 1N5819WS → PMEG2010CT swap if the ~1-10 µA
    reverse-leak at warm temps shows up in field measurements.
  - **ECO-11**: verify V_USB rail discharges to GND when cable is unplugged
    so the LDO doesn't parasitically draw from the cell.

The DC/DC inductor/cap network (DCC, DCCH, DEC6, L3, L4, C9) lives on the
MCU side, not in this block — it'll be in `mcu.py` when that subcircuit is
encoded. Documented for now in the widened ECO #66 (ECO-2 and ECO-8).
"""

from skidl import Net, Part, subcircuit, TEMPLATE


@subcircuit
def supply(v_usb, vddh, bat_plus, gnd):
    """USB ⟂ battery power mux for nRF52840 VDDH-mode.

    Args:
        v_usb:    V_USB rail (5 V when cable connected, ~0 V otherwise).
        vddh:     output rail feeding the MCU's VDDH pin.
        bat_plus: cell-direct sense tap (also fed by the battery_sense
                  subcircuit elsewhere — same physical net).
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

    # --- Cell + bulk cap ---
    cr2477 = Part(
        'Device', 'Battery_Cell',
        value='CR2477',
        ref='H1',
        footprint='Battery:BatteryHolder_Keystone_1058_1x2477',
    )
    cr2477[1] += bat_plus
    cr2477[2] += gnd

    u18 = c_tmpl(
        value='100uF',
        ref='U18',
        footprint='Capacitor_SMD:C_1206_3216Metric',
    )  # ECO-9: must be low-leakage MLCC / tantalum, NOT aluminum.
    u18[1] += bat_plus
    u18[2] += gnd

    # --- Battery-side P-FET (ideal-diode-like switch) ---
    # Stock KiCad `Q_PMOS` symbol — pin numbers are letters G/S/D.
    q1 = Part(
        'Device', 'Q_PMOS',
        value='RRR030P03TL-VB',
        ref='Q1',
        footprint='Package_TO_SOT_SMD:SOT-23',
    )
    q1_gate = Net('Q1_GATE')
    q1['G'] += q1_gate
    q1['S'] += bat_plus
    q1['D'] += vddh

    r1 = r_tmpl(value='10k', ref='R1')
    r2 = r_tmpl(value='1k', ref='R2')
    # ECO-3 audit: confirm this gate-bias topology turns Q1 fully ON when
    # V_USB == 0 V and OFF when V_USB ≈ 5 V at the lowest expected cell V.
    q1_gate & r1 & gnd
    q1_gate & r2 & v_usb

    # --- USB LDO branch ---
    # `BU33TD3WG-TR` is a Rohm-specific part not in the stock KiCad libs.
    # `TLV70012_SOT23-5` has the identical SOT-23-5 pin layout (1=IN, 2=GND,
    # 3=EN, 4=NC, 5=OUT) so the netlist + footprint match. `value=` carries
    # the real manufacturer P/N so the BOM stays correct.
    u7 = Part(
        'Regulator_Linear', 'TLV70012_SOT23-5',
        value='BU33TD3WG-TR',
        ref='U7',
        footprint='Package_TO_SOT_SMD:SOT-23-5',
    )
    ldo_out = Net('LDO_OUT')
    u7['IN'] += v_usb
    u7['GND'] += gnd
    u7['EN'] += v_usb       # always-on while USB plugged (BU33: STBY pin)
    u7['OUT'] += ldo_out

    c24 = c_tmpl(value='4.7uF', ref='C24')
    c24[1] += v_usb
    c24[2] += gnd

    c23 = c_tmpl(value='4.7uF', ref='C23')
    c23[1] += ldo_out
    c23[2] += gnd

    # --- OR-ing Schottky from LDO output to VDDH ---
    d1 = Part(
        'Device', 'D_Schottky',
        value='1N5819WS',     # ECO-10 candidate: PMEG2010CT for lower Ir
        ref='D1',
        footprint='Diode_SMD:D_SOD-323',
    )
    d1['A'] += ldo_out
    d1['K'] += vddh
