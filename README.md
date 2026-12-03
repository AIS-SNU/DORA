# DORA

**DORA** (**D**RAM **O**n **R**econfigurable **A**rchitecture) is an FPGA-based DRAM emulator for end-to-end memory system research. It implements a configurable DRAM device and its memory controller in RTL and connects them to RISC-V cores from [Chipyard](https://github.com/ucb-bar/chipyard) that run Linux. Changes to the memory organization, the DRAM command set or the controller policy can then be measured with real software running on the complete hardware and software stack.

This repository contains the RTL, a standalone simulation testbench and the FPGA examples for the HPCA 2027 manuscript *DORA: An FPGA-based DRAM Emulator for End-to-End Memory System Exploration*.

**Currently supported**

- **Memory:** LPDDR6, one channel with two subchannels
- **FPGA board:** AMD Alveo U55C
- **Host CPU:** Chipyard Rocket and BOOM RISC-V cores
- **Other DRAM standards and FPGA boards:** to be updated

## DORA concept

DORA builds the memory itself on the FPGA. The DRAM device and its memory controller are RTL modules that the user configures, while the host CPU, operating system and applications run on the same FPGA.

<p align="center"><img src="docs/figures/dora_concept.svg" width="560" alt="DORA concept diagram"></p>
<p align="center"><em>DORA concept (Figure 2 of the paper)</em></p>

## How DORA works

Each part of the emulated DRAM maps onto an FPGA resource:

| Emulated LPDDR6 | FPGA implementation |
|---|---|
| Bank cell array | One HBM pseudo-channel per bank |
| Row buffer (open row) | One 2 KiB on-chip BRAM per bank |
| ACT / PRE | Copy the row from HBM into BRAM / write it back |
| RD / WR | Access the BRAM row buffer |
| LPDDR6 clock | FPGA clock: one FPGA cycle is one LPDDR6 cycle |

A custom HBM controller drives the HBM PHY directly and schedules refresh around row transfers, so every emulated command finishes within its DRAM timing.

**Advantages**

- **Configurable:** the memory organization, DRAM command set and memory controller are ordinary RTL modules, so changing the memory is as simple as changing any RTL design.
- **Faithful:** DORA exposes a cycle-level LPDDR6 command interface, and its command traces were checked with an industry-grade LPDDR6 compliance checker at a memory vendor (SK hynix).
- **Fast:** the whole system runs directly on the FPGA clock, fast enough to boot Linux and run real applications.
- **End-to-end:** a RISC-V CPU runs Linux and unmodified applications on the emulated memory, so a memory change can be evaluated across the whole hardware and software stack.

## Repository structure

```text
DORA/
├── rtl/                          DORA RTL, shared by the simulation and every FPGA example
│   ├── memory_controller/        LPDDR6 memory controller
│   │   ├── src/                  Memory controller modules
│   │   └── wrapper/              Wrappers for Vivado block designs
│   ├── emulator/                 LPDDR6 memory emulator
│   │   ├── frontend/             Emulated DRAM device modules
│   │   └── backend/              Emulator-optimized HBM controller
│   ├── interfaces/               SystemVerilog interfaces between the modules
│   └── include/                  Timing parameters and controller defaults
├── sim/
│   └── axi_cpu_64B_e2e_no_host/  Standalone testbench: AXI traffic → memory controller → emulator
├── examples/
│   ├── riscv-integration/        RISC-V Integration: Linux on Chipyard CPUs on the U55C
│   ├── mess-test/                Bandwidth-Latency Curve (MESS) on the U55C (Figure 10(a))
│   ├── linux-boot-time/          Linux boot time (Figure 10(b)) and U55C utilization (Table IV)
│   └── common/                   Files shared by the FPGA examples
│       ├── u55c/                 Shared U55C hardware files
│       ├── scripts/              PCIe DMA driver build, PCIe removal, JTAG programming and PCIe rescan
│       ├── dora-chipyard-rtl/    Submodule: Chipyard CPUs packaged as Vivado IP
│       └── dora-qdma/            Submodule: PCIe DMA driver, based on AMD's QDMA drivers
└── docs/
    ├── setup.md                  Tool installation
    ├── configuration.md          Emulated LPDDR6 and memory controller configuration
    └── figures/                  Figures used in this README
```

The two folders marked as submodules are separate Git repositories. RISC-V Integration and Linux Boot Time use both, and the Bandwidth-Latency Curve uses only `dora-qdma`. Each example fetches what it needs in its first step.

## Emulated LPDDR6 configuration

- **Device:** LPDDR6-10667, 8 GiB
- **Organization:** 1 channel, 2 subchannels, 16 banks per subchannel (4 bank groups × 4 banks)
- **Emulation:** the 100 MHz FPGA clock stands in for the LPDDR6 clock, and each bank uses its own U55C HBM pseudo-channel

The [configuration guide](docs/configuration.md) lists the timing parameters, address mapping and memory controller settings.

## Getting started

The [setup guide](docs/setup.md) explains how to install the tools on Ubuntu 22.04. Each example needs only some of these parts:

- [**RTL simulation**](docs/setup.md#rtl-simulation): Verilator 5 and a C++ compiler
- [**FPGA build**](docs/setup.md#fpga-build): AMD Vivado 2023.2 and the U55C board files
- [**FPGA host**](docs/setup.md#fpga-host): packages for the PCIe DMA driver on the computer with the card
- [**Linux images and CPU models**](docs/setup.md#linux-images-and-cpu-models): Yocto for the Linux images, and Chipyard to rebuild the CPUs

### Run the examples

| Example | What it does | Runs on | Setup needed |
|---|---|---|---|
| [RISC-V Integration](examples/riscv-integration/README.md) | Boots Linux on a single-core Rocket or four-core BOOM CPU that uses DORA as its memory | U55C | FPGA build, FPGA host, Linux images |
| [Bandwidth-Latency Curve (MESS)](examples/mess-test/README.md) | Measures LPDDR6 bandwidth and read latency under load (Figure 10(a)) | U55C | FPGA build, FPGA host |
| [Linux Boot Time](examples/linux-boot-time/README.md) | Measures Linux boot time on a four-core BOOM system (Figure 10(b)) and reports [U55C utilization (Table IV)](examples/linux-boot-time/README.md#d-reproduce-table-iv) | U55C or Verilator for boot, Vivado for Table IV | FPGA build for Table IV. FPGA host, Linux images and plotting for the U55C boot figure |

To program the U55C, remove it from PCIe, load the example's bitstream over JTAG, then rescan PCIe. [RISC-V Integration steps](examples/riscv-integration/README.md#3-program-the-fpga) · [MESS steps](examples/mess-test/README.md#2-program-the-u55c) · [Linux Boot Time steps](examples/linux-boot-time/README.md#a3-program-the-u55c)

### Run the RTL in simulation

This test runs without an FPGA. It sends 64-byte AXI reads and writes through the memory controller and emulator and checks every read. It needs only the [RTL simulation](docs/setup.md#rtl-simulation) setup.

```sh
git clone https://github.com/AIS-SNU/DORA.git
cd DORA
./sim/axi_cpu_64B_e2e_no_host/sim build
OPS=200 ./sim/axi_cpu_64B_e2e_no_host/sim run  # OPS=<number of requests>
```

The run should end with:

```text
E2E PASS reads=100 writes=100 setup_writes=32 checked=100 seed=1
```

The [testbench guide](sim/axi_cpu_64B_e2e_no_host/README.md) explains the workload options and how to record waveforms.

## To be updated

- Other DRAM standards and FPGA boards
- Multi-FPGA support
- Processing-in-memory (PIM) support

## License

DORA is licensed under the [GNU Affero General Public License v3.0 only](LICENSE) (`AGPL-3.0-only`).

## Acknowledgments

- OpenAI Codex was used to help develop this repository.
