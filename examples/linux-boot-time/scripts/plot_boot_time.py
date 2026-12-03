#!/usr/bin/env python3
"""Plot Linux boot elapsed times in the format of Figure 10(b)."""
import argparse
import math
import os
from pathlib import Path
import sys

from steps.compare import DEFAULT_IMAGE, ROOT, select_runs

PLATFORMS = {
    "verilator": ("Verilator", "#f2f2f2"),
    "gem5": ("gem5 +\nRamulator", "#b3b3b3"),
    "dora": ("DORA\n(ours)", "#af2a2c"),
}

# Figure 10(b), raw_data/linux_boottime.csv, for linux_boot_standalone_measure.bin
SAVED_BASELINE_SECONDS = {"verilator": 437426.852628, "gem5": 13773.874357}


def duration_label(platform, seconds):
    if platform == "dora":
        return f"{seconds:,.0f} s" if seconds >= 1 else f"{seconds:.2g} s"
    for unit, scale in (("days", 86400), ("hours", 3600), ("min", 60)):
        if seconds >= scale:
            return f"{seconds / scale:.1f} {unit}"
    return f"{seconds:.1f} s"


def plot_boot_time(elapsed, output):
    os.environ.setdefault("MPLCONFIGDIR", str(ROOT / "build" / "matplotlib"))
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    from matplotlib import font_manager
    from matplotlib.ticker import LogLocator, NullFormatter
    from matplotlib.transforms import ScaledTranslation

    installed = {font.name for font in font_manager.fontManager.ttflist}
    label_font = next((name for name in ("Tahoma", "Liberation Sans") if name in installed), "DejaVu Sans")
    caption_family = next((name for name in ("Times New Roman", "Liberation Serif") if name in installed), "DejaVu Serif")
    plt.rcParams.update({
        "font.family": label_font, "font.size": 6, "ytick.labelsize": 5.5,
        "axes.linewidth": 0.5, "mathtext.fontset": "custom", "mathtext.rm": label_font,
        "mathtext.it": f"{label_font}:italic", "mathtext.bf": label_font, "mathtext.cal": label_font,
        "pdf.fonttype": 42,
    })

    # Paper panel dimensions in points, including its two-line labels and caption
    width, height = 94.5, 70.866
    fig = plt.figure(figsize=(width / 72, height / 72))
    ax = fig.add_axes((22.54 / width, 25.695 / height, 70.545 / width, 43.754 / height))
    platforms = [name for name in PLATFORMS if name in elapsed]
    seconds = [elapsed[name] for name in platforms]
    labels, colors = zip(*(PLATFORMS[name] for name in platforms))
    positions = range(len(platforms))
    bars = ax.bar(positions, seconds, width=0.5, color=colors,
                  edgecolor="black", linewidth=0.4, zorder=3)
    ax.set_xlim(-0.47, len(platforms) - 0.53)
    ax.set_xticks(positions, labels, fontsize=6,
                  rotation_mode="anchor")

    # The paper spans 1 to 10^7 seconds; extend only for measurements outside that range
    ymin = min(0, 2 * math.floor(math.log10(min(seconds)) / 2))
    if min(seconds) == 10.0 ** ymin:
        ymin -= 2
    ymax = max(7, math.ceil(math.log10(max(seconds))) + 1)
    ax.set_yscale("log")
    ax.set_ylim(10.0 ** ymin, 10.0 ** ymax)
    ax.set_yticks([10.0 ** exponent for exponent in range(ymin, ymax + 1, 2)])
    ax.yaxis.set_minor_locator(LogLocator(base=10, subs=(1,), numticks=15))
    ax.yaxis.set_minor_formatter(NullFormatter())
    ax.set_axisbelow(True)
    ax.grid(axis="y", which="major", color="#d9d9d9", linewidth=0.3)
    ax.set_ylabel("Boot time (s)", labelpad=1.42)
    ax.yaxis.label.set_transform(ax.yaxis.label.get_transform()
                                 + ScaledTranslation(0, -0.08 / 2.54, fig.dpi_scale_trans))
    ax.tick_params(axis="y", which="major", pad=1.13, length=1.98, width=0.57)
    ax.tick_params(axis="y", which="minor", length=1.13, width=0.57)
    ax.tick_params(axis="x", pad=2.27, length=0)
    for spine in ax.spines.values():
        spine.set_zorder(4)

    for platform, bar, value in zip(platforms, bars, seconds):
        ax.annotate(duration_label(platform, value), (bar.get_x() + bar.get_width() / 2, value),
                    xytext=(0, 1.13), textcoords="offset points", ha="center", va="bottom", fontsize=5.5)
    caption_font = font_manager.FontProperties(family=caption_family, size=7)
    fig.text(48.31 / width, 8.504 / height, "(b) Linux boot time", ha="center", va="top",
             fontproperties=caption_font)
    output.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(output, dpi=300)
    plt.close(fig)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--image", type=Path, help="select runs by Linux image filename")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--fast", action="store_true", help="use local measurements and fill missing simulator baselines from Figure 10(b)")
    mode.add_argument("--presaved-baselines", action="store_true", help="use both simulator times from Figure 10(b) and a measured DORA time")
    mode.add_argument("--gem5-profile", choices=("original", "dora"), help="select the gem5 profile (automatic selection defaults to dora)")
    parser.add_argument("--output", type=Path, default=ROOT / "results/linux_boottime.pdf")
    parser.add_argument("runs", nargs="*", type=Path, help="explicit run directories or result.json files")
    args = parser.parse_args()
    use_paper_baselines = args.fast or args.presaved_baselines
    if use_paper_baselines and args.image and args.image.name != DEFAULT_IMAGE:
        parser.error(f"Figure 10(b) baselines require {DEFAULT_IMAGE}")
    image = Path(DEFAULT_IMAGE) if use_paper_baselines else args.image
    image_name, selected = select_runs(args.runs, image, args.gem5_profile, fill_missing=use_paper_baselines)
    elapsed = {name: record["elapsed_seconds"] for name, (record, _) in selected.items()}
    if use_paper_baselines:
        if "dora" not in selected:
            raise ValueError(f"No completed DORA run for {image_name}")
        for platform, (label, _) in PLATFORMS.items():
            label = label.replace("\n", " ")
            if platform in SAVED_BASELINE_SECONDS and (args.presaved_baselines or platform not in selected):
                elapsed[platform] = SAVED_BASELINE_SECONDS[platform]
                print(f"{label}: presaved {elapsed[platform]} s (Figure 10(b))")
            else:
                print(f"{label}: measured {elapsed[platform]} s ({selected[platform][1]})")
    else:
        required = PLATFORMS if args.gem5_profile else ("verilator", "dora")
        missing = [name for name in required if name not in selected]
        if missing:
            raise ValueError(f"Missing completed run for {image_name}: {', '.join(missing)}")
    plot_boot_time(elapsed, args.output)
    print(args.output)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError) as error:
        sys.exit(str(error))
