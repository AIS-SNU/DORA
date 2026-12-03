#!/usr/bin/env python3
"""Simulate native 32-byte MESS traffic and plot the measured channel curve."""

import argparse
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import re
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
EXAMPLE = HERE.parent
REPO = EXAMPLE.parents[1]
sys.path.insert(0, str(EXAMPLE / "scripts/steps"))
from mess import READ_PCTS, SIM_NOPS, make_row, nop_registers, parse_nops, plot_rows, sweep_points, write_csv


def build_model(build_dir, jobs):
    rtl = REPO / "rtl"
    models = REPO / "sim/axi_cpu_64B_e2e_no_host/tb_modules"
    sources = []
    for filelist in ("memory_controller/memory_controller.f", "emulator/frontend/frontend.f", "emulator/backend/backend.f"):
        for line in (rtl / filelist).read_text().splitlines():
            path = rtl / line.strip()
            if path.suffix in (".sv", ".v") and path not in sources:
                sources.append(path)
    for filename in ("bram_sim.sv", "ctrl_axis_cdc.sv", "raw_dfi_mem_model.sv", "tb_memory_backend.sv"):
        sources.append(models / filename)
    for name in (
        "mess_ch_32B_if.sv",
        "mess_ch_runner.sv", "mess_ch_runner_adapter.sv", "mess_ch_runner_wrapper.v",
        "mem_ctrl_ch_32B.sv", "mem_ctrl_ch_32B_adapter.sv", "mem_ctrl_ch_32B_wrapper.v",
    ):
        sources.append(EXAMPLE / "hw/rtl" / name)
    sources.append(HERE / "tb_mess_ch.sv")
    build_dir.mkdir(parents=True, exist_ok=True)
    log_path = build_dir / "verilator.log"
    command = [
        "verilator", "--binary", "--timing", "--assert", "-Wno-fatal", "--top-module", "tb_mess_ch",
        "--Mdir", build_dir, "-j", str(jobs), f"-I{rtl / 'include'}", *sources,
    ]
    with log_path.open("w") as log:
        result = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT)
    if result.returncode:
        raise SystemExit(f"Verilator build failed. See {log_path}")
    return build_dir / "Vtb_mess_ch"


def parse_list(arg):
    try:
        values = [int(n) for n in arg.split(",")]
    except ValueError as exc:
        raise argparse.ArgumentTypeError("expected comma-separated integers") from exc
    return list(dict.fromkeys(values))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--read-percents", type=parse_list, default=READ_PCTS)
    parser.add_argument("--nops", type=parse_nops, default=SIM_NOPS, help="stream intervals, e.g. 4,2,1.5,1; the probe-only point is always included")
    parser.add_argument("--mean-only", action="store_true", help="skip the p50 capture and plot")
    parser.add_argument("--probes", type=int, default=512, help="completed probes per point")
    parser.add_argument("--warmup", type=int, default=10000, help="background-only cycles before measurement")
    parser.add_argument("--jobs", type=int, default=4, help="parallel builds and concurrent simulation points")
    parser.add_argument("--output-dir", type=Path, help="default: new directory under the system temp directory")
    parser.add_argument("--build-dir", type=Path, help="reuse a Verilator build across sweeps")
    args = parser.parse_args()
    if not 0 <= args.warmup <= 0xffffffff or not 1 <= args.probes <= 0xffffffff or args.jobs < 1:
        parser.error("warmup and probes must fit 32-bit unsigned registers, and probes and jobs must be positive")
    try:
        points = list(sweep_points(args.read_percents, args.nops))
    except ValueError as exc:
        parser.error(str(exc))
    output = args.output_dir.resolve() if args.output_dir else Path(tempfile.mkdtemp(prefix="dora-mess-"))
    output.mkdir(parents=True, exist_ok=True)
    if any((output / name).exists() for name in ("curve.csv", "curve_mean.png", "curve_p50.png", "curve_fig10a.png")):
        parser.error(f"curve files already exist in {output}")
    print(f"Verilator MESS results: {output}", flush=True)
    model = build_model((args.build_dir or output / "obj_dir").resolve(), args.jobs)

    def simulate(point):
        read_pct, nop = point
        whole, frac = nop_registers(nop)
        test = subprocess.run(
            [model, f"+read_pct={read_pct}", f"+nop={whole}", f"+nop_frac={frac}", f"+warmup={args.warmup}", f"+samples={args.probes}", *(["+mean_only"] if args.mean_only else [])],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, cwd=output,
        )
        match = re.search(r"^MESS32 (\d+) (\d+) (\d+) (\d+) (\d+)$", test.stdout, re.MULTILINE)
        if test.returncode or not match:
            raise RuntimeError(f"Simulation failed for read_pct={read_pct} nop={nop}\n{test.stdout}")
        counts = [int(n) for n in match.groups()]
        p50 = None
        if not args.mean_only:
            middle = re.search(r"^MESS32_P50 (\d+) (\d+)$", test.stdout, re.MULTILINE)
            if not middle:
                raise RuntimeError("missing verified p50 sample ranks in testbench output")
            p50 = (int(middle[1]) + int(middle[2])) / 2
        row = make_row(read_pct, nop, *counts, p50_cycles=p50)
        row.update(source="verilator", subchannels=2, warmup_cycles=args.warmup, probe_target=args.probes)
        return row

    rows = []
    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        for row in pool.map(simulate, points):
            rows.append(row)
            stats = f"mean {row['model_accepted_latency_ns']:.2f} ns"
            if not args.mean_only:
                stats += f", p50 {row['model_p50_latency_ns']:.2f} ns"
            print(f"[{len(rows)}/{len(points)}] read={row['read_pct']}% NOP={row['nop']}  "
                  f"{row['model_bandwidth_gbs']:.3f} GB/s  {stats} (LPDDR6 time)", flush=True)
    write_csv(rows, output / "curve.csv")
    for stat in (("mean",) if args.mean_only else ("mean", "p50")):
        path = output / f"curve_{stat}.png"
        plot_rows(rows, path, latency=stat)
        print(f"Plot: {path}")
    if not args.mean_only:
        path = output / "curve_fig10a.png"
        plot_rows(rows, path, figure10a=True)
        if path.exists():
            print(f"Figure 10(a): {path}")
    print(f"CSV: {output / 'curve.csv'}")


if __name__ == "__main__":
    main()
