#!/usr/bin/env python3
"""Native 32 B Mess sweep and shared FPGA/Verilator counter interpretation."""
from __future__ import annotations

import argparse
import csv
import math
import statistics
import struct
import sys
from collections import defaultdict
from contextlib import nullcontext
from datetime import datetime, timezone
from decimal import DecimalException
from itertools import chain
from pathlib import Path

from mess_ctrl import (CTRL_START, DEFAULT_CLOCK_HZ, PAUSE_FRAC_SCALE, REG_CTRL, REG_PAUSE, REG_PAUSE_FRAC,
                       REG_PTR_OPS_LO, REG_READ_PERCENT, REG_RES_BG_RD_LO,
                       REG_RES_BG_WR_LO, REG_RES_CYCLES_LO, REG_RES_LAT_CNT_LO,
                       REG_RES_LAT_SUM_LO, REG_WARMUP_CYCLES, STATUS_BUSY,
                       MessRunner, QdmaMmio, parse_int_list, parse_pause_list)

READ_PCTS = tuple(range(100, 59, -5))
HIGH_LOAD_NOPS = (8, 7, 6, 5.5, 5, 4.5, 4, 3.75, 3.5, 3.25, 3,
                  2.875, 2.75, 2.625, 2.5, 2.375, 2.25, 2.125, 2,
                  1.875, 1.75, 1.625, 1.5, 1.375, 1.25, 1.125, 1)
NOPS = (10000, 1000, 500, 300, 200, 150, 120, 100, 80, 70, 60, 55, 50,
        45, 40, 35, 32, 30, 28, 26, 24, 16, 12, 10) + HIGH_LOAD_NOPS
SIM_NOPS = (1000, 256, 128, 96, 64, 48, 32, 24, 20, 16, 14, 12, 10, 9) + HIGH_LOAD_NOPS
QUICK_NOPS = (100, 16, 1)
WARMUP_CYCLES = 200000
PROBE_COUNT = 16384
REPEATS = 5
TRIM_RATIO = 0.2
TRANSFER_BYTES = 32
MODEL_TCK_PS = 375  # LPDDR6-10667 in rtl/include/parameters.vh
REG_MAGIC = 0x0D8
MAGIC = 0x4D433332
REG_SAMPLE_DEPTH = 0x0DC
REG_SAMPLE_PAGE = 0x0E0
SAMPLE_WINDOW = 0x800
SAMPLES_PER_PAGE = 256


def parse_nops(value):
    try:
        return [whole + frac / PAUSE_FRAC_SCALE if frac else whole
                for whole, frac in parse_pause_list(value)]
    except (ValueError, DecimalException, OverflowError) as exc:
        raise argparse.ArgumentTypeError(f"invalid NOP interval: {value}") from exc


def nop_registers(nop):
    return int(nop), int((nop - int(nop)) * PAUSE_FRAC_SCALE)


def sweep_points(read_pcts=READ_PCTS, nops=NOPS):
    """Yield the probe-only baseline, then each background mix and NOP interval."""
    read_pcts = tuple(dict.fromkeys(read_pcts))
    nops = tuple(dict.fromkeys(nops))
    if not read_pcts or any(pct < 0 or pct > 100 for pct in read_pcts):
        raise ValueError("read percentages must be a nonempty list in [0, 100]")
    if not nops or any(nop != 0 and not 1 <= nop < 2**32 for nop in nops):
        raise ValueError("NOP intervals must be zero (probe only) or at least 1 and below 2^32")
    yield 100, 0
    for pct in read_pcts:
        for nop in nops:
            if nop:
                yield pct, nop


def model_metrics(cycles, probes, latency_sum, completions):
    elapsed_ns = cycles * MODEL_TCK_PS / 1000
    return {
        "model_tck_ps": MODEL_TCK_PS,
        "model_bandwidth_gbs": TRANSFER_BYTES * completions / elapsed_ns,
        "model_probe_loop_ns": elapsed_ns / probes,
        "model_accepted_latency_ns": latency_sum * MODEL_TCK_PS / (1000 * probes),
    }


def read_latency_samples(mmio, probes):
    samples = []
    for start in range(0, probes, SAMPLES_PER_PAGE):
        mmio.write32(REG_SAMPLE_PAGE, start // SAMPLES_PER_PAGE)
        count = min(SAMPLES_PER_PAGE, probes - start)
        data = mmio.read_block(SAMPLE_WINDOW, count * 8)
        samples.extend(struct.unpack(f"<{count}Q", data))
    return samples


def make_row(read_pct, nop, cycles, probes, latency_sum, bg_reads, bg_writes,
             hz=DEFAULT_CLOCK_HZ, *, p50_cycles=None):
    """Convert raw measured-window counters to decimal GB/s, ns and read/write mix."""
    if min(hz, cycles, probes, latency_sum) <= 0 or min(bg_reads, bg_writes) < 0:
        raise ValueError("invalid clock or counters for a completed measurement")
    if latency_sum > cycles:
        raise ValueError("serialized probe latency exceeds the measurement window")
    background = bg_reads + bg_writes
    if nop == 0 and background:
        raise ValueError("probe-only window includes background completions")
    total = background + probes
    mean_cycles = latency_sum / probes
    row = {
        "read_pct": read_pct, "nop": nop, "cycles": cycles, "probes": probes,
        "latency_sum": latency_sum, "bg_reads": bg_reads, "bg_writes": bg_writes,
        "hz": hz, "bytes_per_completion": TRANSFER_BYTES,
        "bandwidth_gbs": TRANSFER_BYTES * total * hz / (cycles * 1e9),
        "mean_latency_cycles": mean_cycles, "mean_latency_ns": mean_cycles * 1e9 / hz,
        **model_metrics(cycles, probes, latency_sum, total),
        "bg_read_pct": 100 * bg_reads / background if background else None,
        "bg_write_pct": 100 * bg_writes / background if background else None,
        "total_read_pct": 100 * (bg_reads + probes) / total,
        "total_write_pct": 100 * bg_writes / total,
    }
    if p50_cycles is not None:
        row["p50_latency_cycles"] = p50_cycles
        row["p50_latency_ns"] = p50_cycles * 1e9 / hz
        row["model_p50_latency_ns"] = p50_cycles * MODEL_TCK_PS / 1000
    return row


def summarize_trials(trials, samples, trim_ratio):
    first = trials[0]
    totals = [sum(trial[key] for trial in trials)
              for key in ("cycles", "probes", "latency_sum", "bg_reads", "bg_writes")]
    row = make_row(first["read_pct"], first["nop"], *totals, first["hz"],
                   p50_cycles=statistics.median(samples) if samples else None)
    trim = int(len(trials) * trim_ratio)
    for key in ("bandwidth_gbs", "model_bandwidth_gbs", "mean_latency_cycles", "mean_latency_ns",
                "model_accepted_latency_ns", "model_probe_loop_ns"):
        ordered = sorted(trial[key] for trial in trials)
        row[key] = statistics.fmean(ordered[trim:len(trials) - trim])
    row.update(repeat_count=len(trials), selected_repeat_count=len(trials) - 2 * trim,
               summary_method="trimmed", trim_ratio=trim_ratio)
    return row


def write_csv(rows, path):
    """Write rows including any caller-supplied metadata and flush after each point."""
    rows = iter(rows)
    first = next(rows, None)
    if first is None:
        raise ValueError("no sweep points to write")
    output = nullcontext(sys.stdout) if str(path) == "-" else Path(path).open("w", newline="")
    with output as stream:
        writer = csv.DictWriter(stream, fieldnames=list(first))
        writer.writeheader()
        for row in chain((first,), rows):
            writer.writerow(row)
            stream.flush()


def format_curve_panel(ax, ylabel, legend_title, *, figure10a=False):
    from matplotlib import rcParams
    from matplotlib.ticker import AutoMinorLocator, MaxNLocator, MultipleLocator
    from matplotlib.transforms import ScaledTranslation

    fig = ax.figure
    cm = 1 / 2.54
    pt_per_cm = 72 * cm
    # Extend the paper's axes when a measured point falls outside the panel
    xmax = 30 if figure10a else max(30, 5 * math.ceil(ax.dataLim.xmax / 5))
    ymin = 80 if figure10a else min(80, 10 * math.floor(ax.dataLim.ymin / 10))
    ymax = 150 if figure10a else max(150, 10 * math.ceil(ax.dataLim.ymax / 10))
    ax.set(xlim=(0, xmax), ylim=(ymin, ymax))
    ax.xaxis.set_major_locator(MultipleLocator(5) if xmax <= 40 else MaxNLocator(6))
    ax.yaxis.set_major_locator(MultipleLocator(20) if ymax - ymin <= 120 else MaxNLocator(4))
    ax.yaxis.set_minor_locator(AutoMinorLocator(2))
    ax.set_xlabel("Bandwidth (GB/s)", labelpad=0.05 * pt_per_cm)
    ax.set_ylabel(ylabel, labelpad=0.05 * pt_per_cm)
    drop = 0.20 if figure10a else 0.10
    ax.yaxis.label.set_transform(ax.yaxis.label.get_transform() + ScaledTranslation(0, -drop * cm, fig.dpi_scale_trans))
    ax.tick_params(which="major", pad=0.04 * pt_per_cm, length=0.07 * pt_per_cm, width=0.02 * pt_per_cm)
    ax.tick_params(axis="y", which="minor", length=0.04 * pt_per_cm, width=0.02 * pt_per_cm)
    ax.set_axisbelow(True)
    ax.grid(color="#d9d9d9", linewidth=0.3)
    for spine in ax.spines.values():
        spine.set_zorder(4)

    theoretical_bw = 64 / (6 * MODEL_TCK_PS / 1000)
    tick_size = rcParams["xtick.labelsize"]
    ax.axvline(theoretical_bw, color="black", linestyle="--", linewidth=0.6, zorder=2)
    ax.text(theoretical_bw - 0.9, 0.5, "Theoretical max.", transform=ax.get_xaxis_transform(),
            rotation=90, ha="center", va="center", fontsize=tick_size)

    # Reserve room for the measured legend width and centre it on the panel
    legend = fig.legend(loc="center left", ncol=2, frameon=False, title=legend_title,
                        title_fontsize=ax.xaxis.label.get_fontsize(), fontsize=tick_size,
                        handlelength=0.9 if figure10a else 1.3, handletextpad=0.3,
                        columnspacing=0.6 if figure10a else 0.8, labelspacing=0.3, borderpad=0,
                        borderaxespad=0.5)
    legend.set_in_layout(False)
    width_cm = fig.get_figwidth() / cm
    if figure10a:
        # Physical dimensions of panel (a) in the paper's two-panel figure
        height_cm = fig.get_figheight() / cm
        ax.set_position((0.72 / width_cm, 0.906 / height_cm, 2.765 / width_cm, 1.544 / height_cm))
        pos = ax.get_position()
        legend.set_bbox_to_anchor((pos.x1 + 0.06 / width_cm, (pos.y0 + pos.y1) / 2), transform=fig.transFigure)
        fig.text(2.595 / width_cm, 0.30 / height_cm, "(a) Latency-bandwidth curve",
                 ha="center", va="top", family="serif", fontsize=7)
        return

    fig.canvas.draw()
    margin = 1.2 / width_cm
    gap = 0.15 / width_cm
    right = 1 - margin - legend.get_window_extent().width / fig.bbox.width - gap
    if hasattr(fig, "get_layout_engine"):
        fig.get_layout_engine().set(rect=(margin, 0, right - margin, 1), h_pad=0.05 * cm, w_pad=0)
    else:
        # Matplotlib 3.5 accepts bounds through tight_layout
        fig.set_constrained_layout(False)
        fig.tight_layout(rect=(margin, 0, right, 1), pad=0.2)
    fig.canvas.draw()
    pos = ax.get_position()
    legend.set_bbox_to_anchor((right + gap, (pos.y0 + pos.y1) / 2), transform=fig.transFigure)

    # Keep the vertical label on the page with the host's font metrics
    label = ax.yaxis.label
    pad = 0.05 * cm * fig.dpi
    height = fig.bbox.height - 2 * pad
    if label.get_window_extent().height > height:
        label.set_fontsize(label.get_fontsize() * height / label.get_window_extent().height)
    bounds = label.get_window_extent()
    shift = min(0, fig.bbox.height - pad - bounds.y1) + max(0, pad - bounds.y0)
    label.set_transform(label.get_transform() + ScaledTranslation(0, shift / fig.dpi, fig.dpi_scale_trans))


def plot_rows(rows, path, title=None, latency="probe-loop", *, figure10a=False):
    """Plot per-point probe latency at delivered bandwidth."""
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    from matplotlib.colors import LinearSegmentedColormap

    if figure10a:
        latency = "p50"
    if latency == "both":
        rows = list(rows)
        for stat in ("mean", "p50"):
            plot_rows(rows, path.with_name(f"{path.stem}_{stat}{path.suffix}"), title, stat)
        return
    groups = defaultdict(list)
    baseline = None
    for row in rows:
        pct, nop = int(row["read_pct"]), float(row["nop"])
        if figure10a and (pct not in READ_PCTS or nop == 0):
            continue
        if row.get("summary_method"):
            metrics = row
        else:
            probes = int(row["probes"])
            total = probes + int(row["bg_reads"]) + int(row["bg_writes"])
            metrics = model_metrics(int(row["cycles"]), probes, int(row["latency_sum"]), total)
        x = float(metrics["model_bandwidth_gbs"])
        if latency == "p50":
            if row.get("p50_latency_cycles") in (None, ""):
                raise ValueError("this CSV has no measured p50; acquire a sweep with the updated bitstream")
            y = float(row["p50_latency_cycles"]) * MODEL_TCK_PS / 1000
        elif latency in ("accepted", "mean"):
            y = float(metrics["model_accepted_latency_ns"])
        else:
            y = float(metrics["model_probe_loop_ns"])
        if nop:
            groups[pct].append((nop, x, y))
        else:
            baseline = (x, y)
    if not groups and baseline is None:
        if figure10a:
            print("Skipping Figure 10(a): no background measurements for the paper's read ratios", file=sys.stderr)
            return
        raise ValueError("the CSV contains no measurements")

    palette = LinearSegmentedColormap.from_list("read_ratio", [
        (0, "#182238"), (0.50, "#000055"), (0.60, "#0000aa"), (1, "#aa0000")], N=1001)
    if figure10a:
        palette = LinearSegmentedColormap.from_list("paper_read_ratio", ["#0000aa", "#aa0000"])
    ylabel = {"accepted": "Mean acc. latency (ns)", "mean": "Mean acc. latency (ns)",
              "p50": "P50 acc. latency (ns)", "probe-loop": "Mean probe time (ns)"}[latency]
    # A custom sweep can request more legend rows than the paper's five
    height_cm = 2.4 + 0.32 * max(0, math.ceil(len(groups) / 2) - 5)
    style = {"font.size": 6, "xtick.labelsize": 5.5, "ytick.labelsize": 5.5, "axes.linewidth": 0.5, "pdf.fonttype": 42}
    if figure10a:
        from matplotlib.font_manager import FontProperties
        sans = FontProperties(family=["Tahoma", "Liberation Sans", "DejaVu Sans"]).get_name()
        scale = 0.875 if sans == "DejaVu Sans" else 1
        style.update({"font.family": sans, "font.serif": ["Times New Roman", "Liberation Serif", "STIXGeneral"],
                      "axes.labelsize": 6 * scale, "xtick.labelsize": 5.5 * scale, "ytick.labelsize": 5.5 * scale})
    with plt.rc_context(style):
        size_cm = (5.25, 2.9 if title else 2.5) if figure10a else (8.5, height_cm)
        fig, ax = plt.subplots(figsize=tuple(dim / 2.54 for dim in size_cm), dpi=300, constrained_layout=not figure10a)
        try:
            for pct in sorted(groups, reverse=True):
                points = sorted(groups[pct])
                color = palette((pct - 60) / 40 if figure10a else pct / 100)
                ax.plot([p[1] for p in points], [p[2] for p in points], color=color,
                        marker="o", markersize=1.6, markeredgewidth=0, linewidth=0.7, label=f"{pct}%", zorder=3)
            if not groups:
                ax.plot(*baseline, marker="o", markersize=1.6, markeredgewidth=0, color="black",
                        linestyle="none", label="Probe only", zorder=3)
            if title:
                ax.set_title(title, fontsize=6)
            format_curve_panel(ax, ylabel, "Read ratio" if groups else None, figure10a=figure10a)
            fig.savefig(path)
        finally:
            plt.close(fig)


def hardware_rows(args, points):
    with QdmaMmio(args.device) as mmio:
        runner = MessRunner(mmio, clock_hz=args.clock_hz)
        magic = runner.read32(REG_MAGIC)
        if magic != MAGIC:
            raise RuntimeError(f"expected native 32 B runner magic 0x{MAGIC:08x}, read 0x{magic:08x}")
        if runner.status() & STATUS_BUSY:
            raise RuntimeError("native 32 B runner is already busy")
        if not args.mean_only:
            depth = runner.read32(REG_SAMPLE_DEPTH)
            if not depth:
                raise RuntimeError("rebuild and program the bitstream for p50, or pass --mean-only")
            if args.probes > depth:
                raise ValueError(f"p50 captures at most {depth} probes per repeat; reduce --probes or use --mean-only")
        timestamp = datetime.now(timezone.utc).isoformat(timespec="seconds")
        for pct, nop in points:
            whole, frac = nop_registers(nop)
            runner.write32(REG_READ_PERCENT, pct)
            runner.write32(REG_PAUSE, whole)
            runner.write32(REG_PAUSE_FRAC, frac)
            if frac and runner.read32(REG_PAUSE_FRAC) != frac:
                raise RuntimeError("this bitstream lacks fractional NOP support; use integer NOPs or rebuild the MESS bitstream")
            runner.write32(REG_WARMUP_CYCLES, args.warmup_cycles)
            runner.write32(REG_PTR_OPS_LO, args.probes)
            trials, samples = [], []
            for repeat in range(1, args.repeats + 1):
                print(f"R{pct} NOP={nop} repeat {repeat}/{args.repeats}", file=sys.stderr, flush=True)
                runner.write32(REG_CTRL, CTRL_START)
                status = runner.wait_done(args.timeout_sec)
                if status & STATUS_BUSY:
                    raise RuntimeError(f"inconsistent completion status 0x{status:08x}")
                probes = runner.read64(REG_RES_LAT_CNT_LO)
                if probes != args.probes:
                    raise RuntimeError(f"expected {args.probes} probe completions, observed {probes}")
                trials.append(make_row(pct, nop, runner.read64(REG_RES_CYCLES_LO), probes,
                                       runner.read64(REG_RES_LAT_SUM_LO), runner.read64(REG_RES_BG_RD_LO),
                                       runner.read64(REG_RES_BG_WR_LO), args.clock_hz))
                if not args.mean_only:
                    samples.extend(read_latency_samples(mmio, probes))
            row = summarize_trials(trials, samples, args.trim_ratio)
            row.update(source="fpga", subchannels=2, run_utc=timestamp, device=args.device, bdf=args.bdf,
                       warmup_cycles=args.warmup_cycles, probe_target=args.probes)
            stats = f"mean {row['model_accepted_latency_ns']:.2f} ns"
            if not args.mean_only:
                stats += f", p50 {row['model_p50_latency_ns']:.2f} ns"
            print(f"R{pct} NOP={nop}: {row['model_bandwidth_gbs']:.4f} GB/s, {stats} (LPDDR6 time)", file=sys.stderr)
            yield row


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    sweep = sub.add_parser("sweep", help="measure the native 32 B runner")
    sweep.add_argument("--device", required=True, help="QDMA MM queue device")
    sweep.add_argument("--bdf", default="", help="PCI identifier recorded in the CSV")
    sweep.add_argument("--mean-only", action="store_true", help="skip the p50 sample capture readback")
    sweep.add_argument("--quick", action="store_true",
                       help="use NOP 100/16/1, 1000 warmup cycles and one repeat of 256 probes for each selected read ratio")
    sweep.add_argument("--read-percents", type=parse_int_list, help="comma-separated background read percentages")
    sweep.add_argument("--nops", type=parse_nops, help="comma-separated stream intervals, e.g. 4,2,1.5,1 (0 = probe only)")
    sweep.add_argument("--warmup-cycles", type=int, help=f"warmup cycles per repeat (default {WARMUP_CYCLES})")
    sweep.add_argument("--probes", "--probe-count", type=int, help=f"measured probes per repeat (default {PROBE_COUNT})")
    sweep.add_argument("--repeats", type=int, help=f"trials per point (default {REPEATS})")
    sweep.add_argument("--trim-ratio", type=float, default=TRIM_RATIO, help="fraction removed from each tail for mean latency and bandwidth (default 0.2)")
    sweep.add_argument("--clock-hz", type=int, default=DEFAULT_CLOCK_HZ)
    sweep.add_argument("--timeout-sec", type=float, default=180)
    sweep.add_argument("--out", default="-", help="CSV file, or - for stdout")
    plot = sub.add_parser("plot", help="plot a hardware or Verilator MESS CSV")
    plot.add_argument("csv", type=Path)
    plot.add_argument("--out", type=Path, help="output PNG or PDF (default CSV basename + .png)")
    plot.add_argument("--title", help="optional plot title")
    view = plot.add_mutually_exclusive_group()
    view.add_argument("--figure10a", action="store_true", help="plot all measured loads for the paper's nine read ratios on its p50 axes")
    view.add_argument("--latency", choices=("mean", "p50", "both", "probe-loop", "accepted"),
                      help="default: p50 for new captures, probe-loop for older CSVs")
    args = parser.parse_args(argv)
    if args.command == "plot":
        with args.csv.open(newline="") as stream:
            rows = csv.DictReader(stream)
            latency = args.latency or ("p50" if "p50_latency_cycles" in (rows.fieldnames or []) else "probe-loop")
            if args.out:
                dest = args.out
            elif args.figure10a:
                dest = args.csv.with_name(f"{args.csv.stem}_fig10a.png")
            elif latency == "p50":
                dest = args.csv.with_name(f"{args.csv.stem}_p50.png")
            else:
                dest = args.csv.with_suffix(".png")
            plot_rows(rows, dest, args.title, latency, figure10a=args.figure10a)
        return 0

    if args.warmup_cycles is None:
        args.warmup_cycles = 1000 if args.quick else WARMUP_CYCLES
    if args.probes is None:
        args.probes = 256 if args.quick else PROBE_COUNT
    if args.repeats is None:
        args.repeats = 1 if args.quick else REPEATS
    if args.repeats < 1 or not 0 <= args.trim_ratio < 0.5:
        parser.error("repeats must be at least 1 and trim ratio must be in [0, 0.5)")
    if not 0 <= args.warmup_cycles <= 0xffffffff or not 1 <= args.probes <= 0xffffffff:
        parser.error("warmup and probes must fit unsigned 32-bit registers, with at least one probe")
    if args.clock_hz <= 0 or not math.isfinite(args.timeout_sec) or args.timeout_sec <= 0:
        parser.error("clock frequency and timeout must be positive and finite")
    read_pcts = args.read_percents if args.read_percents is not None else READ_PCTS
    nops = args.nops if args.nops is not None else (QUICK_NOPS if args.quick else NOPS)
    try:
        points = list(sweep_points(read_pcts, nops))
    except ValueError as exc:
        parser.error(str(exc))
    print(f"Read ratios: {', '.join(f'{pct}%' for pct in read_pcts)}", file=sys.stderr)
    write_csv(hardware_rows(args, points), args.out)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, RuntimeError, ValueError) as exc:
        sys.exit(str(exc))
