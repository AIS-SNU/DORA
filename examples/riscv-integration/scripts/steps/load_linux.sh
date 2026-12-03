#!/usr/bin/env bash
set -euo pipefail

example_dir=$(cd -- "$(dirname -- "$0")/../.." && pwd -P)
DEFAULT_LINUX_IMAGE="$example_dir/build/yocto/rocket-linux.elf"
DEFAULT_PCI_BDF=""     # PCI bus or full BDF, leave empty to require an argument
QUEUE_INDEX=0          # Match setup_qdma.sh

die() { echo "$*" >&2; exit 1; }
usage() {
    echo "Usage: sudo ${0##*/} [PCI bus or BDF] [OpenSBI/Linux ELF]"
    echo "Default target: ${DEFAULT_PCI_BDF:-required as an argument}"
    echo "Default image: $DEFAULT_LINUX_IMAGE"
}
if [[ $# == 1 && ( $1 == -h || $1 == --help ) ]]; then usage; exit 0; fi
if (( $# > 2 )); then usage >&2; exit 2; fi

bdf=${1-$DEFAULT_PCI_BDF}
image=${2-$DEFAULT_LINUX_IMAGE}
if [[ -z $bdf ]]; then usage >&2; exit 2; fi
bdf=${bdf,,}
if [[ $bdf =~ ^[[:xdigit:]]{2}$ ]]; then bdf=0000:$bdf:00.0; fi
[[ $bdf =~ ^[[:xdigit:]]{4}:[[:xdigit:]]{2}:[01][[:xdigit:]]\.0$ ]] || die "Expected a PCI bus or PF0 BDF, for example 15 or 0000:15:00.0"
[[ -f $image && -r $image && -s $image ]] || die "Expected a readable, nonempty OpenSBI/Linux ELF: $image"
[[ $QUEUE_INDEX =~ ^(0|[1-9][0-9]*)$ ]] || die "QUEUE_INDEX must be a nonnegative integer"
(( EUID == 0 )) || die "Run this script with sudo"

ctl=$example_dir/build/qdma/dma-ctl
pci=/sys/bus/pci/devices/$bdf
[[ -x $ctl ]] || die "Run ./scripts/steps/dora_qdma.sh build first"
exec 9>"/run/lock/dora-qdma-$bdf.lock"
flock 9
[[ -r $pci/vendor && $(<"$pci/vendor") == 0x10ee && $(<"$pci/device") == 0x903f ]] || die "Expected DORA QDMA PF0 (10ee:903f) at $bdf"
[[ $pci/driver -ef /sys/bus/pci/drivers/qdma-pf && -r $pci/qdma/fs_alloc_gib ]] || die "Run ./scripts/steps/setup_qdma.sh $bdf first"
fs_gib=$(<"$pci/qdma/fs_alloc_gib")
[[ $fs_gib =~ ^[1-9][0-9]*$ ]] && (( fs_gib >= 8 )) || die "The guest needs at least 8 GiB of filesystem RAM on $bdf"
[[ $(<"$pci/qdma/fs_owner") == fpga ]] || die "Run ./scripts/steps/load_fs.sh $bdf to prepare the filesystem first"

# dma-ctl can list PFs and still report an absent VF driver
devices=$("$ctl" dev list) || :
qdma=$(awk -v bdf="$bdf" '$1 ~ /^qdma[[:xdigit:]]+$/ { count[$1]++; if ($2 == bdf) id = $1 } END { if (count[id] == 1) print id }' <<< "$devices")
[[ -n $qdma ]] || die "Could not identify a unique QDMA device for $bdf"
queue=$qdma-MM-$QUEUE_INDEX
[[ -c /dev/$queue ]] || die "Missing /dev/$queue. Run ./scripts/steps/setup_qdma.sh $bdf first"
states=$("$ctl" "$qdma" q list "$QUEUE_INDEX" 1)
for dir in H2C C2H; do
    grep -Eq "^$queue[[:space:]]+$dir[[:space:]]+online([[:space:]]|$)" <<< "$states" || die "$dir queue $QUEUE_INDEX is offline on $bdf"
done

echo "Loading $image through /dev/$queue on $bdf"
python3 "$example_dir/sw/load_linux_elf.py" "/dev/$queue" "$image"
echo "Boot started. Follow the board UART at 115200 baud"
