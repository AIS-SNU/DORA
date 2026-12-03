#!/usr/bin/env bash
set -eo pipefail

# Build defaults
DEFAULT_JOBS=8
DEFAULT_WORK_DIR=                         # Set to a local disk to choose the Yocto workspace
POKY_REV=353491479086e8d3f209d5cce0019a29e143b064

usage() { echo "Usage: ${0##*/} [build|setup] [path-to-pinned-poky]"; }
die() { echo "$*" >&2; exit 1; }
case ${1:-build} in
    build|setup) action=${1:-build} ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac
(( $# <= 2 )) || { usage >&2; exit 2; }
jobs=${JOBS:-$DEFAULT_JOBS}
[[ $jobs =~ ^[1-9][0-9]*$ ]] || die "JOBS must be a positive integer"

here=$(cd -- "$(dirname -- "$0")" && pwd -P)
out=$(realpath -m "$here/../../build/yocto")
work=${YOCTO_WORK_DIR:-$DEFAULT_WORK_DIR}
if [[ -z $work ]]; then
    case $(stat -f -c %T "$here") in
        nfs*)
            key=$(printf '%s' "$here" | sha256sum | cut -c1-12)
            work=/var/tmp/dora-yocto-$(id -u)-$key
            if ! mkdir -m 700 -- "$work" 2>/dev/null; then
                [[ -d $work && -O $work && ! -L $work ]] || die "Set YOCTO_WORK_DIR to a writable local directory"
            fi ;;
        *) work=$out/work ;;
    esac
fi
work=$(realpath -m -- "$work")
mkdir -p -- "$work/sources"
[[ $(stat -f -c %T "$work") != nfs* ]] || die "Set YOCTO_WORK_DIR to a local filesystem (BitBake TMPDIR cannot use NFS)"
[[ "$work$here" != *[[:space:]]* ]] || die "Use paths without whitespace for BitBake"

if [[ -n ${2:-} ]]; then
    poky=$(realpath -e -- "$2") || die "Poky checkout not found: $2"
    [[ -f $poky/oe-init-build-env ]] || die "Invalid Poky checkout: $poky"
else
    poky=$work/sources/poky
    if [[ ! -d $poky ]]; then
        tmp=$(mktemp -d "$work/sources/.poky.XXXXXXXX")
        git -C "$tmp" init -q
        git -C "$tmp" remote add origin https://git.yoctoproject.org/poky
        git -C "$tmp" fetch --depth 1 origin "$POKY_REV"
        git -C "$tmp" checkout -q --detach "$POKY_REV"
        mv -T -- "$tmp" "$poky"
    fi
fi
[[ $(git -C "$poky" rev-parse HEAD) == "$POKY_REV" ]] || die "Poky must be at $POKY_REV"
[[ $poky != *[[:space:]]* ]] || die "Use a Poky path without whitespace"
changes=$(git -C "$poky" status --short --untracked-files=normal)
if [[ -n $changes ]]; then
    printf 'Warning: using local changes in %s\n%s\n' "$poky" "$changes" >&2
fi

echo "Yocto workspace: $work"
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8
build_dir=$(realpath -m -- "$work/build")
unset BDIR OEROOT BITBAKEDIR BBEXTRA TEMPLATECONF
source "$poky/oe-init-build-env" "$build_dir" >/dev/null
[[ $BUILDDIR == "$build_dir" && $(pwd -P) == "$build_dir" ]] || die "Expected Poky to initialize $build_dir"
cat > conf/bblayers.conf <<LAYERS
POKY_BBLAYERS_CONF_VERSION = "2"
BBPATH = "\${TOPDIR}"
BBFILES ?= ""
BBLAYERS = "$poky/meta $poky/meta-poky $poky/meta-yocto-bsp $here/meta-dora"
LAYERS
cat > conf/auto.conf <<CONFIG
require conf/dora.inc
BB_NUMBER_THREADS = "$jobs"
PARALLEL_MAKE = "-j$jobs"
CONFIG
if [[ $action == setup ]]; then
    bitbake -p dora-linux
    exit
fi
bitbake dora-linux opensbi
firmware_dir=$(bitbake-getvar -r opensbi --value DEPLOY_DIR_IMAGE)
image_dir=$(bitbake-getvar -r dora-linux --value DEPLOY_DIR_IMAGE)
image_name=$(bitbake-getvar -r dora-linux --value IMAGE_LINK_NAME)
elf=$firmware_dir/fw_payload.elf
rootfs=$image_dir/$image_name.ext4
[[ -s $elf ]] || die "Missing boot ELF: $elf"
[[ -s $rootfs ]] || die "Missing ext4 image: $rootfs"
mkdir -p -- "$out"
rm -f -- "$out/SHA256SUMS"  # Retire the manifest from earlier builds
install -m 644 "$elf" "$out/rocket-linux.elf"
install -m 644 "$rootfs" "$out/rootfs.ext4"
echo "Built $out/rocket-linux.elf and $out/rootfs.ext4"
