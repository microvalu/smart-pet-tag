#!/usr/bin/env bash
# Render the SKiDL-generated .dot file into readable diagrams.
#
# Run after `uv run python tag.py` (or pilot.py). Produces three flat-graph
# views plus one section-clustered view; pick whichever reads best for
# the task at hand:
#
#   build/diagram_clustered.png  — labelled section boxes per @subcircuit
#                                  · EasyEDA-style SUPPLY / MCU / USB / …
#                                    boxes with components inside
#                                  · best for topology review
#
#   build/diagram_fdp.png        — force-directed (fdp engine)
#                                  · flat, but clusters connected
#                                    components naturally
#
#   build/diagram_dot.png        — hierarchical (dot engine)
#                                  · clean columns; orthogonal wires
#                                  · tall ribbon at high component counts
#
#   build/diagram_neato.png      — spring model (neato engine)
#                                  · alternate force-directed view
#
# For *real KiCad schematics per section* (proper resistor / cap / MOSFET
# symbols, A4 title block, exportable as PDF), pass `sections` as the
# second arg:
#
#   ./render.sh tag sections        # also run per-section auto-route
#
# That triggers `pets_tag.per_section_schematic`, which routes each
# subcircuit in its own subprocess with a 90 s budget. Most sections
# succeed (supply / battery_sense / usb / led / antenna / swd_header);
# dense ones (mcu / imu) routinely fail or time out — fall back to the
# clustered diagram for those, or open the .net in KiCad and lay them
# out by hand.
#
# Usage:
#   ./render.sh                       # full board, flat + clustered diagrams
#   ./render.sh pilot                 # SUPPLY + sense smoke test
#   ./render.sh tag sections          # also emit per-section KiCad schematics
#
# Both .svg and .png are emitted (SVG = vector, scales; PNG = easy preview).

set -euo pipefail

cd "$(dirname "$0")"

target=${1:-tag}
mode=${2:-flat}
case "$target" in
  tag)    base=smart_pet_tag        ; out=diagram ;;
  pilot)  base=smart_pet_tag_pilot  ; out=diagram_pilot ;;
  *)      echo "usage: $0 [tag|pilot] [flat|sections]"; exit 2 ;;
esac
case "$mode" in
  flat|sections) ;;
  *) echo "usage: $0 [tag|pilot] [flat|sections]"; exit 2 ;;
esac

src="build/${base}.dot"
[[ -f "$src" ]] || { echo "missing $src — run 'uv run python ${target}.py' first"; exit 1; }

common_node='-Nshape=box -Nstyle=filled,rounded -Nfillcolor=#f7f7ee
             -Nfontname=Helvetica -Nfontsize=11 -Ncolor=#333'
common_edge='-Estyle=solid -Earrowhead=none -Ecolor=#777 -Efontsize=9 -Efontname=Helvetica'

render() {
  local engine=$1 ext=$2 extra=$3
  # shellcheck disable=SC2086
  "$engine" "-T$ext" -Gbgcolor=white $extra \
    $common_node $common_edge \
    "$src" -o "build/${out}_${engine}.${ext}"
  echo "wrote build/${out}_${engine}.${ext}"
}

render dot   svg "-Grankdir=LR -Gsplines=ortho -Gnodesep=0.3 -Granksep=0.6"
render dot   png "-Gdpi=140 -Grankdir=LR -Gsplines=ortho -Gnodesep=0.3 -Granksep=0.6"
render fdp   svg "-Goverlap=false -Gsep=+10"
render fdp   png "-Gdpi=140 -Goverlap=false -Gsep=+10"
render neato svg "-Goverlap=false -Gsep=+10"
render neato png "-Gdpi=140 -Goverlap=false -Gsep=+10"

# Section-clustered diagram (EasyEDA-style labelled boxes around
# supply / MCU / sensor / USB / etc.). `fdp` engine respects clusters
# and arranges them 2-D rather than stacking vertically the way `dot`
# does — better for boards with this many sections.
clustered_src="build/${base}_clustered.dot"
if [[ -f "$clustered_src" ]]; then
  fdp -Tsvg -Gbgcolor=white -Goverlap=false -Gsep=+15 \
    "$clustered_src" -o "build/${out}_clustered.svg"
  fdp -Tpng -Gdpi=140 -Gbgcolor=white -Goverlap=false -Gsep=+15 \
    "$clustered_src" -o "build/${out}_clustered.png"
  echo "wrote build/${out}_clustered.svg"
  echo "wrote build/${out}_clustered.png"
else
  echo "skip  build/${out}_clustered.*  (run tag.py first to emit ${clustered_src})"
fi

# Optional: per-section KiCad schematics. Slow (~90 s per section, with
# routing failures on dense ones), so opt-in.
if [[ "$mode" == "sections" && "$target" == "tag" ]]; then
  echo
  echo "rendering per-section KiCad schematics (this is slow)..."
  uv run python -m pets_tag.per_section_schematic
fi
