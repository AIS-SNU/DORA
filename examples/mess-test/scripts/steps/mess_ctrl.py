"""Host register access for the native 32-byte MESS runner"""

from __future__ import annotations

import ctypes
import fcntl
import os
import struct
import time
from decimal import Decimal, ROUND_HALF_UP


REG_CTRL = 0x000
REG_STATUS = 0x004
REG_READ_PERCENT = 0x008
REG_PAUSE = 0x00C
REG_WARMUP_CYCLES = 0x010
REG_PTR_OPS_LO = 0x018
REG_RES_CYCLES_LO = 0x080
REG_RES_LAT_CNT_LO = 0x088
REG_RES_LAT_SUM_LO = 0x090
REG_RES_BG_RD_LO = 0x0B8
REG_RES_BG_WR_LO = 0x0C0
REG_PAUSE_FRAC = 0x0D0
CTRL_START = 0x01
STATUS_BUSY = 0x01
STATUS_DONE = 0x02
STATUS_ERROR = 0x08
DEFAULT_CLOCK_HZ = 100_000_000
PAUSE_FRAC_BITS = 16
PAUSE_FRAC_SCALE = 1 << PAUSE_FRAC_BITS


def parse_int(value: str) -> int:
    return int(value.strip(), 0)


def parse_int_list(value: str) -> list[int]:
    if not value.strip():
        return []
    return [parse_int(part) for part in value.split(",")]


def parse_pause(value: str) -> tuple[int, int]:
    text = value.strip()
    if not text:
        raise ValueError("pause value is empty")
    if all(ch not in text for ch in ".eE"):
        pause = parse_int(text)
        if pause < 0:
            raise ValueError("pause must be non-negative")
        return pause, 0

    decimal_value = Decimal(text)
    if decimal_value < 0:
        raise ValueError("pause must be non-negative")
    scaled = int((decimal_value * PAUSE_FRAC_SCALE).to_integral_value(rounding=ROUND_HALF_UP))
    pause = scaled // PAUSE_FRAC_SCALE
    pause_frac = scaled % PAUSE_FRAC_SCALE
    return pause, pause_frac


def parse_pause_list(value: str) -> list[tuple[int, int]]:
    if not value.strip():
        return []
    return [parse_pause(part) for part in value.split(",")]


class QdmaMmio:
    """Aligned lseek/read/write access for QDMA MM character devices."""

    def __init__(self, device: str):
        self.device = device
        self.fd = os.open(device, os.O_RDWR | os.O_SYNC)
        try:
            fcntl.flock(self.fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            os.close(self.fd)
            raise
        self._libc = ctypes.CDLL(None, use_errno=True)
        self._libc.posix_memalign.argtypes = [
            ctypes.POINTER(ctypes.c_void_p),
            ctypes.c_size_t,
            ctypes.c_size_t,
        ]
        self._libc.posix_memalign.restype = ctypes.c_int
        self._libc.free.argtypes = [ctypes.c_void_p]
        self._libc.read.argtypes = [ctypes.c_int, ctypes.c_void_p, ctypes.c_size_t]
        self._libc.read.restype = ctypes.c_ssize_t
        self._libc.write.argtypes = [ctypes.c_int, ctypes.c_void_p, ctypes.c_size_t]
        self._libc.write.restype = ctypes.c_ssize_t
        self._buf = ctypes.c_void_p()
        ret = self._libc.posix_memalign(ctypes.byref(self._buf), 4096, 4096)
        if ret != 0:
            os.close(self.fd)
            raise OSError(ret, "posix_memalign failed")

    def close(self) -> None:
        if getattr(self, "_buf", None):
            self._libc.free(self._buf)
            self._buf = None
        if getattr(self, "fd", -1) >= 0:
            os.close(self.fd)
            self.fd = -1

    def __enter__(self) -> "QdmaMmio":
        return self

    def __exit__(self, exc_type, exc, tb) -> None:
        self.close()

    def _seek(self, offset: int) -> None:
        got = os.lseek(self.fd, offset, os.SEEK_SET)
        if got != offset:
            raise OSError(f"lseek to 0x{offset:x} returned 0x{got:x}")

    def read32(self, offset: int) -> int:
        return struct.unpack("<I", self.read_block(offset, 4))[0]

    def read_block(self, offset: int, size: int) -> bytes:
        if not 0 < size <= 4096:
            raise ValueError("QDMA read size must fit the aligned 4096-byte buffer")
        self._seek(offset)
        count = self._libc.read(self.fd, self._buf, size)
        if count != size:
            raise OSError(ctypes.get_errno(), f"read at 0x{offset:x} returned {count} of {size} bytes")
        return ctypes.string_at(self._buf, size)

    def write32(self, offset: int, value: int) -> None:
        data = struct.pack("<I", value & 0xFFFFFFFF)
        ctypes.memmove(self._buf, data, 4)
        self._seek(offset)
        n = self._libc.write(self.fd, self._buf, 4)
        if n != 4:
            err = ctypes.get_errno()
            raise OSError(err, f"write32 at 0x{offset:x} returned {n}")


class MessRunner:
    def __init__(self, mmio, base: int = 0, clock_hz: int = DEFAULT_CLOCK_HZ):
        self.mmio = mmio
        self.base = base
        self.clock_hz = clock_hz

    def read32(self, offset: int) -> int:
        return self.mmio.read32(self.base + offset)

    def write32(self, offset: int, value: int) -> None:
        self.mmio.write32(self.base + offset, value)

    def read64(self, lo_offset: int) -> int:
        lo = self.read32(lo_offset)
        hi = self.read32(lo_offset + 4)
        return lo | (hi << 32)

    def status(self) -> int:
        return self.read32(REG_STATUS)

    def wait_done(self, timeout_sec: float, poll_interval_sec: float = 0.001) -> int:
        deadline = time.monotonic() + timeout_sec
        last_status = 0
        while time.monotonic() < deadline:
            last_status = self.status()
            if last_status & STATUS_ERROR:
                raise RuntimeError(f"mess_runner reported error: status=0x{last_status:08x}")
            if last_status & STATUS_DONE:
                return last_status
            if poll_interval_sec > 0:
                time.sleep(poll_interval_sec)
        raise TimeoutError(f"mess_runner timeout after {timeout_sec}s, last status=0x{last_status:08x}")
