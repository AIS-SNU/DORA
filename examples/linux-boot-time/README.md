# Linux Boot Time

This example reproduces Figure 10(b): Linux boot time on DORA (the U55C) and in two simulators, Verilator and gem5 + Ramulator. You run only DORA. The two simulator baselines are presaved from the paper, because the Verilator boot alone takes about five days.

The same FPGA build also provides the [Table IV resource breakdown](#d-reproduce-table-iv).

This guide has two parts:

- **[Part 1: Instructions](#part-1-instructions)** has the steps for Figure 10(b) and Table IV.
- **[Part 2: Details](#part-2-details)** explains the files, the options and how the time is measured. You do not need it to reproduce the figure.

## Part 1: Instructions

Run the FPGA boot steps on the host with the U55C. For Table IV alone, run A1 and D on the Vivado build machine.

| Step | What you do | Time |
|---|---|---|
| **[A. Run DORA](#a-run-dora)** | Build the bitstream and the Linux image, then boot Linux on the U55C and measure it | Several hours to generate the bitstream. A few minutes per boot once the bitstream and Linux image are ready |
| **[B. Plot with the presaved baselines](#b-plot-with-the-presaved-baselines)** | Draw Figure 10(b) from your DORA time and the presaved Verilator and gem5 + Ramulator times | Seconds |
| *Optional:* **[C. Run the Verilator baseline](#c-optional-run-the-verilator-baseline)** | Measure Verilator yourself instead of using its presaved time | About five days |
| **[D. Reproduce Table IV](#d-reproduce-table-iv)** | Report U55C utilization from the checkpoint built in A1 | A few minutes |

### Requirements

| What it needs | Used in | Setup guide |
|---|---|---|
| AMD Vivado 2023.2 and the U55C board files | A and D | [FPGA build](../../docs/setup.md#fpga-build) |
| Vivado USB cable drivers and the host packages | A | [FPGA host](../../docs/setup.md#fpga-host) |
| The Yocto host packages, a regular (non-root) user and local disk space | A | [Linux images](../../docs/setup.md#linux-images-and-cpu-models) |
| Python 3 with Matplotlib | B and C | [Plotting](../../docs/setup.md#plotting) |
| Verilator 5 | C only | [RTL simulation](../../docs/setup.md#rtl-simulation) |

First, fetch the submodules from the DORA repository root:

```sh
git submodule update --init -- examples/common/dora-chipyard-rtl examples/common/dora-qdma
cd examples/linux-boot-time
```

Run every command below from `examples/linux-boot-time/`.

### A. Run DORA

#### A1. Build the bitstream

```sh
make project                                 # prints the project name: linux-boot-time-u55c_0
make bitstream linux-boot-time-u55c_0        # make bitstream <project name>
```

If `make project` prints a different name, use that name in the next command and in the path below.

#### A2. Build the Linux image

```sh
./sw/yocto/yocto.sh build                    # writes build/yocto/linux_boot_standalone_measure.bin
```

This builds OpenSBI 1.4 and Linux 6.6.111 with an initramfs, using the same Yocto setup as the RISC-V Integration example. The first build downloads the pinned sources. If you build on another computer, copy `build/yocto/linux_boot_standalone_measure.bin` to `examples/linux-boot-time/build/yocto/` on the FPGA host. [Image guide](sw/yocto/README.md)

#### A3. Program the U55C

On the FPGA host, load [Vivado](../../docs/setup.md#fpga-build) and run these steps from `examples/linux-boot-time/`.

##### A3.1 Remove the U55C from PCIe

```sh
lspci -Dnn -d 10ee:                       # lists Xilinx devices and their PCI addresses
./scripts/remove_pcie.sh 0000:15:00.0     # remove_pcie.sh <PCI address of your U55C>
```

##### A3.2 Program the same U55C over JTAG

```sh
./scripts/program_fpga.sh build/linux-boot-time-u55c_0/linux-boot-time-u55c_0.runs/impl_1/design_1_wrapper.bit  # program_fpga.sh <bitstream path>
```

Choose the Vivado index for the USB cable connected to the card you removed. The menu lists only U55C boards and waits for your selection. Enter `q` to cancel.

##### A3.3 Rescan PCIe

```sh
./scripts/rescan_pcie.sh 0000:15:00.0     # rescan_pcie.sh <same PCI address used for removal>
```

Continue to A4 when the script prints `Ready:` with your card's PCI address and `10ee:903f`. If the rescan fails, reprogram the same U55C with the bitstream, then reboot the FPGA host server.

#### A4. Boot and measure

Pass the PCI address shown by the rescan in A3:

```sh
./scripts/run_dora.sh 0000:15:00.0           # run_dora.sh <PCI address>
```

The script may ask for your sudo password to load the PCIe driver. It boots the image from A2 and saves the boot time in `results/dora-<run>/result.json`. Each boot needs a freshly programmed card, so repeat A3 before every new U55C measurement.

### B. Plot with the presaved baselines

```sh
./scripts/plot_boot_time.py --presaved-baselines    # writes results/linux_boottime.pdf
```

`results/linux_boottime.pdf` is Figure 10(b). The Verilator and gem5 + Ramulator bars use the presaved times, and the DORA bar uses your newest result from A. [Presaved baselines](#presaved-baselines) lists the presaved times and the machine that measured them.

### C. Optional: run the Verilator baseline

> [!WARNING]
> The Verilator boot takes about five days, and Figure 10(b) does not need it because B uses the presaved time. Run it only to remeasure the Verilator baseline yourself.

#### C1. Build the simulator

```sh
make verilator
```

#### C2. Boot and measure

```sh
./scripts/run_verilator.sh
```

It boots the image from A2. The boot time is saved in `results/verilator-<run>/result.json`, next to the console output (`uart.log`) and the simulator log (`sim.log`).

#### C3. Plot with your Verilator time

```sh
./scripts/plot_boot_time.py --fast           # writes results/linux_boottime.pdf
./scripts/steps/compare.sh                   # prints the cycles, seconds and DORA's speedup
```

`--fast` uses your newest Verilator and DORA results. This example does not run gem5 + Ramulator, so that bar still uses its presaved time.

### D. Reproduce Table IV

After A1, run the following command with the project name printed by `make project`. This step reads the implementation checkpoint. It requires neither a programmed FPGA nor a Linux image.

```sh
make table4 linux-boot-time-u55c_0            # make table4 <project name>
```

The command prints the table and writes `results/linux-boot-time-u55c_0/table4.md` alongside the three Vivado utilization reports. It uses the post-route physical optimization checkpoint when available and records the checkpoint used in the table. A routed-only build uses the routed checkpoint.

The controller includes the CPU AXI adapter. The emulator includes the row buffers and bank handlers. The HBM PHY IPs are outside the paper’s emulator scope. [Vivado report script](hw/fpga/tcl/report_table4.tcl)

---

## Part 2: Details

Nothing below is needed to reproduce the figure. It explains how the example is organized and what you can change. Run the commands from `examples/linux-boot-time/`. They use `0000:15:00.0` as the card's PCI address; replace it with yours.

### Directory structure

```text
linux-boot-time/
├── Makefile                    make verilator, make project, make bitstream, make table4 and make clean
├── hw/
│   ├── rtl/                    Cycle counter for the timed interval, read by the host over PCIe
│   └── fpga/tcl/               Project, block design, bitstream and Table IV scripts
├── sim/verilator/              Verilator harness: the same BOOM system, memory controller and emulator
│                               as the FPGA design, with its C++ main and build script
├── sw/yocto/                   Yocto recipe for the Linux image that both platforms boot
├── scripts/
│   ├── remove_pcie.sh          Removes the U55C from PCIe
│   ├── program_fpga.sh         Selects and programs the U55C over JTAG
│   ├── rescan_pcie.sh          Rescans PCIe and checks for the DORA device
│   ├── run_all.sh              Runs both boots and draws the plot
│   ├── run_dora.sh             Runs the U55C boot only
│   ├── run_verilator.sh        Runs the Verilator boot only
│   ├── plot_boot_time.py       Draws Figure 10(b)
│   └── steps/                  Boot, counter readout and comparison helpers
├── build/                      Created by the build: the Linux image, the simulator, Vivado projects and the driver build
└── results/                    Created by each run: logs, results and plots
```

The CPU is the `Boom4CoreGPIO` instance from the [dora-chipyard-rtl](../common/dora-chipyard-rtl) submodule. The bitstream script and U55C memory-system scripts are shared with the other examples in [examples/common/u55c/](../common/u55c/), and the PCIe DMA driver is the [dora-qdma](../common/dora-qdma) submodule. The DORA RTL comes from [rtl/](../../rtl/).

### What is measured

- **System:** four-core BOOM with GPIO and 6 GiB of DRAM. Linux runs on one hart
- **Image:** `build/yocto/linux_boot_standalone_measure.bin` from A2 (OpenSBI 1.4, Linux 6.6.111 and an initramfs). [Image configuration](sw/yocto/README.md#image-configuration)
- **Timed interval:** from hart 0 leaving its boot ROM to userspace raising GPIO0. Loading the image and building the simulator are not timed

On the U55C, a counter on the FPGA counts clock cycles between the two events, and the script divides the count by the clock frequency that the card reports. In Verilator, the harness records host wall-clock time between the same two events.

### Presaved baselines

`--presaved-baselines` and `--fast` use these times from the paper's Figure 10(b) data. They were measured with an earlier build of the recipe that A2 uses. It had the same OpenSBI 1.4, Linux 6.6.111, kernel settings and boot steps, and differed only in the name printed in its boot messages. If you change the recipe, they no longer apply. The changed image keeps the same filename and the script cannot tell the two apart, so measure Verilator yourself (C) and plot with your own results.

| Platform | Boot time | Notes |
|---|---:|---|
| Verilator | 437,426.85 s (5.1 days) | 1,549,885,194 target cycles. This run used earlier controller RTL and watched hart 0's raw WFI signal. The current harness watches the packaged CPU's start pin |
| gem5 + Ramulator | 13,773.87 s (3.8 hours) | Not run by this example |

The Verilator baseline ran on this server:

| Part | Specification |
|---|---|
| CPU | One AMD EPYC 9124 (single socket): 16 cores and 32 threads, 3.0 GHz base and up to 3.7 GHz boost, 64 MiB L3 cache |
| Memory | 512 GB |
| OS | Ubuntu 22.04.5 LTS, Linux 5.15 |
| Simulator | Verilator 5.047 (development build `v5.046-70-g07ed6aef5`) |

### Run both platforms with one command

This is optional and takes about five days. `run_all.sh` runs C2, then A4, then plots both measurements:

```sh
./scripts/run_all.sh 0000:15:00.0            # run_all.sh <PCI address>
```

Build the Linux image and the simulator and program the card first, and keep the card programmed until the script finishes, about five days later. If a step fails, the script stops and keeps the measurements that finished. Each run creates `results/run-<time>-<random>/`:

| Path in the run folder | Contents |
|---|---|
| `linux_boottime.pdf` | Figure 10(b) with your two measurements. It has no gem5 + Ramulator bar |
| `verilator-*/` | Verilator `result.json`, `uart.log` and `sim.log` |
| `dora-*/` | U55C `result.json` |

### U55C boot options

`run_dora.sh` builds the PCIe DMA driver if needed, loads it with sudo and enables queue 0. It then loads the Linux image, starts hart 0 and waits up to 300 seconds for GPIO0. Set `TIMEOUT_MS` to change the limit. To boot a different image, add its path after the PCI address.

Programming puts hart 0 back in its boot ROM with GPIO0 low. That is why the card must be programmed again before every U55C measurement.

### Verilator options

| Variable | Default | Effect |
|---|---|---|
| `SIM_THREADS` | 4 | Simulation threads. Use the same value for `make verilator` and the run |
| `JOBS` | 0 (all CPU threads) | Parallel compile jobs for `make verilator` |
| `MAX_CYCLES` | 0 (no limit) | Stops after this many cycles. The logs are kept, but there is no timing result |

To boot a different image, pass its path to `run_verilator.sh`. After changing the RTL or the harness, run `make verilator` again. The Verilator boot needs no FPGA, so it can run on another computer. Copy its `results/verilator-<run>/` folder into `results/` on the FPGA host before C3.

### Plot options

`compare.sh` and `plot_boot_time.py` use the newest finished result of each platform whose image is named `linux_boot_standalone_measure.bin`. An image built from a changed recipe has the same name. To use specific runs, pass their folders:

```sh
./scripts/plot_boot_time.py --presaved-baselines results/dora-20261207T120000Z-k3x9q2ab  # <DORA run folder>
./scripts/plot_boot_time.py results/verilator-20261201T090000Z-r7m2pd results/dora-20261207T120000Z-k3x9q2ab  # <Verilator run folder> <DORA run folder>
```

| Option | Effect |
|---|---|
| `--presaved-baselines` | Uses the presaved times for both simulators, even if you measured them, with your DORA result (B) |
| `--fast` | Uses your result for each simulator you measured and the presaved time for the others (C3) |
| No option | Uses only your results. Needs a Verilator and a DORA result, and leaves out platforms you did not measure |
| `--image <filename>` | Selects runs by image filename (both commands). Not with `--presaved-baselines` or `--fast`, which apply only to `linux_boot_standalone_measure.bin` |
| `--csv` | Prints CSV instead of a table (`compare.sh`) |
| `--output <file>` | Writes the plot to another PDF or PNG file (`plot_boot_time.py`) |

### Change the image or the CPU

| Item | Details |
|---|---|
| Linux image | Change the recipe in `sw/yocto/meta-boot-time/`, then run A2 again. The run scripts boot the new image by default. The presaved baselines do not apply to a changed image, so measure Verilator too. [Image guide](sw/yocto/README.md) |
| CPU | Vivado uses the `Boom4CoreGPIO` IP, and Verilator compiles the same RTL. [Rebuild the CPU](../common/dora-chipyard-rtl/instances/boom-4core-gpio/reproduce/README.md) |
| Memory controller | The R1W1 settings of the RISC-V Integration example: one read address slot, one write address slot and 8 tickets per stream in each direction per subchannel, with 16 tracked writes per stream at the channel. [Controller settings](../riscv-integration/README.md#memory-controller-configuration) |

### Build options and cleanup

While `make bitstream` runs, `make bitstream-early linux-boot-time-u55c_0` in a second terminal writes `build/<project>/design_1_wrapper_routed.bit` as soon as routing finishes. It stops any post-route optimization still running, so the original build may report a cancellation. Check the routed timing report before using it.

`make clean` deletes `build/` and `results/`, including bitstreams, the Linux image and measurements, and the Yocto workspace if it is under `build/`.

### License of the Verilator harness

The Verilator harness is adapted from code released under the MIT License.

<details>
<summary>Original notice</summary>

```text
MIT License

Copyright (c) 2025 AIS-SNU

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

</details>
