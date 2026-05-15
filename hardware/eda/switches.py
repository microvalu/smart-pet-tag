"""Switch section — RESET, USER, BOOT push-buttons.

Three pull-up + push-button + decoupling cap legs. No ECO changes here —
pullups are 10 kΩ which is correct (no static current when buttons are
released; the RC debounce caps see only the bounce transient).

- **SW1 / R5 / C10**  → nRESET (P0.18). 10 kΩ pull-up + 100 nF debounce.
- **SW2 / R21**       → user button (`SW1` net, to whatever GPIO the
  firmware decides). 10 kΩ pull-up.
- **SW3 / R19 / C33** → BOOT (P0.13). 10 kΩ pull-up + 100 nF debounce.
"""

from skidl import Net, Part, TEMPLATE, subcircuit

from nets import TagNets


@subcircuit
def switches(n: TagNets) -> None:
    r = Part('Device', 'R', dest=TEMPLATE,
             footprint='Resistor_SMD:R_0402_1005Metric')
    c = Part('Device', 'C', dest=TEMPLATE,
             footprint='Capacitor_SMD:C_0402_1005Metric')
    sw = Part('Switch', 'SW_Push', dest=TEMPLATE,
              footprint='Button_Switch_SMD:SW_SPST_PTS810')

    # --- SW1 RESET → nRESET (P0.18) ---
    sw1 = sw(ref='SW1')
    sw1[1] += n.nreset
    sw1[2] += n.gnd
    r(value='10k', ref='R5')[1, 2] += n.nreset, n.vddh
    c(value='100nF', ref='C10')[1, 2] += n.nreset, n.gnd

    # --- SW2 user button (net 'SW1_USER' — to a GPIO, TBD which) ---
    user_btn = Net('SW1_USER')
    sw2 = sw(ref='SW2')
    sw2[1] += user_btn
    sw2[2] += n.gnd
    r(value='10k', ref='R21')[1, 2] += user_btn, n.vddh

    # --- SW3 BOOT → P0.13 ---
    sw3 = sw(ref='SW3')
    sw3[1] += n.p0_13_boot
    sw3[2] += n.gnd
    r(value='10k', ref='R19')[1, 2] += n.p0_13_boot, n.vddh
    c(value='100nF', ref='C33')[1, 2] += n.p0_13_boot, n.gnd
