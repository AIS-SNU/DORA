# Bandwidth-Latency Curve (MESS)

This example reproduces Figure 10(a) on the AMD Alveo U55C. A MESS-style traffic generator on the FPGA sends 32-byte requests to the DORA memory controller. It measures LPDDR6 read latency and bandwidth while the background traffic increases, for read ratios from 100% down to 60%.

This guide has two parts:

- **[Part 1: Instructions](#part-1-instructions)** has every step needed to reproduce Figure 10(a). Start here.
- **[Part 2: Details](#part-2-details)** explains the files, the sweep settings and how the traffic is measured. You do not need it to reproduce the figure.

## Part 1: Instructions

### Requirements

| Computer | What it needs | Setup guide |
|---|---|---|
| Build machine | AMD Vivado 2023.2 and the U55C board files | [FPGA build](../../docs/setup.md#fpga-build) |
| FPGA host (the computer with the U55C) | Vivado 2023.2 with its USB cable drivers, the host packages, Python 3 and Matplotlib | [FPGA host](../../docs/setup.md#fpga-host) and [Plotting](../../docs/setup.md#plotting) |

Both can be the same computer.

### 1. Build the bitstream

On the build machine, from the DORA repository root:

```sh
git submodule update --init -- examples/common/dora-qdma
cd examples/mess-test
make project                                 # prints the project name: mess-u55c_0
make bitstream mess-u55c_0                   # make bitstream <project name>
```

If `make project` prints a different name, use that name in the next command and in the path below.

### 2. Program the U55C

On the FPGA host, load [Vivado](../../docs/setup.md#fpga-build) and run these steps from `examples/mess-test/`.

#### 2.1 Remove the U55C from PCIe

```sh
lspci -Dnn -d 10ee:                       # lists Xilinx devices and their PCI addresses
./scripts/remove_pcie.sh 0000:15:00.0     # remove_pcie.sh <PCI address of your U55C>
```

#### 2.2 Program the same U55C over JTAG

```sh
./scripts/program_fpga.sh build/mess-u55c_0/mess-u55c_0.runs/impl_1/design_1_wrapper.bit  # program_fpga.sh <bitstream path>
```

Choose the Vivado index for the USB cable connected to the card you removed. The menu lists only U55C boards and waits for your selection. Enter `q` to cancel.

#### 2.3 Rescan PCIe

```sh
./scripts/rescan_pcie.sh 0000:15:00.0     # rescan_pcie.sh <same PCI address used for removal>
```

Continue to step 3 when the script prints `Ready:` with your card's PCI address and `10ee:903f`. If the rescan fails, reprogram the same U55C with the bitstream, then reboot the FPGA host server.

### 3. Run the sweep

On the FPGA host, from `examples/mess-test/`, pass the PCI address shown by the rescan:

```sh
./scripts/run_mess.sh 0000:15:00.0           # run_mess.sh <PCI address>
```

The script may ask for your sudo password to load the PCIe driver. It then measures all nine read ratios and draws the plots. To check that everything works before the full sweep, run it once with `--quick` added, which measures only three loads per ratio.

### 4. Check the results

Each run creates a new folder named `results/dora-mess.<random>/` and prints its path.

| File | Contents |
|---|---|
| `mess_fig10a.png` | Figure 10(a) |
| `mess.csv` | All measurements |
| `mess_p50.png` | Median latency for every measured read ratio |

---

## Part 2: Details

Nothing below is needed to reproduce the figure. It explains how the example is organized and what you can change. Run the commands from `examples/mess-test/`. They use `0000:15:00.0` as the card's PCI address; replace it with yours.

### Directory structure

```text
mess-test/
├── Makefile                    make project, make bitstream and make clean
├── requirements.txt            Python packages for the plots
├── hw/
│   ├── rtl/                    Traffic generator (mess_ch_*), its control registers (mess_axi_ctrl.v)
│   │                           and the 32-byte channel controller wrapper (mem_ctrl_ch_32B*)
│   └── fpga/
│       ├── tcl/                Project, block design and bitstream scripts
│       ├── constraint/         Timing constraints
│       └── interfaces/         MESS_CH_32B interface definition for Vivado
├── scripts/
│   ├── remove_pcie.sh          Removes the U55C from PCIe
│   ├── program_fpga.sh         Selects and programs the U55C over JTAG
│   ├── rescan_pcie.sh          Rescans PCIe and checks for the DORA device
│   ├── run_mess.sh             Runs the whole sweep and draws the plots
│   └── steps/                  Driver build and setup, the sweep and plots (mess.py)
│                               and register access (mess_ctrl.py)
├── sim/                        Simulation testbench of the traffic generator, for development
├── tests/                      Unit tests of the host scripts
├── build/                      Created by the build: Vivado projects and the driver build
└── results/                    Created by each run: measurements and plots
```

The bitstream script and U55C memory-system scripts are shared with the other examples in [examples/common/u55c/](../common/u55c/). The PCIe DMA driver is the [dora-qdma](../common/dora-qdma) submodule. The DORA RTL comes from [rtl/](../../rtl/).

### Sweep settings

The default command measures one probe-only baseline, then all nine Figure 10(a) read ratios (100%, 95%, 90%, 85%, 80%, 75%, 70%, 65%, 60%) at all 51 NOP settings down to 1. Each point runs five times. Each repeat starts with 200,000 warmup cycles, then measures 16,384 completed probes. For bandwidth, the host drops the highest and lowest repeat and averages the middle three. The p50 latency uses all 81,920 probe latencies. The CSV records the total counters across all five repeats.

Set `WARMUP`, `PROBES`, `REPEATS` and `TRIM_RATIO` at the top of `scripts/run_mess.sh`, or pass `--warmup-cycles`, `--probes`, `--repeats` and `--trim-ratio`. `--quick` measures the same nine ratios at three loads with one repeat of 1,000 warmup cycles and 256 probes. For example:

```sh
./scripts/run_mess.sh 0000:15:00.0 --read-percents 100,50 --nops 8,2,1.5,1 --warmup-cycles 1000 --probes 256  # run_mess.sh <PCI address> [sweep options]
```

### Plot a saved CSV

To regenerate the plots from a saved CSV:

```sh
python3 scripts/steps/mess.py plot /path/to/mess.csv              # mess.py plot <CSV file>; writes mess_p50.png next to it
python3 scripts/steps/mess.py plot /path/to/mess.csv --figure10a  # mess.py plot <CSV file> --figure10a; writes mess_fig10a.png next to it
```

`mess_fig10a.png` uses the Figure 10(a) p50 panel with fixed axes of 0–30 GB/s and 80–150 ns, a two-column read-ratio legend, and the theoretical bandwidth line at 28.44 GB/s. It plots every measured nonzero NOP for each available ratio from 60% through 100% in 5% steps. `mess_p50.png` includes all measured ratios and expands its axes to fit.

### Run the steps individually

`run_mess.sh` runs these steps in order: build the driver, load it and enable a queue, run the sweep, then plot.

```sh
./scripts/steps/dora_qdma.sh build
queue=$(sudo ./scripts/steps/setup_qdma.sh 0000:15:00.0)  # setup_qdma.sh <PCI address>
mkdir -p results
sudo python3 -B scripts/steps/mess.py sweep --device "$queue" --bdf 0000:15:00.0 --quick --out - > results/point.csv  # --bdf <PCI address>
python3 scripts/steps/mess.py plot results/point.csv
```

### Vivado project and bitstream

Plain `make` and `make project mess` also create this project. Each invocation creates a numbered project under `build/`. Use the name it prints for the bitstream command.

While a build is running, `make bitstream-early mess-u55c_0` in a second terminal waits for routing to finish and writes `build/<project>/design_1_wrapper_routed.bit`. If post-route physical optimization is still running, Vivado stops it after writing the bitstream, so the original Make command can report a cancellation. Check the routed timing report before programming the board.

The Vivado block design has four top-level hierarchies. The host configures `mess_test` over PCIe through the QDMA in `peripherals`. The generator in `mess_test` issues 32-byte requests to `memory_controller` over `MESS_CH_32B`. The controller connects both subchannels to `emulator` over one `LPDDR6_PHY` interface.

### How the traffic is generated and measured

The example-local `mem_ctrl_ch_32B` wrapper drives two `mem_ctrl_subch_top` instances. Address bit 5 selects the subchannel, so 0x00 and 0x20 select the same local address on subchannels 0 and 1. Each channel request transfers one 32-byte beat. Read responses carry the request ID and can return in either subchannel order. Each subchannel reports its write completions independently.

The runner and controller run at 100 MHz. The shared emulator connects 32 row buffers and 16 bank tile handlers to two HBM PHYs at 400 MHz. QDMA reaches the runner's control registers through a 64 KiB window at offset zero.

The runner alternates stream and probe opportunities, keeps one random read probe outstanding, and selects reads or writes per background request. Background addresses alternate subchannels and rotate through 16 banks per subchannel, with 64 column slots per row and a four-slot offset per bank. NOP 1 offers traffic on every stream turn. NOP 1.5 alternates gaps of one and two stream turns. NOP 0 runs probes alone. Fractional NOP values need the current `mess` bitstream. With an older two-subchannel bitstream, use integer `--nops`.

Latency starts when the channel accepts the probe and ends when its data returns. The FPGA stores up to 16,384 full-width latency samples per repeat. The host reads those samples before starting the next repeat and computes the median over the pooled samples.

Bandwidth counts all completed 32-byte accesses in the measurement window, including probes. The plots convert cycles to time with the LPDDR6 clock period of 375 ps. The CSV also contains latency in FPGA time at the configured clock.

The address layout of the 32-byte requests is in the [configuration guide](../../docs/configuration.md#32-byte-requests-bandwidth-latency-curve).

### Cleanup

`make clean mess-u55c_0` removes one project. `make clean` removes the example's entire `build/` directory, including the local driver build, and its `results/` directory, including saved measurements and plots.
