#!/usr/bin/env bash
# Render the SKiDL-generated clustered .dot into the EasyEDA-style
# topology diagram (boxes per @subcircuit, components inside).
#
# Run after `uv run python tag.py` (or pilot.py) has populated
# build/<base>_clustered.dot.
#
#   ./render.sh                       # full board
#   ./render.sh pilot                 # SUPPLY + sense smoke test
#   ./render.sh tag sections          # also auto-route per-section
#                                       KiCad schematics + consolidate
#
# Outputs:
#   build/diagram_clustered.svg   ← vector, scales for printing
#   build/diagram_clustered.png   ← raster, easy to preview in a viewer
#
# Earlier revisions of this script also emitted flat dot / fdp / neato
# layout variants. Empirically the clustered layout was the one we
# settled on; the others were dropped to keep build/ clean.

set -euo pipefail

cd "$(dirname "$0")"

target=${1:-tag}
mode=${2:-flat}
case "$target" in
  tag)    base=smart_pet_tag ;;
  pilot)  base=smart_pet_tag_pilot ;;
  *)      echo "usage: $0 [tag|pilot] [flat|sections]"; exit 2 ;;
esac
case "$mode" in
  flat|sections) ;;
  *) echo "usage: $0 [tag|pilot] [flat|sections]"; exit 2 ;;
esac

clustered_src="build/.intermediates/${base}_clustered.dot"
if [[ ! -f "$clustered_src" ]]; then
  echo "missing $clustered_src — run 'uv run python ${target}.py' first"
  exit 1
fi

# `fdp` engine lays clusters out 2-D (vs `dot` which stacks them vertically).
fdp -Tsvg -Gbgcolor=white -Goverlap=false -Gsep=+15 \
  "$clustered_src" -o "build/diagram_clustered.svg"
fdp -Tpng -Gdpi=140 -Gbgcolor=white -Goverlap=false -Gsep=+15 \
  "$clustered_src" -o "build/diagram_clustered.png"
echo "wrote build/diagram_clustered.svg"
echo "wrote build/diagram_clustered.png"

# Optional second phase: per-section KiCad schematics + consolidated PDF.
# Slow (~90 s per section), so opt-in.
if [[ "$mode" == "sections" && "$target" == "tag" ]]; then
  echo
  echo "rendering per-section KiCad schematics (this is slow)..."
  uv run python -m pets_tag.per_section_schematic
fi
