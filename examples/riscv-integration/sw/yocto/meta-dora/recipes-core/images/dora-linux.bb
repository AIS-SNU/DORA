require recipes-core/images/core-image-minimal.bb

SUMMARY = "DORA Rocket Linux with a host-backed ext4 root filesystem"
IMAGE_FSTYPES:forcevariable = "ext4"
IMAGE_INSTALL:append = " hello-world make gcc gcc-symlinks binutils binutils-symlinks glibc-dev libgcc-dev"
IMAGE_FEATURES += "debug-tweaks"
