"""Pilot — SUPPLY + battery-sense only.

Smaller smoke test for iterating on the two blocks ECO #66 mostly
touches without paying for the full board's ERC pass on every change.

Run:
    uv run python pilot.py
"""

# IMPORTANT: chdir into build/.intermediates/ BEFORE importing skidl. See
# `tag.py` for the rationale (keeps SKiDL's `<script>.erc` / `<script>.log` /
# `<script>_sklib.py` out of the top of build/, where the deliverables live).
import os
from pathlib import Path

_SCRIPT_DIR = Path(__file__).resolve().parent
BUILD_DIR = _SCRIPT_DIR / 'build'
BUILD_DIR.mkdir(parents=True, exist_ok=True)

from pets_tag.intermediates import intermediates_dir  # noqa: E402
os.chdir(intermediates_dir(BUILD_DIR))

from pets_tag import battery_sense, make_nets, supply  # noqa: E402
from pets_tag.build import run_generators  # noqa: E402

NAME = 'smart_pet_tag_pilot'


def assemble() -> None:
    n = make_nets()
    supply(n)
    battery_sense(n)


def main() -> None:
    assemble()
    run_generators(BUILD_DIR, NAME)


if __name__ == '__main__':
    main()
