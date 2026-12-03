#!/usr/bin/env bash
set -e

here=$(cd -- "$(dirname -- "$0")" && pwd -P)
if [[ ${1:-} == -h || ${1:-} == --help ]]; then
    echo "Usage: ${0##*/} [path-to-pinned-poky path-to-pinned-meta-riscv]"
    exit 0
fi
exec "$here/yocto.sh" build "$@"
