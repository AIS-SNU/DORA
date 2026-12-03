# DORA Configuration

This page lists the configuration of this release: the emulated LPDDR6 device, how it is built on the AMD Alveo U55C, and the memory controller settings. [Where to change each setting](#where-to-change-each-setting) is at the end. [Back to the main README](../README.md)

## At a glance

| Item | Setting |
|---|---|
| Memory | LPDDR6-10667, one channel with two subchannels, 8 GiB |
| Banks | 16 per subchannel (4 bank groups × 4 banks), 32 in total |
| Emulation | One 100 MHz FPGA cycle represents one LPDDR6 clock cycle. Each bank's cells are stored in its own HBM pseudo-channel, and its open row in a 2 KiB BRAM row buffer |
| Address mapping | For 64-byte requests, address bit 6 selects the subchannel |
| Memory controller | Open page, oldest row hit first, all-bank refresh |
| Controller queues | 16 read and 64 write slots per subchannel by default, 1 and 1 in the CPU examples |

## LPDDR6 device

| Parameter | Value |
|---|---|
| Standard | LPDDR6 (JEDEC JESD209-6) |
| Speed grade | 10667 MT/s, 2667 MHz clock (tCK = 375 ps) |
| Burst length | BL24, 32 B per subchannel access |
| Organization | 1 channel with 2 subchannels |
| Banks | 4 bank groups × 4 banks = 16 banks per subchannel |
| Rows | 131,072 per bank (17-bit row address) |
| Row size | 2 KiB per bank: 64 columns × 32 B |
| Capacity | 4 GiB per subchannel, 8 GiB in total |
| Peak bandwidth | 28.44 GB/s (theoretical) |

## Timing parameters

In LPDDR6 clock cycles (nCK), as set in [parameters.vh](../rtl/include/parameters.vh):

| Parameter | nCK | Parameter | nCK | Parameter | nCK |
|---|---:|---|---:|---|---:|
| tRCDr / tRCDw | 48 / 22 | tRL / tWL | 56 / 26 | tFAW | 40 |
| tRAS | 54 | tCCDS / tCCDL | 6 / 10 | tREFIab | 10418 |
| tRPpb / tRPab | 107 / 115 | tRRD | 10 | tRFCab | 1014 |
| tRC | 169 | tWTRS / tWTRL | 17 / 32 | tRTP | 14 |
| tWTP | 48 | tPPD | 4 | tAAD | 8 |

tRPpb and tRPab include the 59-cycle tACU. The read-to-write and write-to-read turnaround times are derived from these values in the same file.

## Emulation on the U55C

| Part | Implementation |
|---|---|
| Clock | The memory controller and emulator run at 100 MHz, as does the CPU in the CPU examples. One FPGA cycle represents one 2667 MHz LPDDR6 clock cycle, so the emulated system runs 26.67 times slower than the real device |
| Cell arrays | U55C HBM. Subchannel 0 uses HBM stack 0 and subchannel 1 uses stack 1. Each bank uses its own pseudo-channel |
| Row buffers | 32 BRAM row buffers of 2 KiB, one per bank |
| HBM controller | 16 bank tile handlers at 400 MHz drive the HBM PHYs directly. Each drives one HBM channel and serves two banks through its two pseudo-channels. It refreshes one HBM bank at a time and postpones a refresh while its bank is transferring a row |

Within a subchannel, bank `b = 4 × bank group + bank` uses pseudo-channel `b mod 2` of HBM channel `⌊b / 2⌋` in that subchannel's stack. ACT copies a row from the bank's pseudo-channel into its row buffer, RD and WR access the row buffer, and PRE writes the row back.

## Address mapping

### 64-byte requests

The CPU examples and the standalone simulation send 64-byte requests to a 33-bit channel address (8 GiB). Address bit 6 selects the subchannel, so consecutive 64-byte blocks alternate between subchannels. Each request becomes two 32-byte accesses on that subchannel, which go to different bank groups.

| Channel address bits | Field |
|---|---|
| [32:16] | Row |
| [15] | Bank group, upper bit |
| [14:13] | Bank |
| [12:7] | Column |
| [6] | Subchannel |
| [5] | Bank group, lower bit |
| [4:0] | Byte within the 32-byte access |

### 32-byte requests (Bandwidth-Latency Curve)

The Bandwidth-Latency Curve example sends 32-byte requests to a 32-bit address. Address bit 5 selects the subchannel.

| Address bits | Field |
|---|---|
| [31:16] | Row. The top row bit is always 0, so the example uses the lower half of each bank's rows |
| [15] | Bank group, upper bit |
| [14:13] | Bank |
| [12:7] | Column |
| [6] | Bank group, lower bit |
| [5] | Subchannel |
| [4:0] | Byte within the 32-byte access |

## Memory controller

### Structure

The channel controller accepts AXI requests with up to 16 stream IDs (AXI IDs) and returns responses in order for each ID. It splits each 64-byte request into two 32-byte accesses on one subchannel. Each subchannel has its own controller with:

- a read address queue and a write address queue
- tickets that track the outstanding reads and writes of each stream
- 16 bank handlers, one per bank, each with a 4-entry request buffer
- a bank arbiter that issues the DRAM commands, and a refresh handler

### Queue sizes

| Used by | Request size | Read / write address slots per subchannel | Tickets per stream and direction |
|---|---|---|---|
| Standalone simulation | 64 B | 16 / 64 | 16 |
| Bandwidth-Latency Curve (MESS) | 32 B | 16 / 64 | 16 |
| RISC-V Integration and Linux Boot Time | 64 B | 1 / 1 | 8 |

The first two use the defaults. The CPU examples set smaller queues in their block designs ([how to change them](../examples/riscv-integration/README.md#memory-controller-configuration)).

The 64-byte channel controller also has these buffers:

| Buffer | Size |
|---|---|
| Reads tracked per stream | 16 |
| Writes tracked per stream | 2 × tickets (32 by default, 16 in the CPU examples) |
| Read responses waiting for the AXI R channel | 16 |
| Writes buffered per subchannel | 8 |

### Scheduling

| Stage | Policy |
|---|---|
| Page policy | Open page. A row stays open until a request needs a different row or refresh precharges all banks |
| Within a bank | The oldest request to the open row goes first. After 8 consecutive accesses to the open row, a waiting row miss goes first |
| Across banks | ACT and PRE go before RD and WR. Banks are scanned round robin, bank group first |
| Read/write switching in the address queues | Reads go first. Writes drain when the write queue is one entry short of full (63 of 64), or when no read has arrived for 160 cycles. Reads regain priority once the write queue is empty |
| Read/write switching at the banks | Writes drain when 8 writes are pending in the banks, or when no read is pending for 16 cycles, until no writes are pending. A write that has waited 48 cycles holds back reads while at most 12 reads are pending |
| Starvation limits | A request that has waited 16,384 cycles in an address queue goes next. Under heavy reads, writes wait at most 32,768 cycles. At the banks, the limit is 768 cycles |
| One read and one write slot (R1W1) | Read and write priority alternate every clock, instead of the switching above |
| Refresh | All-bank refresh every tREFIab. The controller stops issuing new requests to the banks, lets the bank buffers drain, precharges all banks and refreshes for tRFCab |

## Where to change each setting

| Setting | Where |
|---|---|
| LPDDR6 timing | [parameters.vh](../rtl/include/parameters.vh) |
| Row and column widths, stream IDs, and the default queue depths and tickets | [mem_ctrl_h.vh](../rtl/include/mem_ctrl_h.vh) |
| Queue depths and tickets of the CPU examples | `block_design.tcl` of each CPU example. [Instructions](../examples/riscv-integration/README.md#memory-controller-configuration) |
| Subchannel select bit for 64-byte requests | `SUBCH_SEL_BIT` in [mem_ctrl_ch_top.sv](../rtl/memory_controller/src/mem_ctrl_ch_top.sv) |
| Bank, row and column decoding | [addr_translator.sv](../rtl/memory_controller/src/addr_translator.sv) |
| 32-byte address mapping of the Bandwidth-Latency Curve | [mem_ctrl_ch_32B.sv](../examples/mess-test/hw/rtl/mem_ctrl_ch_32B.sv) |
| Read/write switching and starvation limits in the address queues | Parameters of [addr_translator.sv](../rtl/memory_controller/src/addr_translator.sv) |
| Row-hit cap and bank request buffer | `ROWHIT_CAP` in [bank_handler.sv](../rtl/memory_controller/src/bank_handler.sv) and `RQBUF_SIZE` in [mem_ctrl_core.sv](../rtl/memory_controller/src/mem_ctrl_core.sv) |
| Read/write switching and starvation limit at the banks | Parameters of [bank_arbiter.sv](../rtl/memory_controller/src/bank_arbiter.sv) |
| Bank-to-HBM mapping | [memory_system.tcl](../examples/common/u55c/tcl/memory_system.tcl) |

The `.vh` and RTL files are shared by the simulation and every FPGA example. After changing them, create a new Vivado project so the change is included.
