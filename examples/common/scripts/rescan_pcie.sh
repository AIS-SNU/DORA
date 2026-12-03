#!/usr/bin/env bash
set -euo pipefail

# Brings the card back on PCIe after program_fpga.sh programmed it, and checks that it runs a DORA design.
DEFAULT_PCI_BDF=""     # PCI bus or full BDF, leave empty to require an argument
DORA_PCI_ID=10ee:903f  # PCI ID of every DORA design
RESCAN_TIMEOUT=30      # Seconds to wait for the card to return on PCIe
STATE_DIR=/run         # Where the link watch of remove_pcie.sh records what it saw

die() { echo "$*" >&2; exit 1; }
usage() {
    echo "Usage: ${0##*/} [PCI bus or BDF]"
    echo "Rescans PCIe below the card's bridge until the card returns, for up to $RESCAN_TIMEOUT seconds."
    echo "Then checks that the card runs a DORA design ($DORA_PCI_ID) and that remove_pcie.sh saw its link go down."
}
if [[ $# == 1 && ( $1 == -h || $1 == --help ) ]]; then usage; exit 0; fi
if (( $# > 1 )); then usage >&2; exit 2; fi

bdf=${1-$DEFAULT_PCI_BDF}
if [[ -z $bdf ]]; then usage >&2; exit 2; fi
bdf=${bdf,,}
if [[ $bdf =~ ^[[:xdigit:]]{2}$ ]]; then bdf=0000:$bdf:00.0; fi
[[ $bdf =~ ^[[:xdigit:]]{4}:[[:xdigit:]]{2}:[01][[:xdigit:]]\.0$ ]] || die "Expected a PCI bus or PF0 BDF, for example 15 or 0000:15:00.0"

# The PCIe bridge above the card
bus=${bdf%:*}
shopt -s nullglob
bridges=(/sys/bus/pci/devices/*/pci_bus/"$bus")
(( ${#bridges[@]} == 1 )) || die "No PCIe bridge leads to bus $bus. List the Xilinx cards with: lspci -Dnn -d 10ee:"
bridge_dir=${bridges[0]%/pci_bus/*}
bridge=${bridge_dir##*/}

as_root=()
if (( EUID != 0 )); then
    as_root=(sudo)
    sudo -v
fi

# What the link watch of remove_pcie.sh saw. Removing its file ends the watch.
state=$STATE_DIR/dora-pcie-$bdf.link
link=none
if [[ -r $state ]]; then link=$(<"$state"); fi
if [[ -e $state ]]; then "${as_root[@]}" rm -f -- "$state"; fi

echo "Rescanning PCIe below $bridge"
dev=/sys/bus/pci/devices/$bdf
deadline=$(( SECONDS + RESCAN_TIMEOUT ))
until "${as_root[@]}" tee "$bridge_dir/rescan" <<< 1 > /dev/null && [[ -r $dev/vendor ]]; do
    (( SECONDS < deadline )) || die "The card did not return at $bdf within $RESCAN_TIMEOUT seconds. Check that program_fpga.sh finished. If it did, program the same board again and reboot the host"
    sleep 1
done

case $link in
    down) echo "The PCIe link of $bdf went down during programming, so program_fpga.sh programmed this card" ;;
    up) die "The PCIe link of $bdf did not go down after remove_pcie.sh, so this card was not programmed: program_fpga.sh did not run or programmed another U55C board. The card is back on PCIe unchanged" ;;
    expired) echo "The link watch of remove_pcie.sh ended, so it is not known whether this card was programmed" ;;
    *) echo "remove_pcie.sh did not watch the PCIe link of $bdf, so it is not known whether this card was programmed" ;;
esac

vendor=$(<"$dev/vendor")
device=$(<"$dev/device")
id=${vendor#0x}:${device#0x}
[[ $id == "$DORA_PCI_ID" ]] || die "The card returned as $id, not as a DORA design ($DORA_PCI_ID)"
driver=none
if [[ -L $dev/driver ]]; then driver=$(basename "$(readlink "$dev/driver")"); fi
echo "Ready: $bdf ($id), PCIe $(<"$dev/current_link_speed") x$(<"$dev/current_link_width"), driver $driver"
