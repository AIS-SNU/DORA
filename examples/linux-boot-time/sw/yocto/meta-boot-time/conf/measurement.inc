MACHINE = "qemuriscv64"
DISTRO = "poky"
PACKAGE_CLASSES = "package_ipk"
CONF_VERSION = "2"

INHERIT += "rm_work"

EXTRA_IMAGE_FEATURES = "debug-tweaks"
IMAGE_LINGUAS = ""
NO_RECOMMENDATIONS = "1"
MACHINE_EXTRA_RRECOMMENDS = ""
EXTRA_IMAGEDEPENDS:forcevariable = ""

KERNEL_IMAGETYPE:forcevariable = "Image"
KERNEL_IMAGETYPES:forcevariable = "Image"
KEEPUIMAGE = ""
KEEPUIMAGE:qemuriscv64 = ""

INITRAMFS_IMAGE = "dora-initramfs-image"
INITRAMFS_IMAGE_BUNDLE = "1"
INITRAMFS_FSTYPES = "cpio.gz"
IMAGE_FSTYPES:forcevariable = "cpio.gz"
DORA_MEASURE_GPIO = "1"

# Package OpenSBI with the initramfs-bundled Image, not the plain Image.
# Do not put opensbi in EXTRA_IMAGEDEPENDS here: this file builds the initramfs
# image itself, and an image->opensbi->kernel->image dependency would loop.
RISCV_SBI_PAYLOAD = "Image-initramfs-qemuriscv64.bin"

SERIAL_CONSOLES = "115200;ttySIF0"
APPEND = "console=ttySIF0,115200 earlycon=sbi rdinit=/init"

BB_DISKMON_DIRS = "STOPTASKS,${TMPDIR},2G,100K STOPTASKS,${DL_DIR},2G,100K STOPTASKS,${SSTATE_DIR},2G,100K STOPTASKS,/tmp,500M,10K HALT,${TMPDIR},1G,10K HALT,/tmp,100M,1K"

# This build only emits gzip cpio initramfs artifacts. Some hosts do not have
# lz4c installed, and BitBake lists it as a generic host tool even when lz4
# image types are not used.
HOSTTOOLS:remove = "lz4c"
