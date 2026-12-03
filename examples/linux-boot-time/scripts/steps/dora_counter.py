"""Capture the hart-0 initial WFI exit to GPIO0 output-value rising edge on the U55C."""

import ctypes
import datetime
import json
import mmap
import os
from contextlib import nullcontext
from pathlib import Path
import pwd
import struct
import sys
import tempfile
import time

from boot_summary import print_boot_summary

EXAMPLE = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(EXAMPLE.parent / "riscv-integration" / "sw"))
from load_linux_elf import load_linux, load_segments

CONTROL, STATUS, RESULT_LO, RESULT_HI = 0x00, 0x04, 0x08, 0x0C
CLOCK_HZ, VERSION, SEQUENCE = 0x18, 0x1C, 0x20


def measure(bar, queue, image, timeout_ms):
    # Native aligned 32-bit MMIO accesses to the little-endian Linux host BAR.
    def read(offset):
        return ctypes.c_uint32.from_buffer(bar, offset).value

    def control(value):
        ctypes.c_uint32.from_buffer(bar, CONTROL).value = value

    version = read(VERSION)
    hz = read(CLOCK_HZ)
    if version != 0x00010000 or hz != 100_000_000:
        raise ValueError(f"unexpected BAR2 counter version {version:#x} or clock {hz} Hz")
    sequence = read(SEQUENCE)
    control(2)  # Clear sticky status.
    if read(STATUS) != 0 or sequence != 0:
        raise ValueError("counter already in use or GPIO0 high; reset/reprogram before a fresh boot")
    control(1)
    try:
        status = read(STATUS)
        if status != 0x84:  # ARMED and start_measure asserted.
            raise ValueError(f"counter did not arm (status {status:#x}); reset/reprogram before retrying")
        load_linux(queue, f"/proc/self/fd/{image.fileno()}")
        print("Hart 0 released. Waiting for GPIO0 completion.", flush=True)
        deadline = time.monotonic() + timeout_ms / 1000
        while True:
            status = read(STATUS)
            if status & 0x60:
                raise ValueError(f"counter rejected START or overflowed (status {status:#x})")
            if status & 2:
                break
            if time.monotonic() >= deadline:
                raise TimeoutError(f"timed out waiting for GPIO0 (status {status:#x})")
            time.sleep(0.01)
        final_sequence = read(SEQUENCE)
        if status & 0x97 != 0x12 or final_sequence != sequence + 1:
            raise ValueError(f"inconsistent completion (status {status:#x})")
        cycles = read(RESULT_LO) | (read(RESULT_HI) << 32)
        if not cycles:
            raise ValueError("zero-cycle interval")
        return cycles, hz
    except BaseException:
        control(4)  # Abort any pending capture. A new guest boot requires a board reset.
        raise


def main(bar=None):
    bdf, queue, image_path, timeout_ms, results_dir = sys.argv[1:]
    if sys.byteorder != "little":
        raise ValueError("BAR2 register access requires a little-endian host")
    bar_file = Path("/sys/bus/pci/devices") / bdf / "resource2"
    with open(image_path, "rb") as image:
        for _, addr, _, memsz in load_segments(image):
            # This CPU's 33-bit front bus covers 6 GiB of guest DRAM above 0x80000000.
            if addr + memsz > 1 << 33:
                raise ValueError(f"ELF segment at {addr:#x} exceeds BOOM guest DRAM")
        if bar is None:
            with bar_file.open("r+b", buffering=0) as resource:
                counter_page = mmap.mmap(resource.fileno(), 4096)
        else:
            counter_page = nullcontext(bar)
        with counter_page as page:
            cycles, hz = measure(page, queue, image, int(timeout_ms))

    # Save the run as the calling user so simulator/comparison commands can read it.
    if os.geteuid() == 0 and "SUDO_UID" in os.environ and "SUDO_GID" in os.environ:
        uid, gid = int(os.environ["SUDO_UID"]), int(os.environ["SUDO_GID"])
        os.initgroups(pwd.getpwuid(uid).pw_name, gid)
        os.setgid(gid)
        os.setuid(uid)
    result = dict(platform="dora", pci_bdf=bdf, image=Path(image_path).name, target_cycles=cycles,
                  clock_hz=hz, elapsed_seconds=cycles / hz, completion="gpio0",
                  measurement_interval="hart0_initial_wfi_exit_to_gpio0_done")
    results = Path(results_dir)
    results.mkdir(exist_ok=True)
    stamp = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    run = Path(tempfile.mkdtemp(prefix=f"dora-{stamp}-", dir=results))
    tmp = run / ".result.tmp"
    tmp.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    os.replace(tmp, run / "result.json")
    print_boot_summary("DORA", cycles, hz, result["elapsed_seconds"])


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, struct.error) as error:
        sys.exit(f"DORA boot measurement failed: {error}")
