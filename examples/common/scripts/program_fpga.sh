#!/usr/bin/env bash
set -euo pipefail
script_dir=$(dirname -- "$(realpath -- "$0")")

usage() {
    cat <<'EOF'
Usage: program_fpga.sh <bitstream.bit>
       program_fpga.sh --list
       program_fpga.sh --check [bitstream.bit]
Select a listed U55C index or enter q to cancel.
--check checks the bitstream and the selected board's FPGA without programming it.
Remove the card from PCIe with remove_pcie.sh first, and run rescan_pcie.sh afterward.
EOF
}

mode=program
case ${1:-} in
    -h|--help) usage; exit 0 ;;
    --list) mode=list; shift ;;
    --check) mode=check; shift ;;
esac

bitstream=-
if [[ $mode == list ]]; then
    if (( $# != 0 )); then usage >&2; exit 2; fi
elif [[ $mode == program ]] || (( $# )); then
    if (( $# != 1 )); then usage >&2; exit 2; fi
    if [[ $1 != *.bit || ! -f $1 || ! -s $1 || ! -r $1 ]]; then
        echo "Expected a readable, nonempty .bit file: $1" >&2
        exit 2
    fi
    bitstream=$(realpath -e -- "$1")
    # The .bit header names the part the bitstream was built for (field b) and its build date and time (c and d)
    header=$(python3 - "$bitstream" <<'EOF'
import struct, sys
data = open(sys.argv[1], "rb").read(1024)
try:
    i = 2 + struct.unpack_from(">H", data, 0)[0]
    i += 2 + struct.unpack_from(">H", data, i)[0] - 1
    fields = {}
    while chr(data[i]) != "e":
        key, length = chr(data[i]), struct.unpack_from(">H", data, i + 1)[0]
        fields[key] = data[i + 3:i + 3 + length].rstrip(b"\0").decode("ascii")
        i += 3 + length
    print(fields["b"], fields["c"], fields["d"])
except (IndexError, KeyError, UnicodeDecodeError, struct.error):
    sys.exit(1)
EOF
    ) || { echo "Not a Vivado .bit file: $1" >&2; exit 2; }
    read -r bit_part bit_date bit_time <<< "$header"
    if [[ $bit_part != xcu55c* ]]; then
        echo "$1 is built for $bit_part, not for the U55C (xcu55c)" >&2
        exit 2
    fi
    echo "Bitstream: $bitstream"
    echo "           built for $bit_part on $bit_date at $bit_time"
fi

serials=()
for usb in /sys/bus/usb/devices/*; do
    if [[ -r $usb/product && -r $usb/serial && $(<"$usb/product") == A-U55C ]]; then
        serials+=("$(<"$usb/serial")")
    fi
done

exec "${VIVADO:-vivado}" -mode batch -nolog -nojournal -notrace \
    -source "$script_dir/../u55c/tcl/program_u55c.tcl" -tclargs "$mode" "$bitstream" "${serials[@]}"
