# DORA Setup

These instructions use Ubuntu 22.04 and Bash. Install only what your example needs. The build machine and the FPGA host can be the same computer or different ones.

| Example | Sections to follow |
|---|---|
| RTL simulation | [RTL simulation](#rtl-simulation) |
| RISC-V Integration | [FPGA build](#fpga-build), [FPGA host](#fpga-host) and [Linux images](#linux-images-and-cpu-models) |
| Bandwidth-Latency Curve (MESS) | [FPGA build](#fpga-build), [FPGA host](#fpga-host) and [Plotting](#plotting) |
| Linux Boot Time | [FPGA build](#fpga-build), [FPGA host](#fpga-host), [Linux images](#linux-images-and-cpu-models) and [Plotting](#plotting). Add [RTL simulation](#rtl-simulation) to remeasure the Verilator baseline |
| Changing the Linux images or CPU RTL | [Linux images and CPU models](#linux-images-and-cpu-models) |

## RTL simulation

Install a Verilator 5 build on your `PATH` ([Verilator installation](https://verilator.org/guide/latest/install.html)) and these packages. DORA was tested with Verilator 5.047 (devel) and GCC 11.4.

```sh
sudo apt install git build-essential zlib1g-dev util-linux
verilator --version     # should report Verilator 5
g++ --version
```

To check the installation, run the [RTL simulation test](../README.md#run-the-rtl-in-simulation).

To use Vivado XSim instead, load the Vivado environment as described in [FPGA build](#fpga-build), then use the [XSim commands](../sim/axi_cpu_64B_e2e_no_host/README.md#commands).

## FPGA build

- **FPGA design tool:** AMD Vivado 2023.2. [Vivado 2023.2 download](https://www.amd.com/en/support/downloads/adaptive-socs-and-fpgas/development-tools/2023-2.html)
- **Target board:** AMD Alveo U55C. The projects select device `xcu55c-fsvh2892-2L-e` and board definition `xilinx.com:au55c:part0:1.0`. If the U55C is missing from Vivado's board list, install the board files. [U55C board files](https://www.amd.com/en/support/downloads/alveo-downloads.html/accelerators/alveo/u55c.html) · [AMD board installation guide](https://docs.amd.com/r/en-US/ug1469-alveo-u55c/Vivado-Board-Support-and-XDC-Files-Installation)
- **Vivado IP:** QDMA 5.0 (PCIe DMA) and HBM 1.0, both included with Vivado

Load Vivado in each shell that runs `make`. Replace the path with your installation.

```sh
source /path/to/Vivado/2023.2/settings64.sh  # source <Vivado 2023.2 install folder>/settings64.sh
vivado -version
```

The RISC-V Integration and Linux Boot Time projects also need the CPU RTL from the `examples/common/dora-chipyard-rtl` submodule. Vivado and Verilator both use it. Each example's first step fetches it. [RISC-V build steps](../examples/riscv-integration/README.md#1-build-the-bitstream) · [Linux Boot Time build steps](../examples/linux-boot-time/README.md#a1-build-the-bitstream)

## FPGA host

The FPGA host is the Linux computer with the programmed card. On the board, the RISC-V Integration, Bandwidth-Latency Curve and Linux Boot Time examples use the PCIe DMA driver in `examples/common/dora-qdma/`. Each run script builds the kernel module and `dma-ctl` when needed, then uses sudo to load the driver and enable queue 0 on the card. The host therefore needs a C toolchain, the headers for its running kernel and sudo access.

```sh
sudo apt install git build-essential "linux-headers-$(uname -r)" libaio-dev kmod pciutils util-linux python3
lspci -Dnn -d 10ee:903f                      # prints the card's PCI address, such as 0000:15:00.0
```

The run scripts take the card's PCI address: either the full PF0 address from the first column of `lspci` (for example `0000:15:00.0`) or just its bus number (`15`).

All three examples use Vivado 2023.2 on the FPGA host for JTAG programming. Load Vivado as in [FPGA build](#fpga-build) and install its USB cable drivers once:

```sh
sudo /path/to/Vivado/2023.2/data/xicom/cable_drivers/lin64/install_script/install_drivers/install_drivers  # use your Vivado installation path
```

### Extra requirements for the RISC-V Linux boot

- GNU Screen for the serial console: `sudo apt install screen`
- A translated IOMMU group for the card. `cat /sys/bus/pci/devices/<PF0 address>/iommu_group/type` must print `DMA` or `DMA-FQ`
- 32 GiB of free host RAM for the default filesystem memory (at least 8 GiB with a smaller setting)

[RISC-V programming and boot steps](../examples/riscv-integration/README.md#3-program-the-fpga)

## Plotting

The Bandwidth-Latency Curve and boot-time plots need Python 3 with a recent Matplotlib from pip. Ubuntu 22.04's own Matplotlib package is too old.

```sh
sudo apt install python3-pip
python3 -m pip install --upgrade matplotlib
```

## Linux images and CPU models

Build each example's Linux image once before booting it. The CPU RTL is included, so rebuild it only if you change it.

| Task | Tools and instructions |
|---|---|
| Build the RISC-V Linux image and ext4 filesystem | The recipe pins Yocto 5.0.15 (Scarthgap). It needs the Yocto host packages and a local build directory. [Yocto host packages](https://docs.yoctoproject.org/5.0.15/ref-manual/system-requirements.html#required-packages-for-the-build-host) · [RISC-V image recipe](../examples/riscv-integration/sw/yocto/README.md) |
| Build the Linux Boot Time image | Same Yocto setup and the same `./sw/yocto/yocto.sh build` command as the RISC-V image, with its own recipe for the kernel and initramfs. [Boot-time image recipe](../examples/linux-boot-time/sw/yocto/README.md) |
| Rebuild the boot-time BOOM IP | The archived FIRRTL flow uses firtool 1.75.0, gzip and Python 3. The instance also provides a pinned Chipyard source build. [CPU rebuild recipe](../examples/common/dora-chipyard-rtl/instances/boom-4core-gpio/reproduce/README.md) · [firtool 1.75.0](https://github.com/llvm/circt/releases/tag/firtool-1.75.0) |
