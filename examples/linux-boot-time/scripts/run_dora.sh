#!/usr/bin/env bash
set -euo pipefail

DEFAULT_PCI_BDF=${DEFAULT_PCI_BDF:-}

example_dir=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
die() { echo "$*" >&2; exit 1; }
usage() {
    echo "Usage: $0 [PCI bus or PF0 BDF [IMAGE]]"
    echo "Program the FPGA manually before each boot."
    echo "Specify the PCI target as the first argument or set DEFAULT_PCI_BDF."
    echo "QDMA is built for the running kernel when needed. Device setup and boot use sudo."
    echo "IMAGE defaults to build/yocto/linux_boot_standalone_measure.bin, built by ./sw/yocto/yocto.sh build."
    echo "TIMEOUT_MS defaults to 300000. Results are written under $example_dir/results/."
}
if [[ $# == 1 && ( $1 == -h || $1 == --help ) ]]; then usage; exit 0; fi
if (( $# > 2 )); then usage >&2; exit 2; fi
bdf=${1:-$DEFAULT_PCI_BDF}
if [[ -z $bdf ]]; then usage >&2; exit 2; fi
bdf=${bdf,,}
if [[ $bdf =~ ^[[:xdigit:]]{2}$ ]]; then bdf=0000:$bdf:00.0; fi
[[ $bdf =~ ^[[:xdigit:]]{4}:[[:xdigit:]]{2}:[01][[:xdigit:]]\.0$ ]] || die "Expected a PCI bus or full PF0 BDF, got '$bdf'"
image=${2:-$example_dir/build/yocto/linux_boot_standalone_measure.bin}
[[ -f $image && -r $image && -s $image ]] || die "Expected a readable, nonempty Linux image: $image. Build it first with ./sw/yocto/yocto.sh build"
timeout_ms=${TIMEOUT_MS:-300000}
[[ $timeout_ms =~ ^[1-9][0-9]*$ ]] || die "TIMEOUT_MS must be a positive integer"
module=$example_dir/build/qdma/qdma-pf.ko
ctl=$example_dir/build/qdma/dma-ctl
pci=/sys/bus/pci/devices/$bdf
[[ -r $pci/vendor && -r $pci/device && $(<"$pci/vendor") == 0x10ee && $(<"$pci/device") == 0x903f ]] || die "Expected DORA QDMA PF0 (10ee:903f) at $bdf"
if [[ ! -s $module || ! -x $ctl || $(modinfo -F vermagic "$module" 2>/dev/null) != "$(uname -r) "* ]]; then
    build_as=()
    if (( EUID == 0 )) && [[ -n ${SUDO_USER:-} ]]; then build_as=(sudo -u "$SUDO_USER" --); fi
    "${build_as[@]}" make -C "$example_dir" qdma
fi

as_root=()
if (( EUID != 0 )); then as_root=(sudo); fi
exec "${as_root[@]}" "$example_dir/scripts/steps/boot_dora.sh" "$bdf" "$image" "$timeout_ms" "${BOOT_RESULTS_DIR:-$example_dir/results}"
