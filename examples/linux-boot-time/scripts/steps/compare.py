#!/usr/bin/env python3
"""Compare completed runs of the same boot image."""
import argparse
import csv
import json
import math
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PLATFORMS = ("dora", "gem5", "verilator")
DEFAULT_IMAGE = "linux_boot_standalone_measure.bin"


def read_result(path):
    record = json.loads(path.read_text())
    if not isinstance(record, dict) or record.get("platform") not in PLATFORMS or record.get("completion") != "gpio0":
        raise ValueError(f"{path}: expected a completed GPIO0 measurement")
    if not record.get("image") and record["platform"] == "gem5":
        # Older gem5 runs stored the ELF path in the system configuration
        config = json.loads(path.with_name("config.json").read_text())
        image_path = config.get("system", {}).get("workload", {}).get("object_file")
        if image_path:
            record["image"] = Path(image_path).name
    if not isinstance(record.get("image"), str) or not record["image"]:
        raise ValueError(f"{path}: missing boot image filename")
    cycles, seconds = record.get("target_cycles"), record.get("elapsed_seconds")
    if type(cycles) is not int or cycles <= 0 or type(seconds) not in (int, float) or not math.isfinite(seconds) or seconds <= 0:
        raise ValueError(f"{path}: invalid target cycles or elapsed seconds")
    return record


def select_runs(runs, image, gem5_profile=None, *, fill_missing=False):
    image_name = image.name if image else None
    paths = [(p / "result.json" if p.is_dir() else p, True) for p in runs]
    if not runs or fill_missing:
        image_name = image_name or DEFAULT_IMAGE
        results = ROOT / "results"
        local = [*results.glob("*/result.json"), *results.glob("run-*/*/result.json")]
        local.sort(key=lambda p: (p.stat().st_mtime_ns, str(p)), reverse=True)
        paths.extend((p, False) for p in local)

    # Explicit selections come first, followed by local runs from newest to oldest
    selected = {}
    for path, explicit in paths:
        try:
            record = read_result(path)
        except (ValueError, OSError) as error:
            if explicit or not fill_missing:
                raise
            print(f"Skipping {path}: {error}", file=sys.stderr)
            continue
        if image_name is None:
            image_name = record["image"]
        if image_name != record["image"]:
            if explicit:
                raise ValueError(f"{path}: boot image filename differs from the other selected image")
            continue
        platform = record["platform"]
        if platform == "gem5":
            wanted = gem5_profile
            if not wanted and not explicit and not fill_missing:
                wanted = "dora"
            if wanted and record.get("profile", "original") != wanted:
                if explicit:
                    raise ValueError(f"{path}: expected gem5 profile {wanted}")
                continue
        if platform in selected:
            if explicit:
                raise ValueError(f"Select one explicit run for {platform}")
            continue
        selected[platform] = (record, path.resolve())
    if not selected:
        raise ValueError("No completed runs for the selected image")
    return image_name, selected


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--image", type=Path, help="select runs for this ELF (default: linux_boot_standalone_measure.bin)")
    parser.add_argument("--gem5-profile", choices=("original", "dora"), help="select the gem5 profile (automatic selection defaults to dora)")
    parser.add_argument("--csv", action="store_true", help="print comma-separated output")
    parser.add_argument("runs", nargs="*", type=Path, help="explicit run directories or result.json files (one per platform)")
    args = parser.parse_args()
    image_name, selected = select_runs(args.runs, args.image, args.gem5_profile)
    if not args.csv:
        print(f"Boot image  {image_name}")
        print(f"{'Platform':<10} {'Target cycles':>16} {'Elapsed seconds':>18} {'DORA speedup':>15}  Run")
    else:
        writer = csv.writer(sys.stdout)
        writer.writerow(("platform", "image", "target_cycles", "elapsed_seconds", "dora_speedup", "result"))
    dora_seconds = selected["dora"][0]["elapsed_seconds"] if "dora" in selected else None
    for name in PLATFORMS:
        if name not in selected:
            if not args.csv:
                print(f"{name:<10} {'(no selected result)':>35}")
            continue
        record, path = selected[name]
        cycles, seconds = record["target_cycles"], record["elapsed_seconds"]
        speedup = seconds / dora_seconds if dora_seconds is not None else None
        if args.csv:
            writer.writerow((name, image_name, cycles, seconds, speedup, path))
        else:
            ratio = f"{speedup:,.2f}x" if speedup is not None else "—"
            print(f"{name:<10} {cycles:>16,d} {seconds:>18.9f} {ratio:>15}  {path.parent.name}")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError) as error:
        sys.exit(str(error))
