"""Post-process a SKiDL-emitted `.kicad_sch` to populate the title block.

SKiDL's `generate_schematic(title=…)` only sets the Title field; the
other engineer-relevant fields (Date, Rev, Company, Comments) come from
KiCad's defaults — generic "Generated with SKIDL" placeholders. This
module rewrites those fields directly in the S-expression source so the
exported PDF / SVG carries proper engineering metadata.

Title-block fields populated:
    Title:    "Smart Pet Tag v2 — <Section Name>"
    Date:     today, ISO
    Rev:      "v2 (ECO #66 widened)"
    Company:  "Smart Pet Tag"
    Comment 1: section description / ECO refs
    Comment 2: source-file pointer back to the Python module
    Comment 3: git ref (branch + short SHA, when available)
    Comment 4: reproducibility command
"""

from __future__ import annotations

import datetime
import re
import subprocess
from pathlib import Path


# Long-form section names shown on the schematic title.
SECTION_TITLES: dict[str, str] = {
    'supply':        'Power Supply — CR2477 + USB-C OR-ing mux',
    'battery_sense': 'Battery Sense — High-Z divider on P0.04 (ECO-1)',
    'mcu':           'MCU — nRF52840 + DC/DC + crystals + decoupling',
    'imu':           'Inertial Sensor — MPU-6050 on I²C',
    'usb':           'USB-C — Power input + ESD protection',
    'switches':      'User Controls — Reset / User / Boot buttons',
    'led':           'Status LED — On P1.00',
    'antenna':       'Antenna — CA-C03 + π-network match',
    'swd_header':    'Debug Header — 5-pin SWD',
}

# Per-section descriptive comment (shows up as Comment 1 in the title block).
SECTION_DESCRIPTIONS: dict[str, str] = {
    'supply':        'CR2477 → Q1 P-FET → VDDH | V_USB → BU33TD3WG-TR → D1 → VDDH. Audit ECO-3/9/10/11.',
    'battery_sense': 'R14=1MΩ + R15=300kΩ + 10nF S/H on P0.04 (AIN2). Was 1k/300Ω/P0.24 — leaked 2.3 mA.',
    'mcu':           'VDDH-mode DC/DC (ECO-2 L4=10µH, ECO-8 C9=1µF). NFC pins → GND through 100R (ECO-7).',
    'imu':           '10k I²C pullups (ECO-6, was 4.7k). AUX bus R16/R17 removed (ECO-5). MPU load switch opt-in (ECO-4).',
    'usb':           'USB-C jack + USBLC6-2P6 ESD + SMF5.0A TVS + 5.1k CC pulldowns. Power-only (programming over SWD).',
    'switches':      'SW1=RESET on P0.18, SW2=USER, SW3=BOOT on P0.13. 10k pull-ups, 100nF debounce on RESET/BOOT.',
    'led':           'LED1 = red 0603 on P1.00 with 1k current limit. Firmware-event-driven only (not always on).',
    'antenna':       'L1=3.9nH series, C1=0.8pF + C2=0.5pF shunts (π-network). R20=0Ω VNA-access jumper.',
    'swd_header':    '5-pin 1.27mm SWD header: VDDH, SWDIO, SWDCLK, nRESET, GND.',
}


def _git_short_sha() -> str:
    """Return the current repo's branch + short SHA, or empty if not in a repo."""
    try:
        sha = subprocess.check_output(
            ['git', 'rev-parse', '--short', 'HEAD'],
            cwd=Path(__file__).parent, stderr=subprocess.DEVNULL, text=True
        ).strip()
        branch = subprocess.check_output(
            ['git', 'rev-parse', '--abbrev-ref', 'HEAD'],
            cwd=Path(__file__).parent, stderr=subprocess.DEVNULL, text=True
        ).strip()
        return f'{branch}@{sha}'
    except Exception:
        return ''


def apply_engineer_title_block(kicad_sch: Path, section_name: str) -> None:
    """Rewrite the `(title_block …)` of a `.kicad_sch` with engineer info."""
    text = kicad_sch.read_text()

    title   = f'Smart Pet Tag v2 — {SECTION_TITLES.get(section_name, section_name.upper())}'
    date    = datetime.date.today().isoformat()
    rev     = 'v2 (ECO #66 widened)'
    company = 'Smart Pet Tag'
    c1      = SECTION_DESCRIPTIONS.get(section_name, '')
    c2      = f'Source: hardware/eda/pets_tag/{section_name}.py'
    c3      = _git_short_sha() or 'git ref unavailable'
    c4      = f'Regenerate: uv run python -m pets_tag.per_section_schematic {section_name}'

    block = (
        '(title_block\n'
        f'\t\t(title "{_escape(title)}")\n'
        f'\t\t(date "{date}")\n'
        f'\t\t(rev "{_escape(rev)}")\n'
        f'\t\t(company "{_escape(company)}")\n'
        f'\t\t(comment 1 "{_escape(c1)}")\n'
        f'\t\t(comment 2 "{_escape(c2)}")\n'
        f'\t\t(comment 3 "{_escape(c3)}")\n'
        f'\t\t(comment 4 "{_escape(c4)}")\n'
        '\t)'
    )

    # Replace the existing (title_block …) S-expression. Match nested parens up
    # to one level deep (title_block is a flat list of (key value) leaves).
    pattern = re.compile(r'\(title_block(?:[^()]*|\([^()]*\))*\)', re.DOTALL)
    new_text, n = pattern.subn(block, text, count=1)
    if n == 0:
        raise RuntimeError(f'no (title_block …) found in {kicad_sch}')

    kicad_sch.write_text(new_text)


def _escape(s: str) -> str:
    return s.replace('\\', '\\\\').replace('"', '\\"')
