FILESEXTRAPATHS:prepend := "${THISDIR}:"
SRC_URI += "file://dora-rocket-boot.cfg"

do_configure:append() {
    cfg="${B}/.config"
    config_tool="${S}/scripts/config"
    cmdline="console=ttySIF0,115200 earlycon=sbi loglevel=8 ignore_loglevel rdinit=/init"

    if [ -x "${config_tool}" ]; then
        for opt in \
            CMDLINE_FALLBACK CMDLINE_EXTEND \
            SMP MODULES \
            EFI EFI_STUB EFI_ESRT EFI_PARAMS_FROM_FDT EFI_RUNTIME_WRAPPERS \
            EFI_GENERIC_STUB EFI_EARLYCON EFIVAR_FS \
            SECURITY SECURITY_PATH SECURITY_LANDLOCK INTEGRITY IMA EVM BPF_LSM \
            KFENCE DEBUG_INFO DEBUG_FS FTRACE TRACING KPROBES UPROBES \
            PERF_EVENTS HW_PERF_EVENTS RISCV_PMU RISCV_PMU_LEGACY RISCV_PMU_SBI \
            TASKSTATS CGROUPS CGROUP_BPF NAMESPACES NET_NS \
            BPF_SYSCALL BPF_JIT BPF_PRELOAD BPF_EVENTS \
            NET NETFILTER NET_SCHED NETDEVICES NETCONSOLE NETWORK_FILESYSTEMS \
            PCI PCIEPORTBUS PCI_MSI PCI_HOST_GENERIC \
            VIRTIO_MENU VIRTIO VIRTIO_PCI VIRTIO_MMIO VIRTIO_CONSOLE \
            VIRTIO_BLK VIRTIO_NET VIRTIO_BALLOON VIRTIO_VSOCKETS \
            DRM USB_SUPPORT USB XHCI_HCD \
            SCSI BLK_DEV_SD BLK_DEV_BSG BLK_DEV_LOOP BLK_DEV_NBD \
            SERIAL_8250 SERIAL_8250_CONSOLE SERIAL_8250_PCI \
            RISCV_ISA_V RISCV_ISA_V_DEFAULT_ENABLE RISCV_ISA_SVNAPOT \
            RISCV_ISA_SVPBMT RISCV_ISA_ZICBOM RISCV_ISA_ZICBOZ; do
            "${config_tool}" --file "${cfg}" --disable "${opt}" || true
        done

        "${config_tool}" --file "${cfg}" --set-str CMDLINE "${cmdline}"
        "${config_tool}" --file "${cfg}" --enable CMDLINE_FORCE
        "${config_tool}" --file "${cfg}" --set-val NR_CPUS 1
        "${config_tool}" --file "${cfg}" --enable RISCV_SBI_V01
        "${config_tool}" --file "${cfg}" --enable SERIAL_EARLYCON_RISCV_SBI
        "${config_tool}" --file "${cfg}" --enable HVC_RISCV_SBI
        "${config_tool}" --file "${cfg}" --enable BLK_DEV_INITRD
        "${config_tool}" --file "${cfg}" --enable RD_GZIP
        "${config_tool}" --file "${cfg}" --enable INITRAMFS_COMPRESSION_GZIP
        "${config_tool}" --file "${cfg}" --enable DEVTMPFS
        "${config_tool}" --file "${cfg}" --enable DEVTMPFS_MOUNT
        "${config_tool}" --file "${cfg}" --enable PROC_FS
        "${config_tool}" --file "${cfg}" --enable SYSFS
        "${config_tool}" --file "${cfg}" --enable TMPFS
        "${config_tool}" --file "${cfg}" --enable TTY
        "${config_tool}" --file "${cfg}" --enable UNIX98_PTYS
        "${config_tool}" --file "${cfg}" --enable SERIAL_SIFIVE
        "${config_tool}" --file "${cfg}" --enable SERIAL_SIFIVE_CONSOLE
        oe_runmake -C "${S}" O="${B}" olddefconfig
    else
        sed -i "s|^CONFIG_CMDLINE=.*|CONFIG_CMDLINE=\"${cmdline}\"|" "${cfg}"
        sed -i 's|^CONFIG_CMDLINE_FALLBACK=y|# CONFIG_CMDLINE_FALLBACK is not set|' "${cfg}"
        sed -i 's|^# CONFIG_CMDLINE_FORCE is not set|CONFIG_CMDLINE_FORCE=y|' "${cfg}"
        sed -i 's|^# CONFIG_RISCV_SBI_V01 is not set|CONFIG_RISCV_SBI_V01=y|' "${cfg}"
    fi
}
