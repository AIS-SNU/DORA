#!/usr/bin/env bash
set -euo pipefail

die() { echo "$*" >&2; exit 1; }
(( EUID == 0 && ($# == 3 || $# == 4) )) || die "Usage: sudo ${0##*/} <PF0 BDF> <Linux ELF> <timeout ms> [results directory]"
bdf=$1
image=$2
timeout_ms=$3
[[ $bdf =~ ^[[:xdigit:]]{4}:[[:xdigit:]]{2}:[01][[:xdigit:]]\.0$ ]] || die "Invalid PF0 BDF: $bdf"

example_dir=$(cd -- "$(dirname -- "$0")/../.." && pwd -P)
module=$example_dir/build/qdma/qdma-pf.ko
ctl=$example_dir/build/qdma/dma-ctl
pci=/sys/bus/pci/devices/$bdf
INITIAL_QMAX=100
QUEUE_INDEX=0
UDEV_TIMEOUT=5

echo "DORA boot on $bdf using $image"

# Hold the per-board lock through image loading, hart release, and result capture.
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
# The DORA PF driver exports this attribute even with zero filesystem RAM.
[[ -r $pci/qdma/fs_alloc_gib ]] || die "$bdf requires the DORA build of qdma-pf"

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

exec python3 -B "$example_dir/scripts/steps/dora_counter.py" "$bdf" "/dev/$queue" "$image" "$timeout_ms" "${4:-$example_dir/results}"
