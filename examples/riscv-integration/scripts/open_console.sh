#!/usr/bin/env bash
set -euo pipefail

DEFAULT_TTY=/dev/ttyUSB6
BAUD_RATE=115200

usage() { echo "Usage: ${0##*/} [TTY device] (default: $DEFAULT_TTY at $BAUD_RATE baud)"; }
if [[ $# == 1 && ( $1 == -h || $1 == --help ) ]]; then usage; exit 0; fi
if (( $# > 1 )); then usage >&2; exit 2; fi

tty_device=${1:-$DEFAULT_TTY}
[[ -c $tty_device ]] || { echo "TTY device not found: $tty_device" >&2; exit 1; }
[[ -r $tty_device && -w $tty_device ]] || { echo "Read and write access required for $tty_device" >&2; exit 1; }
command -v screen >/dev/null || { echo "Install GNU Screen to open the serial console" >&2; exit 1; }

exec screen "$tty_device" "$BAUD_RATE"
