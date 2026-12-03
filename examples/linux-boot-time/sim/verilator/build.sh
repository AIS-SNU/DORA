#!/usr/bin/env bash
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
example=$(cd "$here/../.." && pwd)
repo=$(cd "$example/../.." && pwd)
cpu="$repo/examples/common/dora-chipyard-rtl/instances/boom-4core-gpio/ip/src"
if [[ ! -f $cpu/ChipTop.sv ]]; then
    echo "Missing Boom4CoreGPIO RTL at $cpu. Initialize the dora-chipyard-rtl submodule." >&2
    exit 1
fi
models="$repo/sim/axi_cpu_64B_e2e_no_host/tb_modules"
threads=${SIM_THREADS:-4}
jobs=${JOBS:-0}
[[ $threads =~ ^[1-9][0-9]*$ ]] || { echo "SIM_THREADS must be a positive integer" >&2; exit 2; }
[[ $jobs =~ ^(0|[1-9][0-9]*)$ ]] || { echo "JOBS must be a nonnegative integer" >&2; exit 2; }
build="$example/build/verilator-t$threads"
mkdir -p "$build/tmp"
exec 9>"$build/build.lock"
flock 9
export TMPDIR="$build/tmp"
export CCACHE_DIR="$build/ccache" CCACHE_TEMPDIR="$build/tmp"
cd "$repo/rtl"
shopt -s nullglob
verilator --cc --exe --build --timing --sv -O3 --threads "$threads" -j "$jobs" \
  --Mdir "$build" --top-module standalone_sim_top -o boot_sim \
  -Wno-fatal -Wno-TIMESCALEMOD -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-MULTIDRIVEN \
  -Wno-PINMISSING -Wno-CASEINCOMPLETE -Wno-UNOPTFLAT -DPRINTF_COND=0 \
  -MAKEFLAGS "OPT_FAST=-O3" -CFLAGS '-std=c++17' -Iinclude \
  interfaces/{lp_phy,mem_ch,mem_subch,ctrl_axis,bram,hbm_dfi}_if.sv \
  memory_controller/src/*.sv emulator/{frontend,backend}/src/*.sv \
  "$models"/{raw_dfi_mem_model,bram_sim,ctrl_axis_cdc}.sv \
  "$cpu"/*.sv "$cpu"/*.v "$here"/{boot_stack,standalone_sim_top}.sv "$here/standalone_sim_main.cpp"
