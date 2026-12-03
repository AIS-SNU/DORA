import mmap
import os
import struct
import sys


DRAM_BASE = 0x80000000
DRAM_END = 0x280000000
HART0_MSIP = 0x02000000
CHUNK = 1024 * 1024
ELF_HEADER = struct.Struct("<16sHHIQQQIHHHHHH")
PROGRAM_HEADER = struct.Struct("<IIQQQQQQ")


def load_segments(image):
    size = os.fstat(image.fileno()).st_size
    header = ELF_HEADER.unpack(image.read(ELF_HEADER.size))
    ident, _, machine, version, entry, phoff = header[:6]
    phentsize, phnum = header[9:11]
    if ident[:7] != b"\x7fELF\x02\x01\x01" or machine != 243 or version != 1:
        raise ValueError("expected a little-endian 64-bit RISC-V ELF")
    if entry != DRAM_BASE:
        raise ValueError(f"boot ROM expects an ELF entry point at {DRAM_BASE:#x}")
    if phentsize != PROGRAM_HEADER.size or phoff + phnum * phentsize > size:
        raise ValueError("invalid ELF program header table")

    image.seek(phoff)
    segments = []
    boot_code = False
    for _ in range(phnum):
        kind, flags, offset, _, addr, filesz, memsz, _ = PROGRAM_HEADER.unpack(image.read(phentsize))
        if kind != 1 or memsz == 0:  # PT_LOAD
            continue
        if filesz > memsz or offset + filesz > size:
            raise ValueError(f"invalid ELF segment at {addr:#x}")
        if addr < DRAM_BASE or addr + memsz > DRAM_END:
            raise ValueError(f"ELF segment at {addr:#x} exceeds guest DRAM")
        if flags & 1 and addr == entry and filesz:
            boot_code = True
        segments.append((offset, addr, filesz, memsz))
    if not boot_code:
        raise ValueError("no executable segment at the boot ROM jump address")
    return segments


def load_linux(queue_path, image_path):
    with open(image_path, "rb") as image:
        segments = load_segments(image)
        with open(queue_path, "r+b", buffering=0) as queue, mmap.mmap(-1, 2 * CHUNK) as dma:
            for offset, addr, filesz, memsz in segments:
                print(f"Loading {memsz} bytes at {addr:#x}", flush=True)
                image.seek(offset)
                pos = 0
                while pos < memsz:
                    if pos < filesz:
                        count = min(CHUNK, filesz - pos)
                        data = image.read(count)
                        if len(data) != count:
                            raise ValueError("unexpected end of ELF segment")
                    else:
                        count = min(CHUNK, memsz - pos)
                        data = bytes(count)
                    # The QDMA character driver uses the supplied offset for each transfer
                    with memoryview(dma)[:count] as buf, memoryview(dma)[CHUNK:CHUNK + count] as readback:
                        queue.seek(addr + pos)
                        buf[:] = data
                        if queue.write(buf) != count:
                            raise OSError(f"short DMA write at {addr + pos:#x}")
                        queue.seek(addr + pos)
                        if queue.readinto(readback) != count or readback != data:
                            raise OSError(f"DMA readback failed at {addr + pos:#x}")
                    pos += count

            print("Image verified. Waking hart 0", flush=True)
            with memoryview(dma)[:4] as buf:
                buf[:] = struct.pack("<I", 1)
                queue.seek(HART0_MSIP)
                if queue.write(buf) != len(buf):
                    raise OSError("failed to write hart 0 MSIP")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit("Usage: load_linux_elf.py <QDMA queue> <OpenSBI/Linux ELF>")
    try:
        load_linux(sys.argv[1], sys.argv[2])
    except (OSError, ValueError, struct.error) as error:
        sys.exit(f"Linux load failed: {error}")
