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

from skidl import Net, Part, subcircuit

from .nets import TagNets
from .parts import c_tmpl, l_tmpl, r_tmpl


@subcircuit
def mcu(n: TagNets) -> None:
    """Place and wire the nRF52840 with all decoupling, crystals, DC/DC."""
    r = r_tmpl()
    c = c_tmpl()
    l = l_tmpl()

    u2 = Part('MCU_Nordic', 'nRF52840',
              ref='U2',
              footprint='Package_DFN_QFN:Nordic_AQFN-73-1EP_7x7mm_P0.5mm_EP4.4x4.4mm')

    # --- Named internal nets ---
    # Naming every wire that touches a decoupling cap so the rendered
    # schematic shows e.g. "DEC1" / "XL1" instead of SKiDL-auto-assigned
    # N$nn labels — major readability win for the engineer reviewing.
    vdd_int = Net('VDD_INT')      # internal 1.8 V rail (REG1 output → DEC4)
    decusb  = Net('DECUSB')
    dec1, dec2, dec3 = Net('DEC1'), Net('DEC2'), Net('DEC3')
    dec4, dec5, dec6 = Net('DEC4'), Net('DEC5'), Net('DEC6')
    dcc, dcch        = Net('DCC'), Net('DCCH')
    xl1, xl2         = Net('XL1'), Net('XL2')
    xc1, xc2         = Net('XC1'), Net('XC2')
    nfc1, nfc2       = Net('NFC1'), Net('NFC2')
    mcu_ant          = Net('ANT')   # picked up by antenna.py matching network

    # --- Power pins ---
    u2['VDDH'] += n.vddh
    for vdd_pin in u2.get_pins(name='VDD'):
        vdd_pin += vdd_int
    for vss in u2.get_pins(name='VSS'):
        vss += n.gnd
    u2['VSS_PA'] += n.gnd

    # VBUS / USB — left disconnected in this rev (custom PCB programs over SWD).
    u2['VBUS'] += Net('VBUS_NC')
    u2['D+'] += Net('USB_DP_NC')
    u2['D-'] += Net('USB_DN_NC')
    u2['DECUSB'] += decusb

    # --- VDDH bypass: 4.7 µF + 100 nF (C8, C11) ---
    c(value='4.7uF', ref='C8',
      footprint='Capacitor_SMD:C_0603_1608Metric')[1, 2] += n.vddh, n.gnd
    c(value='100nF', ref='C11')[1, 2] += n.vddh, n.gnd

    # --- DC/DC high-V stage (REG0): VDDH → DCCH → DCC → internal VDD ---
    # ECO-8: C9 1 pF → 1 µF (Nordic ref). DCCH bypass.
    u2['DCCH'] += dcch
    u2['DCC']  += dcc
    c(value='1uF', ref='C9')[1, 2] += dcch, n.gnd     # was 1 pF — typo
    c(value='4.7uF', ref='C20',
      footprint='Capacitor_SMD:C_0603_1608Metric')[1, 2] += dcch, n.gnd
    dcch += n.vddh  # DCCH is the high-V switching node, tied to VDDH

    # ECO-2: L4 10 nH → 10 µH (Nordic ref). DCC↔DCCH high-V inductor.
    l(value='10uH', ref='L4',
      footprint='Inductor_SMD:L_0805_2012Metric')[1, 2] += dcc, dcch

    # REG1 low-V stage: DCC ↔ DEC4 via L3 (10 µH)
    u2['DEC4'] += dec4
    l(value='10uH', ref='L3',
      footprint='Inductor_SMD:L_0805_2012Metric')[1, 2] += dcc, dec4
    c(value='2.2uF', ref='C15')[1, 2] += dec4, n.gnd

    # --- Internal decoupling caps (DEC1–DEC6) per nRF52840 ref design ---
    u2['DEC1'] += dec1
    u2['DEC2'] += dec2
    u2['DEC3'] += dec3
    u2['DEC5'] += dec5
    u2['DEC6'] += dec6
    c(value='100nF', ref='C12')[1, 2] += dec1, n.gnd
    c(value='100nF', ref='C18')[1, 2] += dec2, n.gnd
    c(value='100nF', ref='C17')[1, 2] += dec3, n.gnd
    c(value='1uF',   ref='C14')[1, 2] += dec5, n.gnd
    c(value='100nF', ref='C16')[1, 2] += dec6, n.gnd
    # DECUSB cap — required even when USB unused (USB reg may latch on otherwise).
    c(value='4.7uF', ref='C21')[1, 2] += decusb, n.gnd

    # --- 32.768 kHz LF crystal (XL1 / XL2 → P0.00 / P0.01) ---
    u2['XL1/P0.00'] += xl1
    u2['XL2/P0.01'] += xl2
    xl = Part('Device', 'Crystal', value='32.768kHz', ref='Y1',
              footprint='Crystal:Crystal_SMD_3215-2Pin_3.2x1.5mm')
    xl[1, 2] += xl1, xl2
    c(value='15pF', ref='C4')[1, 2] += xl1, n.gnd
    c(value='15pF', ref='C5')[1, 2] += xl2, n.gnd

    # --- 32 MHz HF crystal (XC1 / XC2) ---
    u2['XC1'] += xc1
    u2['XC2'] += xc2
    xh = Part('Device', 'Crystal', value='32MHz', ref='Y2',
              footprint='Crystal:Crystal_SMD_3225-4Pin_3.2x2.5mm')
    xh[1, 2] += xc1, xc2
    c(value='15pF', ref='C6')[1, 2] += xc1, n.gnd
    c(value='15pF', ref='C7')[1, 2] += xc2, n.gnd

    # --- Antenna pin (RF) ---
    u2['ANT'] += mcu_ant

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
    u2['NFC1/P0.09'] += nfc1
    u2['NFC2/P0.10'] += nfc2
    r(value='100R', ref='R_NFC1')[1, 2] += nfc1, n.gnd
    r(value='100R', ref='R_NFC2')[1, 2] += nfc2, n.gnd
