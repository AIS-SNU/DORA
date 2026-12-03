#!/usr/bin/env bash
set -euo pipefail

# Build defaults
DEFAULT_ACTION=build   # build or clean
DEFAULT_JOBS=4         # Parallel driver build jobs, overridable with JOBS

source_dir=$(cd -- "$(dirname -- "$0")/.." && pwd -P)/dora-qdma/QDMA/linux-kernel
cd -- "${1:?Expected the example directory}"
shift
output_dir=build/qdma
usage() { echo "Usage: ${0##*/} [build|clean] (default: $DEFAULT_ACTION, jobs: ${JOBS:-$DEFAULT_JOBS})"; }

if (( $# > 1 )); then usage >&2; exit 2; fi
case ${1-$DEFAULT_ACTION} in
    build) ;;
    clean)
        echo "Removing $output_dir/ (qdma-pf.ko and dma-ctl)"
        rm -rf -- "$output_dir"
        exit 0 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac

if [[ ! -f "$source_dir/Makefile" ]]; then
    echo "From the DORA repository root, run: git submodule update --init -- examples/common/dora-qdma" >&2
    exit 1
fi

# The driver Makefile writes objects and symlinks into its source tree
work=$(mktemp -d)
staged=
trap 'rm -rf -- "$work"; if [[ -n "$staged" ]]; then rm -rf -- "$staged"; fi' EXIT
cp -a -- "$source_dir" "$work/qdma"
echo "Building the QDMA PF driver for the host kernel"
make -C "$work/qdma" -j"${JOBS:-$DEFAULT_JOBS}" driver MODULE=pf
echo "Building dma-ctl"
make -C "$work/qdma/apps" -j1 dma-ctl

mkdir -p -- "$output_dir"
staged=$(mktemp -d "$output_dir/.stage.XXXXXXXX")
install -m 644 -- "$work/qdma/bin/qdma-pf.ko" "$staged/qdma-pf.ko"
install -m 755 -- "$work/qdma/bin/dma-ctl" "$staged/dma-ctl"
mv -ft "$output_dir" -- "$staged/qdma-pf.ko" "$staged/dma-ctl"
echo "Built $output_dir/qdma-pf.ko and $output_dir/dma-ctl"
