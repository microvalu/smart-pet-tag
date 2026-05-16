"""Emit a clustered Graphviz dot file grouped by SKiDL subcircuit.

SKiDL's stock `generate_dot()` outputs a flat node list, which produces
the long-ribbon diagrams we've been getting. This module walks the
default circuit, groups parts by their `node.hiertuple` (the subcircuit
they were created in — e.g. `('', 'supply1')`, `('', 'mcu1')`), and
emits a dot file with `subgraph cluster_*` blocks so each schematic
section gets its own labelled box — the same layout style as the
EasyEDA original.

Global power rails (`GND`, `VDDH`, `V_USB`, `BAT_PLUS`) would otherwise
connect to nearly every component and visually drown out the signal
edges. We collapse them to per-cluster power-symbol stubs so the
clusters stay clean.
"""

from __future__ import annotations

import builtins
import re
from pathlib import Path


# Nets we collapse to per-cluster stubs rather than wiring globally —
# they touch nearly every component and would obscure the signal nets.
POWER_NETS = frozenset({'GND', 'VDDH', 'V_USB', 'BAT_PLUS'})

# SKiDL appends a `1`, `2`, … to subcircuit names when the same function
# is called more than once. Strip the trailing digits for the cluster
# label so users see `supply`, `mcu` (matching the EasyEDA section
# names) instead of `supply1`, `mcu1`.
_SUFFIX_DIGITS = re.compile(r'\d+$')


SECTION_LABELS = {
    'supply': 'SUPPLY',
    'battery_sense': 'BATTERY SENSE',
    'mcu': 'MCU',
    'imu': 'SENSOR (MPU-6050)',
    'usb': 'USB',
    'switches': 'SWITCHES',
    'led': 'LED',
    'antenna': 'ANTENNA',
    'swd_header': 'J-LINK / SWD',
}

SECTION_COLORS = {
    'supply':         '#fff4e3',
    'battery_sense':  '#fff4e3',
    'mcu':            '#e8f0ff',
    'imu':            '#e8ffe8',
    'usb':            '#fde8ff',
    'switches':       '#f0f0f0',
    'led':            '#fff7d6',
    'antenna':        '#ffe8e8',
    'swd_header':     '#f0f0f0',
}


def _strip_index(name: str) -> str:
    return _SUFFIX_DIGITS.sub('', name)


def _dot_id(name: str) -> str:
    """Make a string safe to use as a dot node/cluster id."""
    return re.sub(r'\W+', '_', name)


def _quote(s: str) -> str:
    """Quote a string for use as a dot label."""
    return '"' + str(s).replace('\\', '\\\\').replace('"', '\\"') + '"'


def write_clustered_dot(build_dir: Path, name: str) -> Path:
    """Walk the default SKiDL circuit and write a clustered dot file.

    Args:
        build_dir: directory to write into.
        name:      base filename (no extension).

    Returns:
        Path to the written `.dot` file.
    """
    circuit = builtins.default_circuit

    # ---- Group parts by their containing subcircuit -------------------------
    groups: dict[str, list] = {}
    for p in circuit.parts:
        ht = getattr(p.node, 'hiertuple', ('', 'top'))
        sub = ht[-1] if ht else 'top'
        groups.setdefault(sub, []).append(p)

    # ---- Build the dot source ----------------------------------------------
    lines: list[str] = [
        'digraph schematic {',
        '  graph [rankdir=LR, bgcolor=white, fontname="Helvetica", '
        'compound=true, splines=true, nodesep=0.25, ranksep=0.6];',
        '  node  [shape=box, style="filled,rounded", fillcolor="#fdfdfa", '
        'fontname="Helvetica", fontsize=10, color="#333"];',
        '  edge  [arrowhead=none, color="#777", fontname="Helvetica", '
        'fontsize=8, fontcolor="#555"];',
        '',
    ]

    # Stable section ordering: known sections first (in display order), then
    # everything else alphabetically.
    section_order = list(SECTION_LABELS) + ['top']
    sorted_subs = sorted(
        groups.keys(),
        key=lambda s: (
            section_order.index(_strip_index(s))
            if _strip_index(s) in section_order
            else len(section_order),
            s,
        ),
    )

    for sub in sorted_subs:
        plain = _strip_index(sub)
        label = SECTION_LABELS.get(plain, plain.upper())
        color = SECTION_COLORS.get(plain, '#f5f5f5')
        cid = _dot_id(f'cluster_{sub}')
        lines.append(f'  subgraph {cid} {{')
        lines.append(f'    label={_quote(label)};')
        lines.append('    labeljust="l"; labelloc="t";')
        lines.append('    style="filled,rounded"; '
                     f'fillcolor={_quote(color)}; color="#999"; penwidth=1;')
        lines.append('    fontsize=14; margin=14;')
        for p in groups[sub]:
            ref = p.ref
            value = getattr(p, 'value', '') or ''
            node_label = f'{ref}\\n{value}' if value else ref
            lines.append(f'    {_dot_id(ref)} [label={_quote(node_label)}];')
        lines.append('  }')
        lines.append('')

    # ---- Edges -------------------------------------------------------------
    # For power rails: add one small "power" node per cluster, draw a stub
    # from each part in that cluster to the local power node.
    power_counter = 0
    for net in circuit.nets:
        net_name = net.name or ''
        if net_name == '__NOCONNECT':
            continue
        if net_name in POWER_NETS:
            # Group pins on this power net by their owner cluster, draw one
            # local power symbol per cluster, edges go to it locally.
            by_sub: dict[str, list] = {}
            for pin in net.pins:
                ht = getattr(pin.part.node, 'hiertuple', ('', 'top'))
                sub = ht[-1] if ht else 'top'
                by_sub.setdefault(sub, []).append(pin)
            for sub, pins in by_sub.items():
                power_counter += 1
                pnode = _dot_id(f'{net_name}_{sub}_{power_counter}')
                lines.append(
                    f'  {pnode} [label={_quote(net_name)}, shape=plaintext, '
                    'fontsize=9, fillcolor="white", style="", fontcolor="#a33"];'
                )
                for pin in pins:
                    lines.append(
                        f'  {_dot_id(pin.part.ref)} -> {pnode} '
                        f'[taillabel={_quote(str(pin.num))}, arrowhead=none, '
                        'color="#b88", style="dashed"];'
                    )
            continue

        # Signal net — single junction node, full edges with pin labels.
        pins = list(net.pins)
        if len(pins) < 2:
            continue
        junction = _dot_id(f'net_{net_name}')
        lines.append(
            f'  {junction} [label={_quote(net_name)}, shape=oval, '
            'fontsize=9, fillcolor="#eef", style="filled", color="#88a"];'
        )
        for pin in pins:
            lines.append(
                f'  {_dot_id(pin.part.ref)} -> {junction} '
                f'[taillabel={_quote(str(pin.num))}];'
            )

    lines.append('}')

    out = build_dir / f'{name}_clustered.dot'
    out.write_text('\n'.join(lines) + '\n')
    return out
