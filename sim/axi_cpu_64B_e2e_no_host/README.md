# 64-Byte AXI End-to-End Simulation

This testbench sends 64-byte AXI reads and writes through the DORA memory controller and emulator, and checks every response. It needs no FPGA and no submodules.

## Requirements

- Verilator 5 on your `PATH`, GNU Make, a C++ compiler with coroutine support and the zlib headers ([RTL simulation setup](../../docs/setup.md#rtl-simulation))
- Optional, for Vivado XSim: the Vivado 2023.2 environment, or `VIVADO_BIN` set to Vivado's `bin/` folder

## Quick test

From the DORA repository root:

```sh
cd sim/axi_cpu_64B_e2e_no_host
./sim build
OPS=200 ./sim run                            # OPS=<number of requests>
```

The run should end with:

```text
E2E PASS reads=100 writes=100 setup_writes=32 checked=100 seed=1
```

Without `OPS`, `./sim run` runs the full default workload of one million requests. After changing the RTL or the testbench, run `./sim build` again.

## Commands

| Action | Verilator (default) | Vivado XSim |
|---|---|---|
| Build | `./sim build` | `./sim xsim build` |
| Run the last successful build | `./sim run` | `./sim xsim run` |
| Build and run | `./sim all` | `./sim xsim all` |
| Delete the build and list what was removed | `./sim clean` | `./sim xsim clean` |

## Workload options

Set these as environment variables for a single run. They need no rebuild. To change the defaults, edit the top of the `sim` script.

```sh
READ_PCT=70 CHECK_INTEGRITY=1 OPS=500 SEED=7 ./sim run  # <option>=<value> ./sim run; options below
```

| Option | Default | Meaning |
|---|---:|---|
| `READ_PCT` | 50 | Percentage of measured 64-byte requests that are reads, from 0 to 100 |
| `CHECK_INTEGRITY` | 1 | 1 compares both 32-byte beats of every read with the expected data. 0 allows reads from any address without checking |
| `OPS` | 1000000 | Total measured 64-byte reads and writes, from 1 to 10,000,000. For example, `OPS=500 READ_PCT=70` issues 350 reads and 150 writes. The read count is rounded to the nearest whole request |
| `SEED` | 1 | Random seed for the addresses, data patterns and stalls |
| `WAVES` | 0 | 1 records waveforms. See [Waveforms](#waveforms) |

When integrity checking is on and the run has at least one read, the generator first writes 32 addresses through AXI and waits for their responses. These setup writes are counted separately. A checked read can target any completed write, including one from the measured phase. Writes to a checked address wait until its outstanding reads finish.

### Build and time limits

| Variable | Default | Meaning |
|---|---|---|
| `BUILD_DIR` | `build/<simulator>` | Output folder. Use the same value for build, run and clean |
| `JOBS` | 4 | Parallel Verilator compile jobs |
| `TIMEOUT_CYCLES` | 100 cycles per request, at least 1,000,000 | Simulation watchdog |
| `TIMEOUT` | 1 second per 250 requests, at least 300 | Wall-clock limit in seconds |

## Waveforms

After building, turn on recording for a single run:

```sh
WAVES=1 ./sim run       # writes build/verilator/waves.fst
WAVES=1 ./sim xsim run  # writes build/xsim/waves.wdb
```

Open the FST file in GTKWave or the WDB file in Vivado. XSim uses `scripts/xsim_waves.tcl` to record the testbench hierarchy. Each recorded run replaces that simulator's previous waveform. Runs with `WAVES=0` keep it, and `clean` deletes it.

## Reading the output

The console and `build/<simulator>/run.log` show progress. Each run replaces the previous log. Progress lines appear roughly every 10% of the workload, or every 1,000 completions for longer runs, and once more at the end. For example, `OPS=200 ./sim run` ends with:

```text
E2E PROGRESS completed=200/200 reads=100/100 writes=100/100 matched_reads=100
...
E2E PASS reads=100 writes=100 setup_writes=32 checked=100 seed=1
```

- `completed`, `reads` and `writes` count finished 64-byte requests against their targets. Setup writes are not included.
- `matched_reads` counts reads whose two 32-byte beats both matched the expected data. It shows `off` when integrity checking is disabled.

## Testbench design

### What it tests

The generator stresses both subchannels with multiple AXI IDs, bank and row conflicts, independent AW and W timing, and stalls on R and B. In both integrity modes, the scoreboard checks response IDs, handshakes and `RLAST`. The DFI masks show which handlers issued reads and writes. Bit `8 * stack + handler` identifies each one.

### Controller configuration

The testbench uses the shared RTL defaults, the same as the Bandwidth-Latency Curve (MESS) example. Each subchannel has 16 read address slots, 64 write address slots and 16 tickets per stream in each direction. The AXI channel tracks 32 writes per stream and splits each 64-byte request into two 32-byte beats. The RISC-V Integration and Linux Boot Time examples use the smaller R1W1 configuration. [CPU example and shared RTL defaults](../../examples/riscv-integration/README.md#memory-controller-configuration)

### Hierarchy

`tb_modules/tb_top.sv` directly instantiates `axi_cpu_64B`, `mem_ctrl_ch_top_wrapper`, one `emulator_ch_top` containing both subchannel frontends, and 16 `bank_tile_handler_ch_phy` instances. Each stack has a `tb_memory_backend` containing the BRAM, clock crossings, and raw DFI storage models. The AXI generator and scoreboard are separate modules in `tb_modules/`.

## Acknowledgment

This end-to-end simulation testbench and its run script were developed with assistance from OpenAI Codex.
