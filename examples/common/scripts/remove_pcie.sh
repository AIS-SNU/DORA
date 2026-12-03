#!/usr/bin/env bash
set -euo pipefail

# Removes the card from PCIe before program_fpga.sh programs it. rescan_pcie.sh brings it back.
DEFAULT_PCI_BDF=""     # PCI bus or full BDF, leave empty to require an argument
DORA_PCI_ID=10ee:903f  # PCI ID of every DORA design
LOCK_TIMEOUT=60        # Seconds to wait for another DORA script to release the card
WATCH_MINUTES=30       # How long to watch for the card's PCIe link to go down during programming
STATE_DIR=/run         # Where the link watch records what it saw, for rescan_pcie.sh

die() { echo "$*" >&2; exit 1; }
usage() {
    echo "Usage: ${0##*/} [--check] [PCI bus or BDF]"
    echo "Removes the card from PCIe, so that programming its FPGA does not take its link down under the host."
    echo "--check only shows the card and the PCIe bridge above it, without changing anything."
    echo "Next, program the FPGA with program_fpga.sh, then run rescan_pcie.sh."
}
check=0
case ${1-} in
    -h|--help) usage; exit 0 ;;
    --check) check=1; shift ;;
esac
if (( $# > 1 )); then usage >&2; exit 2; fi

bdf=${1-$DEFAULT_PCI_BDF}
if [[ -z $bdf ]]; then usage >&2; exit 2; fi
bdf=${bdf,,}
if [[ $bdf =~ ^[[:xdigit:]]{2}$ ]]; then bdf=0000:$bdf:00.0; fi
[[ $bdf =~ ^[[:xdigit:]]{4}:[[:xdigit:]]{2}:[01][[:xdigit:]]\.0$ ]] || die "Expected a PCI bus or PF0 BDF, for example 15 or 0000:15:00.0"

pci_id() {
    local vendor device
    vendor=$(<"$1/vendor")
    device=$(<"$1/device")
    echo "${vendor#0x}:${device#0x}"
}

# The PCIe bridge above the card, and the card's functions on the bus now
slot=${bdf%.0}
bus=${slot%:*}
shopt -s nullglob
bridges=(/sys/bus/pci/devices/*/pci_bus/"$bus")
(( ${#bridges[@]} == 1 )) || die "No PCIe bridge leads to bus $bus. List the Xilinx cards with: lspci -Dnn -d 10ee:"
bridge_dir=${bridges[0]%/pci_bus/*}
bridge=${bridge_dir##*/}
functions=(/sys/bus/pci/devices/"$slot".*)

echo "PCI address: $bdf, below PCIe bridge $bridge"
if (( ${#functions[@]} == 0 )); then
    echo "$bdf is not on PCIe now, so there is nothing to remove"
fi
for function in "${functions[@]}"; do
    id=$(pci_id "$function")
    [[ $id == 10ee:* ]] || die "${function##*/} is not a Xilinx device ($id). List the Xilinx cards with: lspci -Dnn -d 10ee:"
    driver=none
    if [[ -L $function/driver ]]; then driver=$(basename "$(readlink "$function/driver")"); fi
    design=
    if [[ $id == "$DORA_PCI_ID" ]]; then design=", DORA design"; fi
    echo "${function##*/}: $id$design, driver $driver, PCIe $(<"$function/current_link_speed") x$(<"$function/current_link_width")"
done

if (( check )); then
    echo "Check passed. Nothing was changed."
    exit 0
fi

as_root=()
if (( EUID != 0 )); then
    as_root=(sudo)
    sudo -v   # Ask for the password before changing anything
fi

# The DORA driver stops the card's DMA and releases its filesystem memory when the card is removed
for (( i = ${#functions[@]} - 1; i >= 0; i-- )); do
    function=${functions[i]##*/}
    echo "Removing $function from PCIe"
    "${as_root[@]}" flock -w "$LOCK_TIMEOUT" "/run/lock/dora-qdma-$bdf.lock" \
        tee "/sys/bus/pci/devices/$function/remove" <<< 1 > /dev/null || die "Could not remove $function from PCIe"
done

# Programming this card takes its PCIe link down, and the bridge's Data Link Layer Link Active bit
# shows that. A watch in the background records it, so rescan_pcie.sh can tell whether
# program_fpga.sh programmed this card or another board.
state=$STATE_DIR/dora-pcie-$bdf.link
"${as_root[@]}" rm -f -- "$state"
link_cap=$("${as_root[@]}" setpci -s "$bridge" CAP_EXP+0x0c.l) || link_cap=0
link_status=$("${as_root[@]}" setpci -s "$bridge" CAP_EXP+0x12.w) || link_status=0
if (( (0x$link_cap & 0x100000) && (0x$link_status & 0x2000) )); then
    "${as_root[@]}" setsid -f bash -c '
        state=$1 bridge=$2 polls=$3
        echo up > "$state"
        for (( i = 0; i < polls; i++ )); do
            sleep 0.5
            [[ -f $state && $(<"$state") == up ]] || exit 0   # rescan_pcie.sh ended the watch
            status=$(setpci -s "$bridge" CAP_EXP+0x12.w) || exit 1
            if (( (0x$status & 0x2000) == 0 )); then echo down > "$state"; exit 0; fi
        done
        echo expired > "$state"' _ "$state" "$bridge" $(( WATCH_MINUTES * 120 )) < /dev/null > /dev/null 2>&1
    echo "Watching the PCIe link of $bdf for up to $WATCH_MINUTES minutes"
else
    echo "The PCIe link of $bdf cannot be watched, so rescan_pcie.sh cannot check that this card was programmed"
fi

echo "Removed. Next, program the FPGA with ./scripts/program_fpga.sh, then run: ./scripts/rescan_pcie.sh $bdf"
