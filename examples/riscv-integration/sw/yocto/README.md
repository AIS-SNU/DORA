# RISC-V Linux Image

This recipe builds the two files that the [RISC-V Integration example](../../README.md) boots on Rocket or BOOM: an ELF with OpenSBI and Linux, and an ext4 root filesystem. It uses Poky 5.0.15 (Scarthgap) for 64-bit RISC-V with systemd. The guest includes GCC, Make, the C headers and a hello-world example.

## Requirements

- A Linux build host and a regular (non-root) user
- The [Yocto 5.0.15 host packages](https://docs.yoctoproject.org/5.0.15/ref-manual/system-requirements.html#required-packages-for-the-build-host)
- Local disk for the Yocto workspace (see [Workspace](#workspace)) and paths without spaces

## Build

From the DORA repository root:

```sh
cd examples/riscv-integration
./sw/yocto/yocto.sh build
```

The script downloads the pinned Poky revision, adds the local `meta-dora` layer, builds the image and copies the results to `examples/riscv-integration/build/yocto/`:

| File | Contents |
|---|---|
| `rocket-linux.elf` | OpenSBI at `0x80000000` with the Linux kernel at `0x80200000` |
| `rootfs.ext4` | Root filesystem. The kernel mounts it as `/dev/mtdblock0` through an 8 GiB PHRAM window at `0x280000000` |

Next, [program the FPGA](../../README.md#3-program-the-fpga), [boot Linux](../../README.md#4-boot-linux) and [run hello-world](../../README.md#5-run-hello-world).

## Image configuration

Paths are under `sw/yocto/meta-dora/`, except `yocto.sh`.

| Item | Setting | Set in |
|---|---|---|
| Yocto | Poky 5.0.15 (Scarthgap), machine `qemuriscv64`, with systemd as the init system | `yocto.sh`, `conf/dora.inc` |
| Firmware | OpenSBI 1.4, with the kernel as its payload | `conf/dora.inc` |
| Kernel | Linux 6.6.111 (`linux-yocto`) with the SiFive UART, MTD PHRAM and ext4 added | `recipes-kernel/linux/` |
| Kernel command line | `console=ttySIF0,115200 earlycon=sbi phram.phram=my_disk,0x280000000,8Gi root=/dev/mtdblock0 rootfstype=ext4 rootwait`, built into the kernel | `recipes-kernel/linux/files/dora-rocket.cfg` |
| Console | SiFive UART `ttySIF0` at 115200 baud | `conf/dora.inc` |
| Root filesystem | ext4, based on `core-image-minimal`. It is held in host memory, which the PCIe bridge maps to the PHRAM window above | `recipes-core/images/dora-linux.bb`, `dora-rocket.cfg` |
| Installed software | GCC, Make, binutils, the C headers and the `hello-world` example in `/root/hello-world` | `dora-linux.bb`, `recipes-core/hello-world/` |
| Login | `root` | `dora-linux.bb` |

## Workspace

Yocto keeps its downloads, caches and build tree in a workspace that must be on a local disk. The script prints the workspace path when it starts.

| Checkout location | Default workspace |
|---|---|
| Local disk | `examples/riscv-integration/build/yocto/work/` |
| NFS | `/var/tmp/dora-yocto-<user ID>-<hash>/` |

Set `YOCTO_WORK_DIR` to use another local folder. The finished images are always copied to `examples/riscv-integration/build/yocto/`.

## Options

Run these from `examples/riscv-integration/`.

| Command | Effect |
|---|---|
| `JOBS=16 ./sw/yocto/yocto.sh build` | Sets BitBake and make parallelism (default 8) |
| `YOCTO_WORK_DIR=/path/to/local/work ./sw/yocto/yocto.sh build` | Uses another workspace |
| `./sw/yocto/yocto.sh setup` | Downloads and parses the recipes without building |
| `./sw/yocto/yocto.sh build /path/to/poky` | Uses your own Poky checkout, which must be at revision `353491479086e8d3f209d5cce0019a29e143b064` |
