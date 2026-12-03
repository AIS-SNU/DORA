#!/usr/bin/env bash
set -euo pipefail

example_dir=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
steps_dir=$example_dir/scripts/steps
build_dir=$example_dir/build
DEFAULT_PCI_BDF=""     # PCI bus or full BDF, leave empty to require an argument
DEFAULT_FS_GIB=32
DEFAULT_FS_IMAGE="$build_dir/yocto/rootfs.ext4"
DEFAULT_LINUX_IMAGE="$build_dir/yocto/rocket-linux.elf"

die() { echo "$*" >&2; exit 1; }
usage() {
    echo "Usage: ${0##*/} [PCI bus or BDF] [filesystem GiB] [filesystem image] [OpenSBI/Linux ELF]"
    echo "Default target: ${DEFAULT_PCI_BDF:-required as an argument}, filesystem RAM: $DEFAULT_FS_GIB GiB"
    echo "Default images: $DEFAULT_FS_IMAGE and $DEFAULT_LINUX_IMAGE"
}
if [[ $# == 1 && ( $1 == -h || $1 == --help ) ]]; then usage; exit 0; fi
if (( $# > 4 )); then usage >&2; exit 2; fi

bdf=${1:-$DEFAULT_PCI_BDF}
fs_gib=${2:-$DEFAULT_FS_GIB}
fs_image=${3:-$DEFAULT_FS_IMAGE}
linux_image=${4:-$DEFAULT_LINUX_IMAGE}
if [[ -z $bdf ]]; then usage >&2; exit 2; fi
[[ $fs_gib =~ ^[1-9][0-9]{0,2}$ ]] && (( fs_gib >= 8 && fs_gib <= 128 )) || die "Linux requires 8–128 GiB of filesystem RAM"
for image in "$fs_image" "$linux_image"; do
    [[ -f $image && -r $image && -s $image ]] || die "Expected a readable, nonempty image: $image"
done

module=$build_dir/qdma/qdma-pf.ko
if [[ ! -f $module || ! -x $build_dir/qdma/dma-ctl || $(modinfo -F vermagic "$module") != "$(uname -r) "* ]]; then
    "$steps_dir/dora_qdma.sh" build
fi

as_root=()
if (( EUID != 0 )); then as_root=(sudo); fi
"${as_root[@]}" "$steps_dir/setup_qdma.sh" "$bdf" "$fs_gib"
"${as_root[@]}" "$steps_dir/load_fs.sh" "$bdf" "$fs_image"
"${as_root[@]}" "$steps_dir/load_linux.sh" "$bdf" "$linux_image"
