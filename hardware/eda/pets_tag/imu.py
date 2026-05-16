"""IMU block — MPU6050 6-axis accel/gyro on I²C.

ECO fixes baked in:

- **ECO-4** (optional, off by default): adds a P-FET load switch on MPU
  VDD so firmware can fully cut MPU power in shipping/ultra-still modes.
  Saves ~5–9 µA continuous when engaged. Pass `with_load_switch=True` to
  enable; the gate net `MPU_PWR_EN_n` is wired out for the MCU GPIO.
  Default off (no switch — direct VDDH connection) because the firmware
  companion change is out of scope for the ECO.

- **ECO-5**: AUX bus pullups (old R16, R17) **omitted**. The aux I²C
  master mode is unused — no external magnetometer in this design. Pads
  reserved for future expansion but not populated.

- **ECO-6**: main I²C pullups raised from **4.7 kΩ → 10 kΩ** (still well
  inside rise-time budget at our bus speed; halves the low-phase current).

Other components mirror `SCH_Schematic1_2026-04-28.pdf`:
- C16/C17 100 nF on VDD/VLOGIC (already in MCU block; here C30 10 µF bulk)
- C29 4.7 µF on REGOUT (required for MPU's internal regulator)
- C28 2200 pF on CPOUT (required for charge pump)
"""

from skidl import Net, Part, subcircuit

from .nets import TagNets
from .parts import c_tmpl, r_tmpl


@subcircuit
def imu(n: TagNets, with_load_switch: bool = False) -> None:
    r = r_tmpl()
    c = c_tmpl()

    u6 = Part(
        "Sensor_Motion",
        "MPU-6050",
        ref="U6",
        footprint="Package_LGA:QFN-24-1EP_4x4mm_P0.5mm_EP2.7x2.7mm",
    )

    # --- MPU supply ---
    if with_load_switch:
        # ECO-4: P-FET load switch (firmware GPIO drives gate; active-low).
        # Source = VDDH, drain = MPU_VDD, gate = GPIO from MCU.
        mpu_vdd = Net("MPU_VDD")
        mpu_pwr_en_n = Net("MPU_PWR_EN_n")
        q_mpu = Part(
            "Device",
            "Q_PMOS",
            value="AO3401A",
            ref="Q_MPU",
            footprint="Package_TO_SOT_SMD:SOT-23",
        )
        q_mpu["S"] += n.vddh
        q_mpu["D"] += mpu_vdd
        q_mpu["G"] += mpu_pwr_en_n
        # Gate pull-up to source so MPU is OFF by default; firmware must
        # drive gate low to enable.
        r(value="100k", ref="R_MPU_PU")[1, 2] += mpu_pwr_en_n, n.vddh
    else:
        mpu_vdd = n.vddh

    u6["VDD"] += mpu_vdd
    u6["VLOGIC"] += mpu_vdd
    u6["GND"] += n.gnd
    u6["AD0"] += n.gnd  # I²C address = 0x68
    u6["FSYNC"] += n.gnd  # unused

    # --- Named MPU internal nets ---
    regout = Net("REGOUT")
    cpout = Net("CPOUT")
    u6["REGOUT"] += regout
    u6["CPOUT"] += cpout

    # --- Required MPU support caps ---
    c(value="10uF", ref="C30", footprint="Capacitor_SMD:C_0603_1608Metric")[1, 2] += (
        mpu_vdd,
        n.gnd,
    )
    c(value="100nF", ref="C26")[1, 2] += mpu_vdd, n.gnd
    c(value="4.7uF", ref="C29")[1, 2] += regout, n.gnd     # REGOUT cap
    c(value="2200pF", ref="C28")[1, 2] += cpout, n.gnd     # CPOUT charge pump

    # --- I²C main bus to MCU ---
    u6["SDA"] += n.p0_17_sda
    u6["SCL"] += n.p0_20_scl
    u6["INT"] += n.p0_15_mp_int

    # ECO-6: 4.7 kΩ → 10 kΩ pullups (R12, R13).
    r(value="10k", ref="R12")[1, 2] += n.p0_17_sda, mpu_vdd
    r(value="10k", ref="R13")[1, 2] += n.p0_20_scl, mpu_vdd

    # ECO-5: AUX bus pullups (R16, R17) intentionally NOT placed.
    # AUX_DA/AUX_CL left floating — MPU defaults them to inputs when no
    # master-mode magnetometer is configured. No external connections.
    u6["AUX_DA"] += Net("AUX_DA_NC")
    u6["AUX_CL"] += Net("AUX_CL_NC")

    # CLKIN unused
    u6["CLKIN"] += Net("CLKIN_NC")
