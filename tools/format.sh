#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
# format.sh TIMING MODE OUTDIR [PROGRAM SCENARIO] : hold a playout Pi mode (modetest -c index; - for the console's own) and run formats.json
set -euo pipefail; cd "$(dirname "$0")/.."; PI=${PI:-pi@videopi}
if [ "$2" != - ]; then
  coproc MODE { ssh -o BatchMode=yes "$PI" "modetest -M vc4 -s 35@102:#$2"; }
  exec {hold}>&"${MODE[1]}"; trap 'echo >&$hold; exec {hold}>&-; wait' EXIT; sleep 4
fi
tools/rig /venv/bin/python tools/hwcheck.py "${4:-prebuilt/monogreen.vmprog}" "${5:-tools/formats.json}" "$3" "$1"
