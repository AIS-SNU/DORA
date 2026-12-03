# RISC-V Integration

This example connects a [Chipyard](https://github.com/ucb-bar/chipyard) RISC-V CPU, either a single-core Rocket or a four-core BOOM, to the DORA memory controller and emulator on the AMD Alveo U55C, then boots Linux on it. The CPU's main memory is the emulated LPDDR6, and the root filesystem is held in host memory over PCIe.

This guide has two parts:

- **[Part 1: Instructions](#part-1-instructions)** has every step needed to boot Linux and run a program. Start here.
- **[Part 2: Details](#part-2-details)** explains the files, the options and the hardware. You do not need it to run the example.

## Part 1: Instructions

### Requirements

| Computer | What it needs | Setup guide |
|---|---|---|
| Build machine | AMD Vivado 2023.2 and the U55C board files | [FPGA build](../../docs/setup.md#fpga-build) |
| Linux build host | The Yocto host packages, a regular (non-root) user and local disk space | [Linux images](../../docs/setup.md#linux-images-and-cpu-models) |
| FPGA host (the computer with the U55C) | Vivado 2023.2 with its USB cable drivers, the host packages, GNU Screen, a translated IOMMU group and 32 GiB of free RAM | [FPGA host](../../docs/setup.md#fpga-host) |

All three can be the same computer.

### 1. Build the bitstream

On the build machine, from the DORA repository root:

```sh
git submodule update --init -- examples/common/dora-chipyard-rtl examples/common/dora-qdma
cd examples/riscv-integration
```

Then build the bitstream for the CPU you want.

**Single-core Rocket**

```sh
make project rocket                          # prints the project name: rocket-1core-linux-u55c_0
make bitstream rocket-1core-linux-u55c_0     # make bitstream <project name>
```

**Four-core BOOM**

```sh
make project boom                            # prints the project name: boom-4core-linux-u55c_0
make bitstream boom-4core-linux-u55c_0       # make bitstream <project name>
```

If `make project` prints a different name, use that name instead. Steps 2 to 5 are the same for both CPUs, except for the project name in step 3.

### 2. Build the Linux image

On the Linux build host, from `examples/riscv-integration/`:

```sh
./sw/yocto/yocto.sh build
```

This writes `build/yocto/rocket-linux.elf` (OpenSBI and the Linux kernel) and `build/yocto/rootfs.ext4` (the root filesystem). Despite its name, the ELF boots on both CPUs. If the FPGA host is a different computer, copy both files to `examples/riscv-integration/build/yocto/` in its checkout.

### 3. Program the FPGA

On the FPGA host, load [Vivado](../../docs/setup.md#fpga-build). Run these three steps from `examples/riscv-integration/`.

#### 3.1 Remove the U55C from PCIe

Find your card's PCI address and use its function zero address for both removal and rescan. A card already running DORA appears as `10ee:903f`.

```sh
lspci -Dnn -d 10ee:                       # lists Xilinx devices and their PCI addresses
./scripts/remove_pcie.sh 0000:15:00.0     # remove_pcie.sh <PCI address of your U55C>
```

#### 3.2 Program the same U55C over JTAG

This example uses the Rocket bitstream. For BOOM, replace both occurrences of `rocket-1core-linux-u55c_0` in the path with your BOOM project name from step 1.

```sh
./scripts/program_fpga.sh build/rocket-1core-linux-u55c_0/rocket-1core-linux-u55c_0.runs/impl_1/design_1_wrapper.bit  # program_fpga.sh <bitstream path>
```

Choose the Vivado index for the USB cable connected to the card you removed. The menu lists only U55C boards and waits for your selection.

#### 3.3 Rescan PCIe

```sh
./scripts/rescan_pcie.sh 0000:15:00.0     # rescan_pcie.sh <same PCI address used for removal>
```

Continue to step 4 when the script prints `Ready:` with your card's PCI address and `10ee:903f`. If the rescan fails, reprogram the same U55C with the bitstream, then reboot the FPGA host server.

### 4. Boot Linux

On the FPGA host, open two terminals in `examples/riscv-integration/`.

**Terminal 1** opens the RISC-V console. Use the USB console port for the U55C you programmed.

```sh
./scripts/open_console.sh /dev/ttyUSB6       # open_console.sh <console port>
```

**Terminal 2** boots Linux. Pass the PCI address from step 3:

```sh
./scripts/boot_linux.sh 0000:15:00.0         # boot_linux.sh <PCI address>
```

The script may ask for your sudo password to load the PCIe driver. OpenSBI and Linux then print to terminal 1.

### 5. Run hello-world

Terminal 1 is now the console of Linux running on the RISC-V CPU in the FPGA. At the `login:` prompt, enter `root`. Then run these commands in that Linux, not on the host:

```sh
cd ~/hello-world
make clean
make
./hello-world                                # prints: Hello, world!
```

To quit the console, press `Ctrl-a`, then `k`, then `y`. To boot again, follow [Boot again](#boot-again).

---

## Part 2: Details

Nothing below is needed to boot Linux. It explains how the example is organized and what you can change. Commands use `0000:15:00.0` as the card's PCI address; replace it with yours.

### Directory structure

```text
riscv-integration/
├── Makefile                    make project, make bitstream and make clean
├── hw/
│   └── fpga/
│       ├── tcl/                Project, block design and bitstream scripts
│       ├── rtl/                MMIO address translator and HBM reset modules
│       ├── constraint/         U55C pin and timing constraints
│       └── interfaces/         LPDDR6 PHY interface definition for Vivado
├── scripts/
│   ├── remove_pcie.sh          Removes the card's PCIe functions
│   ├── program_fpga.sh         Selects and programs a U55C over JTAG
│   ├── rescan_pcie.sh          Rescans the bridge and checks for the DORA PCIe device
│   ├── open_console.sh         Opens the serial console in GNU Screen
│   ├── boot_linux.sh           Loads the filesystem and kernel, then starts the CPU
│   └── steps/                  The individual steps that boot_linux.sh runs
├── sw/
│   ├── load_linux_elf.py       Writes the kernel ELF into DORA memory over PCIe
│   └── yocto/                  Linux image recipe: yocto.sh and the meta-dora layer
└── build/                      Created by the build: Vivado projects, the driver build and the Linux images
```

The Rocket and BOOM Vivado IPs come from the [dora-chipyard-rtl](../common/dora-chipyard-rtl) submodule. The constraints, interface definition, reset modules and bitstream script are shared with the other examples and link to [examples/common/u55c/](../common/u55c/). The PCIe DMA driver is the [dora-qdma](../common/dora-qdma) submodule. The DORA RTL comes from [rtl/](../../rtl/).

### Boot again

Each boot needs a freshly programmed card. Each boot also starts from a fresh copy of `rootfs.ext4`, so changes made in the guest are not kept.

1. Shut down Linux in the guest and wait for filesystem activity to stop.
2. Repeat [step 3](#3-program-the-fpga) to remove the card, program it and rescan PCIe.
3. Reopen the console and run `./scripts/boot_linux.sh 0000:15:00.0` again.

The root filesystem lives in host memory that both the host and the RISC-V Linux can use, but only one of them at a time. `boot_linux.sh` copies `rootfs.ext4` into that memory while the host owns it, then hands it to the FPGA, which keeps it after Linux shuts down. Removing the card from PCIe in step 2 releases that memory. If you program the card another way, such as in Vivado Hardware Manager, give the memory back to the host first:

```sh
sudo ../common/dora-qdma/QDMA/linux-kernel/scripts/fs_owner.sh 0000:15:00.0 host  # fs_owner.sh <PCI address> host; prints: host
```

Without `host`, the script only prints the current owner: `fpga`, `host`, or `none` if no filesystem memory is allocated.

### Programming options

| Command | Effect |
|---|---|
| `./scripts/remove_pcie.sh --check 0000:15:00.0` | Show the PCIe functions and their upstream bridge before removal |
| `./scripts/program_fpga.sh --list` | Lists the U55C boards by Vivado index and JTAG target |
| `./scripts/program_fpga.sh --check` | Check the selected FPGA without programming. Append the bitstream path from step 3.2 to check its header too |

The three programming scripts are shared by all U55C examples. The JTAG menu keeps Vivado's cable indexes, so there can be gaps. Enter `q` to cancel. Set `VIVADO` to use another Vivado executable. [Shared scripts](../common/scripts/)

### What the boot script does

`boot_linux.sh` builds the PCIe DMA driver if needed, loads it with sudo and enables queue 0 on the card. It then copies the root filesystem into host memory and hands that memory to the FPGA, copies the kernel into DORA memory, checks both copies and wakes hart 0.

To run these steps one at a time:

```sh
./scripts/steps/dora_qdma.sh build
sudo ./scripts/steps/setup_qdma.sh 0000:15:00.0 32                            # setup_qdma.sh <PCI address> <filesystem GiB>
sudo ./scripts/steps/load_fs.sh 0000:15:00.0 build/yocto/rootfs.ext4          # load_fs.sh <PCI address> <filesystem image>
sudo ./scripts/steps/load_linux.sh 0000:15:00.0 build/yocto/rocket-linux.elf  # load_linux.sh <PCI address> <Linux ELF>
```

### Boot options

```text
./scripts/boot_linux.sh <PCI address> [filesystem GiB] [ext4 image] [ELF]
```

| Argument | Default |
|---|---|
| PCI address | Required. The full PF0 address or the bus number |
| Filesystem memory | 32 GiB. Allowed range: 8–128 |
| ext4 image | `build/yocto/rootfs.ext4` |
| ELF | `build/yocto/rocket-linux.elf` |

The supplied kernel uses only the first 8 GiB of the filesystem memory, so the ext4 image must fit in 8 GiB. For example, to boot other images with 8 GiB:

```sh
./scripts/boot_linux.sh 0000:15:00.0 8 /path/to/rootfs.ext4 /path/to/rocket-linux.elf  # boot_linux.sh <PCI address> <filesystem GiB> <filesystem image> <Linux ELF>
```

`open_console.sh` opens `/dev/ttyUSB6` at 115200 baud by default. Pass another serial port as an argument to override it.

### Linux image

The [image recipe guide](sw/yocto/README.md) explains the Yocto build, where its workspace goes and its options, and lists the [image configuration](sw/yocto/README.md#image-configuration). The guest includes GCC, Make, the C headers and the `hello-world` example, so you can edit `~/hello-world/hello-world.c` and rebuild it in the guest.

### Build options

Pass these variables to `make`, for example `make bitstream rocket-1core-linux-u55c_0 BITSTREAM_MODE=loose`.

| Variable | Default | Effect |
|---|---|---|
| `BITSTREAM_MODE` | `tight` | `tight` runs every implementation step, including post-route physical optimization. `loose` stops after routing |
| `VIVADO_JOBS` | 32 | Parallel Vivado jobs |
| `VIVADO` | `vivado` | Vivado executable |
| `XILINX_LOCAL_USER_DATA` | `no` | Set to `yes` to use a Tcl app installed in your user Tcl Store |

`make project rocket` or `make project boom` creates another project each time, with the lowest unused number.

While `make bitstream` runs, `make bitstream-early rocket-1core-linux-u55c_0` in a second terminal writes `build/<project>/design_1_wrapper_routed.bit` as soon as routing finishes. It stops any post-route optimization still running, so the original build may report a cancellation. Check the routed timing report before programming it as in [step 3.2](#32-program-the-same-u55c-over-jtag): `./scripts/program_fpga.sh build/rocket-1core-linux-u55c_0/design_1_wrapper_routed.bit`.

The build scripts are [create_project.tcl](hw/fpga/tcl/create_project.tcl), [block_design.tcl](hw/fpga/tcl/block_design.tcl) and [generate_bitstream.tcl](hw/fpga/tcl/generate_bitstream.tcl).

### Cleanup

| Task | Command |
|---|---|
| Delete one project | `make clean rocket-1core-linux-u55c_0` |
| Delete the PCIe DMA driver build | `./scripts/steps/dora_qdma.sh clean` |
| Delete everything in `build/` | `make clean`. This removes all projects, bitstreams, the driver build and the Linux images, and the Yocto workspace if it is under `build/` |

### Memory controller configuration

Rocket and BOOM use the same settings on `memory_controller/mem_ctrl_ch_top_wrapper_0`. The channel splits each 64-byte CPU request into two 32-byte subchannel accesses. Each address slot holds the address and stream ID of one of those accesses.

| Wrapper parameter | Rocket and BOOM | Shared RTL default | What it controls |
| --- | ---: | ---: | --- |
| `READ_DEPTH` | 1 | 16 | Read address slots per subchannel |
| `WRITE_DEPTH` | 1 | 64 | Write address slots per subchannel |
| `TICKET_NUM` | 8 | 16 | Outstanding read tickets and write tickets per stream in each subchannel, counted separately |
| `STREAM_WR_FIFO_DEPTH` | 16 | 32 | Outstanding 64-byte writes tracked per stream at the channel |

To change them, edit these lines in [block_design.tcl](hw/fpga/tcl/block_design.tcl):

```tcl
set tickets_per_stream 8                     ;# tickets per stream
set_property -dict [list CONFIG.READ_DEPTH 1 CONFIG.WRITE_DEPTH 1 CONFIG.TICKET_NUM $tickets_per_stream CONFIG.STREAM_WR_FIFO_DEPTH [expr {2 * $tickets_per_stream}]] [get_bd_cells memory_controller/mem_ctrl_ch_top_wrapper_0]  ;# READ_DEPTH <read slots> WRITE_DEPTH <write slots>
```

`READ_DEPTH` and `WRITE_DEPTH` set the address slots. `tickets_per_stream` sets `TICKET_NUM`, and `STREAM_WR_FIFO_DEPTH` is twice that. Both subchannels inherit the settings. Then create a new project with `make project rocket` or `make project boom` and build its bitstream. Existing projects keep the settings saved in their block designs. [Shared defaults](../../rtl/include/mem_ctrl_h.vh) · [Subchannel parameter wiring](../../rtl/memory_controller/src/mem_ctrl_subch_top.sv)

When both depths are 1 (R1W1), the address translator alternates read and write priority each clock unless the selected command is stalled. If only one slot is occupied, it selects that request. Either slot can accept a replacement on the same clock its command is accepted. All other depth combinations use the threshold-based scheduler. [Address translator](../../rtl/memory_controller/src/addr_translator.sv)

### Block design

The CPU and controller run at 100 MHz and the HBM PHYs at 400 MHz. The CPU instance (`rocket_0` or `boom_0`) connects its `axi4_mem` port to `memory_controller`, which connects to `emulator` through one `LPDDR6_PHY` interface. Inside `emulator`, `emulator_ch_top_0` connects each PHY subchannel directly to its own `emulator_top` instance (`u_subch0` or `u_subch1`). The CPU's MMIO and host-access AXI ports connect to `peripherals`.

| Vivado hierarchy | Contents |
| --- | --- |
| `memory_controller` | The 64-byte CPU AXI adapter and channel memory controller. Each subchannel has one read address slot, one write address slot, and eight tickets per stream in each direction |
| `emulator` | The channel frontend `emulator_ch_top_0`, 32 dual-port row buffers, and `backend` |
| `emulator/backend` | 16 bank tile handlers, 32 AXI Stream clock converters, both HBM PHY IPs, and their reset logic |
| `peripherals` | PCIe QDMA, AXI SmartConnects, the MMIO address translator, and board clock and reset logic |

Each row buffer is named `subchN_bgX_baY_row_buffer`. For example, `emulator/subch0_bg2_ba3_row_buffer` connects port B to `SUBCH0_BG2_BA3_BRAM_low` on `emulator_ch_top_0`, and port A to `PC1_BRAM` on `backend/bank_tile_handler_subch0_ch5`.

The project loads the [LPDDR6 PHY interface definition](hw/fpga/interfaces/lpddr6_phy/) from the repository when it is created.

### Address map

| Path | Address mapping |
| --- | --- |
| CPU `axi4_mem` → `axi_cpu_64B` → DORA memory controller and emulator → HBM | CPU physical `0x80000000`–`0x27FFFFFFF` maps to `0x0`–`0x1FFFFFFFF` on the 33-bit DRAM port |
| QDMA → CPU `axi4_fbus` | Host loads and reads use CPU physical addresses |
| CPU `axi4_mmio` → offset translator → QDMA host bridge | CPU physical `0x280000000`–`0x227FFFFFFF` passes to the programmable host bridge |
