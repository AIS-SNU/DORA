#!/usr/bin/env bash
set -eo pipefail

DEFAULT_JOBS=8
DEFAULT_WORK_DIR=    # Set to a local disk to choose the Yocto workspace
POKY_REV=353491479086e8d3f209d5cce0019a29e143b064
META_RISCV_REV=76727db91108f53afc8a5b72651167c4446b5fcb

usage() { echo "Usage: ${0##*/} [build|setup] [path-to-pinned-poky [path-to-pinned-meta-riscv]]"; }
die() { echo "$*" >&2; exit 1; }

case ${1:-build} in
    build|setup) action=${1:-build} ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac
(( $# <= 3 )) || { usage >&2; exit 2; }
jobs=${JOBS:-$DEFAULT_JOBS}
[[ $jobs =~ ^[1-9][0-9]*$ ]] || die "JOBS must be a positive integer"

here=$(cd -- "$(dirname -- "$0")" && pwd -P)
out=$(realpath -m -- "$here/../../build/yocto")
work=${YOCTO_WORK_DIR:-$DEFAULT_WORK_DIR}
if [[ -z $work ]]; then
    if [[ $(stat -f -c %T "$here") == nfs* ]]; then
        key=$(printf '%s' "$here" | sha256sum | cut -c1-12)
        work=/var/tmp/dora-yocto-$(id -u)-$key
        mkdir -m 700 -- "$work" 2>/dev/null || [[ -d $work && -O $work && ! -L $work ]] || die "Set YOCTO_WORK_DIR to a writable local directory"
    else
        work=$out/work
    fi
fi
work=$(realpath -m -- "$work")
[[ "$work$here" != *[[:space:]]* ]] || die "Use paths without whitespace for BitBake"
mkdir -p -- "$work/sources"
[[ $(stat -f -c %T "$work") != nfs* ]] || die "Set YOCTO_WORK_DIR to a local filesystem (BitBake TMPDIR cannot use NFS)"
echo "Yocto workspace: $work"
exec 9>"$work/yocto.lock"
flock 9

prepare_source() (
    name=$1
    url=$2
    revision=$3
    dir=$4
    if [[ ! -e $dir ]]; then
        tmp=$(mktemp -d "$work/sources/.$name.XXXXXXXX")
        trap 'rm -rf -- "$tmp"' EXIT
        git -C "$tmp" init -q
        git -C "$tmp" remote add origin "$url"
        git -C "$tmp" fetch --depth 1 origin "$revision"
        git -C "$tmp" checkout -q --detach "$revision"
        mv -T -- "$tmp" "$dir"
    fi
    [[ -e $dir/.git && $(git -C "$dir" rev-parse HEAD) == "$revision" ]] || die "$name must be at $revision: $dir"
    changes=$(git -C "$dir" status --short --untracked-files=normal)
    if [[ -n $changes ]]; then
        printf 'Warning: using local changes in %s\n%s\n' "$dir" "$changes" >&2
    fi
)

poky=$work/sources/poky
riscv=$work/sources/meta-riscv
if (( $# >= 2 )); then poky=$(realpath -e -- "$2") || die "Poky checkout not found: $2"; fi
if (( $# >= 3 )); then riscv=$(realpath -e -- "$3") || die "meta-riscv checkout not found: $3"; fi
[[ "$poky$riscv" != *[[:space:]]* ]] || die "Use source paths without whitespace for BitBake"
prepare_source poky https://git.yoctoproject.org/poky "$POKY_REV" "$poky"
prepare_source meta-riscv https://github.com/riscv/meta-riscv.git "$META_RISCV_REV" "$riscv"

export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 PYTHONDONTWRITEBYTECODE=1
unset BDIR BUILDDIR OEROOT BITBAKEDIR BBEXTRA TEMPLATECONF
source "$poky/oe-init-build-env" "$work/build" >/dev/null
[[ $(pwd -P) == "$work/build" ]] || die "Expected Poky to initialize $work/build"
cat > conf/bblayers.conf <<LAYERS
POKY_BBLAYERS_CONF_VERSION = "2"
BBPATH = "\${TOPDIR}"
BBFILES ?= ""
BBLAYERS = "$poky/meta $poky/meta-poky $poky/meta-yocto-bsp $riscv $here/meta-boot-time"
LAYERS
cat > conf/local.conf <<CONFIG
require conf/measurement.inc
BB_NUMBER_THREADS = "$jobs"
PARALLEL_MAKE = "-j$jobs"
CONFIG

if [[ $action == setup ]]; then
    bitbake -p dora-initramfs-image opensbi 9>&-
    exit
fi
bitbake dora-initramfs-image opensbi 9>&-
deploy=$(bitbake-getvar -r opensbi --value DEPLOY_DIR_IMAGE 9>&-)
[[ -s $deploy/fw_payload.elf ]] || die "Missing boot ELF: $deploy/fw_payload.elf"
mkdir -p -- "$out"
image=$out/linux_boot_standalone_measure.bin
tmp_image=$(mktemp "$out/.linux_boot_standalone_measure.XXXXXXXX")
trap 'rm -f -- "$tmp_image"' EXIT
install -m 0644 -- "$deploy/fw_payload.elf" "$tmp_image"
mv -fT -- "$tmp_image" "$image"
echo "Built $image"
