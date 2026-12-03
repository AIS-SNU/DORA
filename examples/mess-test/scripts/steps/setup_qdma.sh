#!/usr/bin/env bash
set -euo pipefail

INITIAL_QMAX=100
QUEUE_INDEX=0
UDEV_TIMEOUT=5

cd -- "$(dirname -- "$0")/../.."
die() { echo "$*" >&2; exit 1; }
usage() { echo "Usage: sudo ${0##*/} <PCI bus or PF0 BDF>"; }
if [[ $# == 1 && ( $1 == -h || $1 == --help ) ]]; then usage; exit 0; fi
if (( $# != 1 )); then usage >&2; exit 2; fi

# The caller reads the queue device from stdout
exec 3>&1 1>&2
bdf=$1
bdf=${bdf,,}
if [[ $bdf =~ ^[[:xdigit:]]{2}$ ]]; then bdf=0000:$bdf:00.0; fi
[[ $bdf =~ ^[[:xdigit:]]{4}:[[:xdigit:]]{2}:[01][[:xdigit:]]\.0$ ]] || die "Expected a PCI bus or PF0 BDF, for example 15 or 0000:15:00.0"
[[ $INITIAL_QMAX =~ ^[1-9][0-9]*$ ]] || die "INITIAL_QMAX must be a positive integer"
[[ $QUEUE_INDEX =~ ^(0|[1-9][0-9]*)$ ]] || die "QUEUE_INDEX must be a nonnegative integer"
(( EUID == 0 )) || die "Run this script with sudo"

module=build/qdma/qdma-pf.ko
ctl=build/qdma/dma-ctl
pci=/sys/bus/pci/devices/$bdf
[[ -f $module && -x $ctl ]] || die "Run ./scripts/steps/dora_qdma.sh build on this host first"
[[ -r $pci/vendor && $(<"$pci/vendor") == 0x10ee && $(<"$pci/device") == 0x903f ]] || die "Expected DORA QDMA PF0 (10ee:903f) at $bdf"
exec 9>"/run/lock/dora-qdma-$bdf.lock"
flock 9
driver=/sys/bus/pci/drivers/qdma-pf
if [[ -L $pci/driver && ! $pci/driver -ef $driver ]]; then
    die "$bdf is already bound to $(basename "$(readlink "$pci/driver")")"
fi
if [[ ! -d /sys/module/qdma_pf ]]; then
    echo "Loading $module"
    insmod "$module" || [[ -d /sys/module/qdma_pf ]] || die "Could not load $module"
fi
if [[ -r /sys/module/qdma_pf/srcversion ]]; then
    [[ $(< /sys/module/qdma_pf/srcversion) == "$(modinfo -F srcversion "$module")" ]] || die "A different qdma-pf module is already loaded"
fi
if [[ ! -L $pci/driver ]]; then
    echo "Binding $bdf to qdma-pf"
    echo "$bdf" > "$driver/bind"
fi
[[ $pci/driver -ef $driver && -w $pci/qdma/qmax ]] || die "QDMA queue setup is unavailable on $bdf"

# dma-ctl also probes for a VF driver, which can be absent on a PF-only host
devices=$("$ctl" dev list) || :
qdma=$(awk -v bdf="$bdf" '$1 ~ /^qdma[[:xdigit:]]+$/ { count[$1]++; if ($2 == bdf) id = $1 } END { if (count[id] == 1) print id }' <<< "$devices")
[[ -n $qdma ]] || die "Could not identify a unique QDMA device for $bdf: $devices"

current_qmax=$(<"$pci/qdma/qmax")
qmax=$current_qmax
if [[ $qmax == 0 ]]; then qmax=$INITIAL_QMAX; fi
(( QUEUE_INDEX < qmax )) || die "Queue $QUEUE_INDEX is outside the queue-pair limit of $qmax"

if [[ $current_qmax == 0 ]]; then echo "$qmax" > "$pci/qdma/qmax"; fi

queue=$qdma-MM-$QUEUE_INDEX
echo "Enabling memory-mapped queue $QUEUE_INDEX on $qdma (H2C and C2H)"
for dir in H2C C2H; do
    states=$("$ctl" "$qdma" q list "$QUEUE_INDEX" 1)
    state=$(awk -v q="$queue" -v dir="$dir" '$1 == q && $2 == dir {print $3}' <<< "$states")
    case $state in
        online) continue ;;
        "cfg'ed") ;;
        "") "$ctl" "$qdma" q add idx "$QUEUE_INDEX" mode mm dir "${dir,,}" ;;
        *) die "Unexpected $dir queue state: $state" ;;
    esac
    "$ctl" "$qdma" q start idx "$QUEUE_INDEX" dir "${dir,,}"
done

states=$("$ctl" "$qdma" q list "$QUEUE_INDEX" 1)
for dir in H2C C2H; do
    grep -Eq "^$queue[[:space:]]+$dir[[:space:]]+online([[:space:]]|$)" <<< "$states" || die "$dir queue $QUEUE_INDEX did not come online: $states"
done
if [[ ! -c /dev/$queue ]] && command -v udevadm >/dev/null; then
    udevadm settle --timeout="$UDEV_TIMEOUT"
fi
[[ -c /dev/$queue ]] || die "Missing /dev/$queue"
echo "Ready: /dev/$queue (H2C and C2H)"
printf '/dev/%s\n' "$queue" >&3
