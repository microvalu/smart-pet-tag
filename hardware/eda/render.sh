#!/usr/bin/env bash
# Render the SKiDL-generated .dot file into readable diagrams.
#
# Run after `uv run python tag.py` (or pilot.py).  Produces three views;
# pick whichever reads best for the task at hand:
#
#   build/diagram_dot.png    — hierarchical (dot engine)
#                              · clean columns; orthogonal wires
#                              · good for printing / linear reading
#                              · gets tall when component count is high
#
#   build/diagram_fdp.png    — force-directed (fdp engine)
#                              · clusters connected components naturally
#                              · good for "where does this net go?" review
#                              · best at ~30-100 components
#
#   build/diagram_neato.png  — spring model (neato engine)
#                              · similar to fdp; sometimes cleaner on
#                                heavily-connected hubs (the MCU)
#
# Usage:
#   ./render.sh              # full board (smart_pet_tag.dot → diagram_*)
#   ./render.sh pilot        # pilot   (smart_pet_tag_pilot.dot → diagram_pilot_*)
#
# Both .svg and .png are emitted (SVG = vector, scales; PNG = easy preview).

set -euo pipefail

cd "$(dirname "$0")"

target=${1:-tag}
case "$target" in
  tag)    base=smart_pet_tag        ; out=diagram ;;
  pilot)  base=smart_pet_tag_pilot  ; out=diagram_pilot ;;
  *)      echo "usage: $0 [tag|pilot]"; exit 2 ;;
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
