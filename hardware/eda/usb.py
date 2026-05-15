"""USB-C section — power-only receptacle with ESD/TVS protection.

Mirrors `SCH_Schematic1_2026-04-28.pdf` USB section. The custom PCB uses
USB only for power (programming is over SWD), so D+/D- are protected but
not routed to the MCU. CC1/CC2 carry the 5.1 kΩ pulldowns that declare
this device as a USB-C sink.

No ECO changes in this block — the USB path is correct on the as-built
schematic.
"""

from skidl import Net, Part, TEMPLATE, subcircuit

from nets import TagNets


@subcircuit
def usb(n: TagNets) -> None:
    r = Part('Device', 'R', dest=TEMPLATE,
             footprint='Resistor_SMD:R_0402_1005Metric')
    c = Part('Device', 'C', dest=TEMPLATE,
             footprint='Capacitor_SMD:C_0402_1005Metric')

    # --- USB-C receptacle (mid-mount, vertical) ---
    j1 = Part('Connector', 'USB_C_Receptacle',
              value='918-418K2024S40000',
              ref='USBC1',
              footprint='Connector_USB:USB_C_Receptacle_HRO_TYPE-C-31-M-12')
    j1['VBUS'] += n.v_usb
    j1['GND'] += n.gnd
    j1['SHIELD'] += n.gnd

    # Data lines run through the ESD protection IC; collect into D_P_RAW /
    # D_N_RAW first (USB-C has 2 of each because the cable can flip).
    d_p_raw = Net('D_P_RAW')
    d_n_raw = Net('D_N_RAW')
    j1['D+'] += d_p_raw
    j1['D-'] += d_n_raw
    # Unused side-band pins
    j1['SBU1'] += Net('SBU1_NC')
    j1['SBU2'] += Net('SBU2_NC')
    # TX/RX SuperSpeed pairs unused (USB 2.0 only) — collect every pin
    # whose name matches and tie to a no-connect net.
    ss_nc = Net('USB_SS_NC')
    for pin_name in ('TX1+', 'TX1-', 'TX2+', 'TX2-',
                     'RX1+', 'RX1-', 'RX2+', 'RX2-'):
        pins = j1.get_pins(name=pin_name)
        if pins is None:
            continue
        # SKiDL returns a Pin or a list of Pins depending on count.
        for p in (pins if isinstance(pins, list) else [pins]):
            p += ss_nc

    # CC1 / CC2: 5.1 kΩ pulldowns (Rd) — declares sink role to USB host.
    r(value='5.1k', ref='R6')[1, 2] += j1['CC1'], n.gnd
    r(value='5.1k', ref='R7')[1, 2] += j1['CC2'], n.gnd

    # --- VBUS bulk decoupling ---
    c(value='10uF', ref='C31',
      footprint='Capacitor_SMD:C_0603_1608Metric')[1, 2] += n.v_usb, n.gnd

    # --- TVS on V_USB rail (D3 SMF5.0A) ---
    # Stock libs don't have SMF5.0A; generic D_TVS works.
    d3 = Part('Device', 'D_TVS',
              value='SMF5.0A',
              ref='D3',
              footprint='Diode_SMD:D_SOD-123')
    d3[1] += n.v_usb
    d3[2] += n.gnd

    # --- USBLC6-2P6 ESD protection on D+/D- ---
    # Pin map (SOT-23-6 per datasheet):
    #   1 = I/O1 (D+ to PHY)        4 = I/O2 (D- to PHY)
    #   2 = GND                     5 = VBUS (rail clamp)
    #   3 = I/O2 (D- from connector)  6 = I/O1 (D+ from connector)
    d2 = Part('Power_Protection', 'USBLC6-2P6',
              ref='D2',
              footprint='Package_TO_SOT_SMD:SOT-23-6')
    d2[2] += n.gnd
    d2[5] += n.v_usb
    d2[6] += d_p_raw    # from USB-C
    d2[3] += d_n_raw
    # Cleaned data lines (would go to MCU D+/D- in a USB-CDC design;
    # left disconnected here since we use SWD for programming).
    d2[1] += Net('D_P_CLEAN_NC')
    d2[4] += Net('D_N_CLEAN_NC')
