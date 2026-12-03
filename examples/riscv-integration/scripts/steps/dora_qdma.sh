#!/usr/bin/env bash
set -eu
example_dir=$(cd -- "$(dirname -- "$0")/../.." && pwd -P)
exec "$example_dir/../common/scripts/dora_qdma.sh" "$example_dir" "$@"
