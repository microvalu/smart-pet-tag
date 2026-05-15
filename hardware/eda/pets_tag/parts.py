"""Shared SKiDL part templates.

Every subcircuit needs the same generic R / C / L building blocks with
the same default footprint. Defining them once here means a footprint
change (e.g. 0402 → 0603 for v3) is a one-line edit, not a sweep across
ten modules.

For one-off footprints (the 0603 bulk caps on the supply rail, the
0805 inductors on the DC/DC), instantiate from these templates and
override `footprint=...` at the call site. The non-generic parts
(`nRF52840`, `MPU-6050`, etc.) stay inline in their owning subcircuit —
factoring them out doesn't reduce duplication, it adds indirection.
"""

from skidl import Part, TEMPLATE


def r_tmpl() -> Part:
    """Generic 0402 resistor template."""
    return Part(
        'Device', 'R',
        dest=TEMPLATE,
        footprint='Resistor_SMD:R_0402_1005Metric',
    )


def c_tmpl() -> Part:
    """Generic 0402 ceramic-cap template."""
    return Part(
        'Device', 'C',
        dest=TEMPLATE,
        footprint='Capacitor_SMD:C_0402_1005Metric',
    )


def l_tmpl() -> Part:
    """Generic 0603 inductor template (override for DC/DC switchers etc.)."""
    return Part(
        'Device', 'L',
        dest=TEMPLATE,
        footprint='Inductor_SMD:L_0603_1608Metric',
    )
