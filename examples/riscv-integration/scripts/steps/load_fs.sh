#!/usr/bin/env bash
set -euo pipefail

example_dir=$(cd -- "$(dirname -- "$0")/../.." && pwd -P)
DEFAULT_FS_IMAGE="$example_dir/build/yocto/rootfs.ext4"
DEFAULT_PCI_BDF=""     # PCI bus or full BDF, leave empty to require an argument

die() { echo "$*" >&2; exit 1; }
usage() {
    echo "Usage: sudo ${0##*/} [PCI bus or BDF] [filesystem image]"
    echo "Default target: ${DEFAULT_PCI_BDF:-required as an argument}"
    echo "Default image: $DEFAULT_FS_IMAGE"
}
if [[ $# == 1 && ( $1 == -h || $1 == --help ) ]]; then usage; exit 0; fi
if (( $# > 2 )); then usage >&2; exit 2; fi

bdf=${1-$DEFAULT_PCI_BDF}
image=${2-$DEFAULT_FS_IMAGE}
if [[ -z $bdf ]]; then usage >&2; exit 2; fi
bdf=${bdf,,}
if [[ $bdf =~ ^[[:xdigit:]]{2}$ ]]; then bdf=0000:$bdf:00.0; fi
[[ $bdf =~ ^[[:xdigit:]]{4}:[[:xdigit:]]{2}:[01][[:xdigit:]]\.0$ ]] || die "Expected a PCI bus or PF0 BDF, for example 15 or 0000:15:00.0"
[[ -f $image && -r $image && -s $image ]] || die "Expected a readable, nonempty filesystem image: $image"
(( EUID == 0 )) || die "Run this script with sudo"

ctl=$example_dir/build/qdma/dma-ctl
fs_owner=$example_dir/../common/dora-qdma/QDMA/linux-kernel/scripts/fs_owner.sh
pci=/sys/bus/pci/devices/$bdf
[[ -x $ctl && -x $fs_owner ]] || die "Initialize the dora-qdma submodule and run ./scripts/steps/dora_qdma.sh build first"
exec 9>"/run/lock/dora-qdma-$bdf.lock"
flock 9
[[ -r $pci/vendor && $(<"$pci/vendor") == 0x10ee && $(<"$pci/device") == 0x903f ]] || die "Expected DORA QDMA PF0 (10ee:903f) at $bdf"
[[ $pci/driver -ef /sys/bus/pci/drivers/qdma-pf ]] || die "Run ./scripts/steps/setup_qdma.sh $bdf first"
owner=$("$fs_owner" "$bdf")
[[ $owner == host ]] || die "Filesystem owner on $bdf is '$owner'; loading requires host ownership"

# dma-ctl can list PFs and still report an absent VF driver
devices=$("$ctl" dev list) || :
qdma=$(awk -v bdf="$bdf" '$1 ~ /^qdma[[:xdigit:]]+$/ { count[$1]++; if ($2 == bdf) id = $1 } END { if (count[id] == 1) print id }' <<< "$devices")
[[ -n $qdma ]] || die "Could not identify a unique QDMA device for $bdf"
disk=/dev/$qdma-buf
[[ -b $disk ]] || die "Missing $disk. Run ./scripts/steps/setup_qdma.sh $bdf first"
mounts=$(lsblk -nr -o MOUNTPOINT "$disk")
[[ ! $mounts =~ [^[:space:]] ]] || die "Unmount $disk and its partitions before loading an image"
image_bytes=$(stat -Lc %s -- "$image")
capacity=$(blockdev --getsize64 "$disk")
(( image_bytes <= capacity )) || die "Image ($image_bytes bytes) exceeds $disk capacity ($capacity bytes)"

echo "Loading $image ($image_bytes bytes) onto $disk for $bdf"
dd if="$image" of="$disk" bs=1M conv=nocreat,notrunc,fsync status=progress
blockdev --flushbufs "$disk"
cmp -n "$image_bytes" -- "$image" "$disk"
"$fs_owner" "$bdf" fpga > /dev/null
echo "Filesystem verified and ready for FPGA access on $bdf"
