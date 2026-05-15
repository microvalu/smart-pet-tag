"""MCU block — nRF52840 with VDDH-mode DC/DC, clocks, decoupling, NFC tie-down.

Encodes the MCU section of `SCH_Schematic1_2026-04-28.pdf` with these
ECO fixes baked in:

- **ECO-2**: DC/DC inductor network. Schematic shows L3 = 10 µH and
  L4 = 10 nH. The 10 nH value is RF-scale and almost certainly the cause
  of the BLE-advertising failure when `POWER_DC_DC_ENABLE=true`. Per
  Nordic VDDH-mode reference design (nRF52840 reference, Figure 24-25),
  both the DCC↔DCCH and DCC↔DEC4 (high-V to low-V regulator output)
  inductors should be 10 µH. **L4 is corrected to 10 µH here.**

- **ECO-7**: NFC pins P0.09 / P0.10 tied to GND through 100 Ω each so
  the NFC peripheral doesn't keep them biased in input mode (~1–5 µA
  always-on otherwise). Firmware-side companion (`UICR.NFCPINS = 0`)
  is split out per the user's scope decision.

- **ECO-8**: C9 corrected from 1 pF (schematic typo) to 1 µF. Nordic
  reference design specifies 1 µF on DCCH; 1 pF would not stabilise
  the high-V regulator.

The pin map matches `../firmware/config.h` (custom-PCB profile).
"""

from skidl import Net, Part, TEMPLATE, subcircuit

from nets import TagNets


@subcircuit
def mcu(n: TagNets) -> None:
    """Place and wire the nRF52840 with all decoupling, crystals, DC/DC."""
    r = Part('Device', 'R', dest=TEMPLATE,
             footprint='Resistor_SMD:R_0402_1005Metric')
    c = Part('Device', 'C', dest=TEMPLATE,
             footprint='Capacitor_SMD:C_0402_1005Metric')
    l = Part('Device', 'L', dest=TEMPLATE,
             footprint='Inductor_SMD:L_0603_1608Metric')

    u2 = Part('MCU_Nordic', 'nRF52840',
              ref='U2',
              footprint='Package_DFN_QFN:Nordic_AQFN-73-1EP_7x7mm_P0.5mm_EP4.4x4.4mm')

    # --- Power pins ---
    # VDDH-mode: high-voltage rail goes to VDDH; all VDD pins are powered
    # by the internal REG0 stage and need a single 4.7 µF cap each.
    u2['VDDH'] += n.vddh
    for vdd_pin in u2.get_pins(name='VDD'):
        vdd_pin += Net('VDD_INT')  # internal 1.8 V rail (REG1 output) — see DEC4
    for vss in u2.get_pins(name='VSS'):
        vss += n.gnd
    u2['VSS_PA'] += n.gnd

    # VBUS / USB — left disconnected in this rev (custom PCB doesn't use the
    # nRF's native USB-CDC; programming is over SWD).
    u2['VBUS'] += Net('VBUS_NC')
    u2['D+'] += Net('USB_DP_NC')
    u2['D-'] += Net('USB_DN_NC')
    u2['DECUSB'] += Net('DECUSB')  # internal USB regulator cap node

    # --- VDDH bypass: 4.7 µF + 100 nF (C8, C11) ---
    c(value='4.7uF', ref='C8',
      footprint='Capacitor_SMD:C_0603_1608Metric')[1, 2] += n.vddh, n.gnd
    c(value='100nF', ref='C11')[1, 2] += n.vddh, n.gnd

    # --- DC/DC high-V stage (REG0): VDDH → DCCH → DCC → internal VDD ---
    # ECO-8: C9 1 pF → 1 µF (Nordic ref). DCCH bypass.
    c(value='1uF', ref='C9')[1, 2] += u2['DCCH'], n.gnd     # was 1 pF — typo
    c(value='4.7uF', ref='C20',
      footprint='Capacitor_SMD:C_0603_1608Metric')[1, 2] += u2['DCCH'], n.gnd
    u2['DCCH'] += n.vddh  # DCCH is the high-V switching node, tied to VDDH

    # ECO-2: L4 10 nH → 10 µH (Nordic ref). DCC↔DCCH high-V inductor.
    # Place L4 between DCC and DCCH switching nodes per nRF52840 ref Fig 24.
    l(value='10uH', ref='L4',
      footprint='Inductor_SMD:L_0805_2012Metric')[1, 2] += u2['DCC'], u2['DCCH']

    # REG1 low-V stage: DCC ↔ DEC4 via L3 (10 µH, looks correct in schematic)
    l(value='10uH', ref='L3',
      footprint='Inductor_SMD:L_0805_2012Metric')[1, 2] += u2['DCC'], u2['DEC4']
    c(value='2.2uF', ref='C15')[1, 2] += u2['DEC4'], n.gnd

    # --- Internal decoupling caps (DEC1–DEC6) per nRF52840 ref design ---
    c(value='100nF', ref='C12')[1, 2] += u2['DEC1'], n.gnd
    c(value='100nF', ref='C18')[1, 2] += u2['DEC2'], n.gnd
    c(value='100nF', ref='C17')[1, 2] += u2['DEC3'], n.gnd
    c(value='1uF',   ref='C14')[1, 2] += u2['DEC5'], n.gnd
    c(value='100nF', ref='C16')[1, 2] += u2['DEC6'], n.gnd
    # DECUSB needs its own cap even when USB unused (otherwise USB reg may
    # latch on at power-up). 4.7 µF per Nordic ref.
    c(value='4.7uF', ref='C21')[1, 2] += u2['DECUSB'], n.gnd

    # --- 32.768 kHz LF crystal (XL1 / XL2 → P0.00 / P0.01) ---
    xl = Part('Device', 'Crystal', value='32.768kHz', ref='Y1',
              footprint='Crystal:Crystal_SMD_3215-2Pin_3.2x1.5mm')
    xl[1, 2] += u2['XL1/P0.00'], u2['XL2/P0.01']
    c(value='15pF', ref='C4')[1, 2] += u2['XL1/P0.00'], n.gnd
    c(value='15pF', ref='C5')[1, 2] += u2['XL2/P0.01'], n.gnd

    # --- 32 MHz HF crystal (XC1 / XC2) ---
    xh = Part('Device', 'Crystal', value='32MHz', ref='Y2',
              footprint='Crystal:Crystal_SMD_3225-4Pin_3.2x2.5mm')
    xh[1, 2] += u2['XC1'], u2['XC2']
    c(value='15pF', ref='C6')[1, 2] += u2['XC1'], n.gnd
    c(value='15pF', ref='C7')[1, 2] += u2['XC2'], n.gnd

    # --- Antenna pin (RF) ---
    u2['ANT'] += Net('ANT')   # picked up by antenna.py matching network

    # --- Functional pin assignments (custom-PCB profile) ---
    u2['AIN2/P0.04'] += n.p0_04_ain2   # ECO-1: post-ECO battery sense
    u2['P0.13'] += n.p0_13_boot
    u2['P0.15'] += n.p0_15_mp_int
    u2['P0.17'] += n.p0_17_sda
    u2['P0.20'] += n.p0_20_scl
    u2['TRACEDATA0/P1.00'] += n.p1_00_led1

    # --- SWD ---
    u2['SWDIO'] += n.swdio
    u2['SWDCLK'] += n.swdclk
    # nRESET on P0.18 — connected to RESET button via switches.py.
    # KiCad symbol names this pin `P0.18/~{RESET}` (`~{}` is its overline
    # syntax); using the QFN pin number AC13 is less brittle.
    u2['AC13'] += n.nreset

    # --- ECO-7: NFC pin tie-down (P0.09, P0.10 → GND through 100 Ω) ---
    # Holds the NFC inputs at 0 V so the peripheral can't keep them biased
    # (~1-5 µA always-on otherwise). Firmware must also clear UICR.NFCPINS
    # (tracked separately).
    r(value='100R', ref='R_NFC1')[1, 2] += u2['NFC1/P0.09'], n.gnd
    r(value='100R', ref='R_NFC2')[1, 2] += u2['NFC2/P0.10'], n.gnd
