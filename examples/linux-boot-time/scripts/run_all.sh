#!/usr/bin/env bash
set -euo pipefail

scripts=$(cd -- "$(dirname -- "$0")" && pwd -P)
example=$(dirname -- "$scripts")
gem5_runner="$example/../../artifact/gem5+ramulator/run_gem5.sh"

usage() {
    echo "Usage: $0 [PCI bus or PF0 BDF [Linux ELF]]"
    echo "Specify the PCI target as the first argument or set DEFAULT_PCI_BDF."
    echo "Build the Linux image and Verilator, and program the FPGA, before running this script."
    echo "Runs Verilator and DORA, then plots their boot times."
    echo "If the local artifact/gem5+ramulator runner is installed, build gem5 first to include its measurement."
}
if [[ ${1:-} == --help || ${1:-} == -h ]]; then usage; exit 0; fi
if (( $# > 2 )); then usage >&2; exit 2; fi
bdf=${1:-${DEFAULT_PCI_BDF:-}}
if [[ ! $bdf =~ ^([[:xdigit:]]{2}|[[:xdigit:]]{4}:[[:xdigit:]]{2}:[01][[:xdigit:]]\.0)$ ]]; then usage >&2; exit 2; fi
image=${2:-$example/build/yocto/linux_boot_standalone_measure.bin}
[[ -f $image && -s $image ]] || { echo "Missing or empty Linux image: $image. Build it first with ./sw/yocto/yocto.sh build" >&2; exit 2; }
image=$(realpath -e -- "$image")

mkdir -p "$example/results"
BOOT_RESULTS_DIR=$(mktemp -d "$example/results/run-$(date -u +%Y%m%dT%H%M%SZ)-XXXXXX")
export BOOT_RESULTS_DIR
if (( EUID == 0 )) && [[ -n ${SUDO_UID:-} && -n ${SUDO_GID:-} ]]; then
    chown "$SUDO_UID:$SUDO_GID" "$BOOT_RESULTS_DIR"
fi
echo "Results: $BOOT_RESULTS_DIR"
runs=()
if [[ -x "$gem5_runner" ]]; then
    "$gem5_runner" "$image"
    runs+=("$BOOT_RESULTS_DIR"/gem5-*)
else
    echo "Skipping optional gem5 measurement (artifact/gem5+ramulator runner is absent)"
fi
"$scripts/run_verilator.sh" "$image"
"$scripts/run_dora.sh" "$bdf" "$image"
runs+=("$BOOT_RESULTS_DIR"/verilator-* "$BOOT_RESULTS_DIR"/dora-*)
"$scripts/plot_boot_time.py" "${runs[@]}" --output "$BOOT_RESULTS_DIR/linux_boottime.pdf"
