# Linux Boot Time Image

This recipe builds the Linux image that the [Linux Boot Time example](../../README.md) boots on DORA and in Verilator. Building it is step [A2](../../README.md#a2-build-the-linux-image) of the instructions.

The image contains OpenSBI 1.4 and Linux 6.6.111 with an initramfs, and Linux runs on one hart. Its first process prints `DORA RocketStandalone initramfs Linux` and raises GPIO0, which ends the measurement. The recipe is the local `meta-boot-time` Yocto layer.

## Requirements

- A Linux build host and a regular (non-root) user
- The [Yocto 5.0.15 host packages](https://docs.yoctoproject.org/5.0.15/ref-manual/system-requirements.html#required-packages-for-the-build-host)
- Local disk for the Yocto workspace (see [Workspace](#workspace)) and paths without spaces

## Build

This is the same command as for the [RISC-V Integration image](../../../riscv-integration/sw/yocto/README.md). From the DORA repository root:

```sh
cd examples/linux-boot-time
./sw/yocto/yocto.sh build
```

The script downloads the pinned Poky and `meta-riscv` revisions, adds the local `meta-boot-time` layer, builds the image and copies it to `examples/linux-boot-time/build/yocto/linux_boot_standalone_measure.bin`. Run the same command again to rebuild; later runs reuse the downloads.

`run_dora.sh`, `run_verilator.sh` and `run_all.sh` boot this file by default. Next, [program the U55C](../../README.md#a3-program-the-u55c).

## Image configuration

Paths are under `sw/yocto/meta-boot-time/`, except `yocto.sh`.

| Item | Setting | Set in |
|---|---|---|
| Yocto | Poky 5.0.15 (Scarthgap) with `meta-riscv`, machine `qemuriscv64` | `yocto.sh`, `conf/measurement.inc` |
| Firmware | OpenSBI 1.4, with the kernel as its payload | `conf/measurement.inc` |
| Kernel | Linux 6.6.111 (`linux-yocto`), built for one CPU and without modules | `appends/` |
| Kernel command line | `console=ttySIF0,115200 earlycon=sbi loglevel=8 ignore_loglevel rdinit=/init`, built into the kernel | `appends/` |
| Console | SiFive UART `ttySIF0` at 115200 baud | `conf/measurement.inc`, `appends/` |
| Disabled in the kernel | Networking, PCI, virtio, USB, storage drivers, security modules, tracing and optional RISC-V extensions such as V, to shorten the boot | `appends/` |
| Root filesystem | A gzip initramfs built into the kernel, with BusyBox and a small `/init` script. There is no external root filesystem | `recipes-core/images/dora-initramfs-image.bb` |
| Boot sequence | `/init` mounts `/proc`, `/sys` and `/dev` and prints the banner. Then `dora-gpio-done` sets GPIO0 at `0x10010000` through `/dev/mem`, which ends the measurement, and a shell starts on the console | `dora-initramfs-image.bb`, `recipes-support/dora-gpio-done/` |
| Memory | 6 GiB, from the CPU's device tree | [boom-4core-gpio](../../../common/dora-chipyard-rtl/instances/boom-4core-gpio/reproduce/README.md) |

## Workspace

Yocto keeps its downloads, caches and build tree in a workspace that must be on a local disk. The script prints the workspace path when it starts.

| Checkout location | Default workspace |
|---|---|
| Local disk | `examples/linux-boot-time/build/yocto/work/` |
| NFS | `/var/tmp/dora-yocto-<user ID>-<hash>/` |

Set `YOCTO_WORK_DIR` to use another local folder. The finished image is always copied to `examples/linux-boot-time/build/yocto/`.

## Options

Run these from `examples/linux-boot-time/`.

| Command | Effect |
|---|---|
| `JOBS=16 ./sw/yocto/yocto.sh build` | Sets BitBake and make parallelism (default 8) |
| `YOCTO_WORK_DIR=/path/to/local/work ./sw/yocto/yocto.sh build` | Uses another workspace |
| `./sw/yocto/yocto.sh setup` | Downloads and parses the recipes without building |
| `./sw/yocto/yocto.sh build /path/to/poky /path/to/meta-riscv` | Uses your own checkouts, which must be at Poky `353491479086e8d3f209d5cce0019a29e143b064` and meta-riscv `76727db91108f53afc8a5b72651167c4446b5fcb` |

## Change the image

After changing the recipe, build again. The run scripts boot the new image by default.

The presaved baselines do not apply to a changed image, so also measure Verilator ([step C](../../README.md#c-optional-run-the-verilator-baseline)) and plot with your own results. Results from before and after the change share the image filename, so [pass the run folders explicitly](../../README.md#plot-options) when you plot.
