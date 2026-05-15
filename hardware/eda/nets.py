"""Central registry of top-level / pin-map nets.

Single source of truth for nets that cross subcircuit boundaries. Keeping
them in one place catches typos (`P0_04_AIN2` vs `P0.04_AIN2`) and makes
pin-map drift between hardware and firmware visible — every entry here
should correspond to a constant in `../firmware/config.h` (custom-PCB
profile).
"""

from dataclasses import dataclass

from skidl import Net


@dataclass(frozen=True)
class TagNets:
    """Top-level rails and named pin-map nets for the v2 board."""

    # Power rails
    vddh: Net
    v_usb: Net
    bat_plus: Net   # cell-direct (pre-D1, pre-Q1)
    gnd: Net

    # MCU sense / control pins (custom-PCB profile, see config.h)
    p0_04_ain2: Net       # battery sense (post-ECO; was P0.24)   — config.h ECO-1 target
    p0_13_boot: Net       # BOOT button                            — CUSTOM_PCB_BOOT_PIN=13
    p0_15_mp_int: Net     # MPU6050 data-ready INT                 — CUSTOM_PCB_MPU_INT_PIN=15
    p0_17_sda: Net        # MPU6050 SDA                            — CUSTOM_PCB_SDA_PIN=17
    p0_20_scl: Net        # MPU6050 SCL                            — CUSTOM_PCB_SCL_PIN=20
    p1_00_led1: Net       # status LED                             — CUSTOM_PCB_LED1_PIN=32 (=P1.00)

    # SWD test points
    swdio: Net
    swdclk: Net
    nreset: Net


def make_nets() -> TagNets:
    """Allocate every top-level net the design needs in one place."""
    return TagNets(
        vddh=Net('VDDH'),
        v_usb=Net('V_USB'),
        bat_plus=Net('BAT_PLUS'),
        gnd=Net('GND'),
        p0_04_ain2=Net('P0.04_AIN2'),
        p0_13_boot=Net('P0.13_BOOT'),
        p0_15_mp_int=Net('P0.15_MP_INT'),
        p0_17_sda=Net('P0.17_SDA'),
        p0_20_scl=Net('P0.20_SCL'),
        p1_00_led1=Net('P1.00_LED1'),
        swdio=Net('SWDIO'),
        swdclk=Net('SWDCLK'),
        nreset=Net('nRESET'),
    )
