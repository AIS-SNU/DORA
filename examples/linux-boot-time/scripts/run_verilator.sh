#!/usr/bin/env bash
set -euo pipefail
example=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
linux="$example/build/yocto/linux_boot_standalone_measure.bin"
if (( $# > 1 )); then echo "usage: $0 [image]" >&2; exit 2; fi
image=$(realpath -m -- "${1:-$linux}")
[[ -f $image && -s $image ]] || { echo "Missing or empty boot image: $image. Build it first with ./sw/yocto/yocto.sh build" >&2; exit 2; }
threads=${SIM_THREADS:-4}
[[ $threads =~ ^[1-9][0-9]*$ ]] || { echo "SIM_THREADS must be a positive integer" >&2; exit 2; }
build="$example/build/verilator-t$threads"
if [[ ! -x $build/boot_sim ]]; then
  echo "Missing $build/boot_sim. Build it first with SIM_THREADS=$threads make verilator." >&2
  exit 1
fi
results=${BOOT_RESULTS_DIR:-$example/results}
mkdir -p "$results"
run=$(mktemp -d "$results/verilator-$(date -u +%Y%m%dT%H%M%SZ)-XXXXXX")
echo "Run logs: $run"
args=("+image=$image" "+sim_threads=$threads" "+uart_log=$run/uart.log" "+max_cycles=${MAX_CYCLES:-0}" "+progress_cycles=${PROGRESS_CYCLES:-1000000}")
if [[ $image -ef $linux || ${REQUIRE_LINUX:-0} == 1 ]] || cmp -s -- "$image" "$linux"; then
  args+=(+require_linux)
fi
if [[ ${PRELOAD_CHECK:-0} == 1 ]]; then args+=(+selfcheck); fi
if [[ ${STOP_AFTER_LOAD:-0} == 1 ]]; then args+=(+stop_after_load); fi
"$build/boot_sim" "${args[@]}" 2>&1 | tee "$run/sim.log" | sed -u '/^RESULT target_cycles=/d'
if [[ ${STOP_AFTER_LOAD:-0} == 1 ]]; then exit 0; fi
PYTHONPATH="$example/scripts/steps${PYTHONPATH:+:$PYTHONPATH}" python3 -B - "$run" "$image" "$threads" <<'PY'
import json
from pathlib import Path
import re
import sys

from boot_summary import print_boot_summary

run = Path(sys.argv[1])
with (run / "sim.log").open() as log:
    for line in log:
        match = re.fullmatch(r"RESULT target_cycles=(\d+) elapsed_seconds=(\d+\.\d+)\n", line)
        if match:
            break
    else:
        raise SystemExit("Simulator exited without a completed timing interval")
result = {
    "platform": "verilator",
    "image": Path(sys.argv[2]).name,
    "target_cycles": int(match[1]),
    "elapsed_seconds": float(match[2]),
    "completion": "gpio0",
    "sim_threads": int(sys.argv[3]),
}
(run / "result.json").write_text(json.dumps(result, indent=2) + "\n")
# The RTL harness advances the CPU clock by eight 1250 ps half-periods per cycle
print_boot_summary("Verilator", result["target_cycles"], 100_000_000, result["elapsed_seconds"])
PY
