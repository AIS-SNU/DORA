SUMMARY = "Small DORA initramfs image for RocketStandalone boot"
LICENSE = "MIT"

IMAGE_FEATURES = ""
IMAGE_LINGUAS = ""
IMAGE_FSTYPES = "${INITRAMFS_FSTYPES}"
IMAGE_ROOTFS_SIZE = "16384"
IMAGE_ROOTFS_EXTRA_SPACE = "0"
IMAGE_NAME_SUFFIX = ""

PACKAGE_INSTALL = "busybox base-passwd ${@bb.utils.contains('DORA_MEASURE_GPIO', '1', 'dora-gpio-done', '', d)} ${ROOTFS_BOOTSTRAP_INSTALL}"
PACKAGE_EXCLUDE = "kernel-image-* kernel-modules"
BAD_RECOMMENDATIONS += "kernel-modules"

ROOTFS_POSTPROCESS_COMMAND += "dora_install_init; "

dora_install_init() {
    install -d ${IMAGE_ROOTFS}/proc ${IMAGE_ROOTFS}/sys ${IMAGE_ROOTFS}/dev \
               ${IMAGE_ROOTFS}/tmp ${IMAGE_ROOTFS}/run ${IMAGE_ROOTFS}/sbin
    # The kernel opens /dev/console before executing PID 1, so this device node
    # must exist in the archive itself. devtmpfs is mounted later by /init.
    rm -f ${IMAGE_ROOTFS}/dev/console ${IMAGE_ROOTFS}/dev/null
    mknod -m 0600 ${IMAGE_ROOTFS}/dev/console c 5 1
    mknod -m 0666 ${IMAGE_ROOTFS}/dev/null c 1 3
    cat > ${IMAGE_ROOTFS}/init <<'EOF_INIT'
#!/bin/sh

mount -t proc proc /proc 2>/dev/null
mount -t sysfs sysfs /sys 2>/dev/null
mount -t devtmpfs devtmpfs /dev 2>/dev/null || mount -t tmpfs tmpfs /dev 2>/dev/null
mkdir -p /dev/pts /run /tmp
[ -c /dev/console ] || mknod -m 0600 /dev/console c 5 1
[ -c /dev/null ] || mknod -m 0666 /dev/null c 1 3
mount -t devpts devpts /dev/pts 2>/dev/null

# PID 1 may have started without usable standard descriptors if the early
# console was unavailable. Reconnect all three descriptors after mounting
# devtmpfs so the interactive shell cannot immediately exit on EOF.
exec </dev/console >/dev/console 2>&1

echo
echo "DORA RocketStandalone initramfs Linux"
echo "No external rootfs is required."
echo "Linux RAM comes from the RocketStandalone device tree (6 GiB)."
echo

# Only the separate measurement image installs this helper. Assert GPIO0 after
# mounts, console setup, and the boot-ready banner have completed.
if [ -x /usr/sbin/dora-gpio-done ]; then
    echo "Asserting Rocket measurement DONE on GPIO0..."
    if /usr/sbin/dora-gpio-done; then
        echo "Rocket measurement DONE asserted."
    else
        echo "ERROR: failed to assert Rocket measurement DONE." >&2
    fi
    echo
fi

while true; do
    # Start a new session, acquire /dev/console as the controlling terminal,
    # and force interactive mode. If the user exits, keep PID 1 alive and
    # provide a fresh shell instead of triggering a kernel panic.
    setsid -c /bin/sh -i
    status=$?
    echo "Shell exited with status ${status}; restarting..."
    sleep 1
done
EOF_INIT
    chmod 0755 ${IMAGE_ROOTFS}/init
    ln -sf /init ${IMAGE_ROOTFS}/sbin/init
}

inherit image
