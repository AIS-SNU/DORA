#!/usr/bin/env bash
set -euo pipefail

# Optional per-host overrides. Empty measurement settings use the reference
# or --quick values at the top of steps/mess.py. CLI options take precedence.
DEFAULT_PCI_BDF=${DEFAULT_PCI_BDF:-}
READ_PERCENTS=${READ_PERCENTS:-}   # Default: 100 down to 60 in steps of 5
NOPS=${NOPS:-}
WARMUP=${WARMUP:-}               # Full sweep: 200000 cycles per repeat
PROBES=${PROBES:-}               # Full sweep: 16384 probes per repeat
REPEATS=${REPEATS:-}             # Full sweep: 5 repeats per point
TRIM_RATIO=${TRIM_RATIO:-}       # Fraction trimmed from each tail of bandwidth and mean latency (default 0.2)
TIMEOUT=${TIMEOUT:-180}
CLOCK_HZ=${CLOCK_HZ:-100000000}
RESULTS_DIR=${RESULTS_DIR:-}    # Defaults to the example's results directory

script_dir=$(cd -- "$(dirname -- "$0")" && pwd -P)
steps=$script_dir/steps
example_dir=$(dirname -- "$script_dir")
results_dir=${RESULTS_DIR:-$example_dir/results}
python=$(command -v "${PYTHON:-python3}")
usage() {
    echo "Usage: ${0##*/} <PCI bus or PF0 BDF> [--quick] [sweep options]"
    echo "The default run measures all nine Figure 10(a) read ratios and writes mess_fig10a.png under $results_dir."
    "$python" -B "$steps/mess.py" sweep --help
}
bdf=$DEFAULT_PCI_BDF
if (( $# )) && [[ $1 != -* ]]; then bdf=$1; shift; fi
if [[ ${1:-} == --help || ${1:-} == -h ]]; then usage; exit 0; fi
bdf=${bdf,,}
if [[ $bdf =~ ^[[:xdigit:]]{2}$ ]]; then bdf=0000:$bdf:00.0; fi
if [[ ! $bdf =~ ^[[:xdigit:]]{4}:[[:xdigit:]]{2}:[01][[:xdigit:]]\.0$ ]]; then usage >&2; exit 2; fi

opts=(--clock-hz "$CLOCK_HZ" --timeout-sec "$TIMEOUT")
if [[ -n $READ_PERCENTS ]]; then opts+=(--read-percents "$READ_PERCENTS"); fi
if [[ -n $NOPS ]]; then opts+=(--nops "$NOPS"); fi
if [[ -n $WARMUP ]]; then opts+=(--warmup-cycles "$WARMUP"); fi
if [[ -n $PROBES ]]; then opts+=(--probes "$PROBES"); fi
if [[ -n $REPEATS ]]; then opts+=(--repeats "$REPEATS"); fi
if [[ -n $TRIM_RATIO ]]; then opts+=(--trim-ratio "$TRIM_RATIO"); fi

"$python" -c 'import matplotlib.pyplot' || { echo "Install the packages in $example_dir/requirements.txt" >&2; exit 1; }
as_root=()
if [[ -n ${MESS_QDMA_DEVICE:-} ]]; then
    device=$MESS_QDMA_DEVICE
    [[ -c $device && -r $device && -w $device ]] || { echo "Cannot access prepared QDMA queue $device" >&2; exit 1; }
else
    module=$example_dir/build/qdma/qdma-pf.ko
    if [[ ! -f $module || ! -x $example_dir/build/qdma/dma-ctl || $(modinfo -F vermagic "$module") != "$(uname -r) "* ]]; then
        "$steps/dora_qdma.sh" build
    fi
    if (( EUID != 0 )); then as_root=(sudo); fi
    device=$("${as_root[@]}" "$steps/setup_qdma.sh" "$bdf")
    if [[ -r $device && -w $device ]]; then as_root=(); fi
fi

mkdir -p -- "$results_dir"
out=$(mktemp -d -- "$results_dir/dora-mess.XXXXXXXX")
echo "Recording native 32 B FPGA counters in $out/mess.csv"
"${as_root[@]}" "$python" -B "$steps/mess.py" sweep "${opts[@]}" "$@" \
    --bdf "$bdf" --device "$device" --out - > "$out/mess.csv"
latency=p50
for arg in "$@"; do
    if [[ $arg == --mean-only ]]; then latency=mean; fi
done
if [[ $latency == p50 ]]; then
    "$python" -B "$steps/mess.py" plot "$out/mess.csv" --figure10a
    if [[ -f $out/mess_fig10a.png ]]; then echo "Figure 10(a) saved to $out/mess_fig10a.png"; fi
    "$python" -B "$steps/mess.py" plot "$out/mess.csv" --latency p50 --out "$out/mess_p50.png"
    echo "Plot saved to $out/mess_p50.png"
else
    # --mean-only runs have no p50 samples, so plot the mean instead
    "$python" -B "$steps/mess.py" plot "$out/mess.csv" --latency mean --out "$out/mess_mean.png"
    echo "Plot saved to $out/mess_mean.png"
fi
