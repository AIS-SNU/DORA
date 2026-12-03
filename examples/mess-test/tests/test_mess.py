"""Regression checks for native 32 B acquisition and complete-window accounting."""
import contextlib
import csv
import io
import sys
import struct
from unittest.mock import Mock, patch
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts" / "steps"))

import mess
from mess_ctrl import PAUSE_FRAC_SCALE, parse_int_list, parse_pause, parse_pause_list


class MessTest(unittest.TestCase):
    def test_parse_int_list_accepts_decimal_and_hex(self):
        self.assertEqual(parse_int_list("100, 50,0x10, 0"), [100, 50, 16, 0])

    def test_parse_pause_accepts_decimal_fraction(self):
        self.assertEqual(parse_pause("4"), (4, 0))
        self.assertEqual(parse_pause("0x10"), (16, 0))
        self.assertEqual(parse_pause("0.25"), (0, PAUSE_FRAC_SCALE // 4))
        self.assertEqual(parse_pause("1.5"), (1, PAUSE_FRAC_SCALE // 2))
        self.assertEqual(
            parse_pause_list("1,0.5,0.25"),
            [(1, 0), (0, PAUSE_FRAC_SCALE // 2), (0, PAUSE_FRAC_SCALE // 4)],
        )

    def test_capture_uses_every_sample_across_pages(self):
        mmio = Mock()
        page = 0

        def select_page(offset, value):
            nonlocal page
            self.assertEqual(offset, mess.REG_SAMPLE_PAGE)
            page = value

        def read_page(offset, size):
            self.assertEqual(offset, 0x800)
            start = page * 256
            return b"".join(struct.pack("<Q", value) for value in values[start:start + size // 8])

        mmio.write32.side_effect = select_page
        mmio.read_block.side_effect = read_page
        for values in [[5], [4, 9], [3, 3, 1 << 40], [11] * 256 + [1 << 40], list(range(16384))]:
            self.assertEqual(mess.read_latency_samples(mmio, len(values)), values)

    def test_host_trims_each_metric_and_pools_all_probes_for_p50(self):
        samples = [(1, 1, 13), (2, 2, 20), (3, 3, 30), (40, 40, 40), (50, 50, 50)]
        cycles = [300, 200, 150, 250, 600]
        runner = Mock()
        runner.read32.side_effect = {mess.REG_MAGIC: mess.MAGIC, mess.REG_SAMPLE_DEPTH: 16384}.__getitem__
        runner.status.return_value = 0
        runner.wait_done.return_value = 2
        runner.read64.side_effect = [val for cyc, trial in zip(cycles, samples)
                                     for val in (3, cyc, sum(trial), 0, 0)]
        capture = io.StringIO()
        with patch.object(mess, "QdmaMmio"), patch.object(mess, "MessRunner", return_value=runner), \
             patch.object(mess, "read_latency_samples", side_effect=samples), \
             contextlib.redirect_stdout(capture), contextlib.redirect_stderr(io.StringIO()):
            mess.main(["sweep", "--device", "fake", "--probes", "3", "--nops", "0"])
        row, = csv.DictReader(io.StringIO(capture.getvalue()))
        self.assertEqual(runner.wait_done.call_count, 5)
        self.assertEqual((row["repeat_count"], row["selected_repeat_count"], row["probes"]), ("5", "3", "15"))
        self.assertEqual(int(row["cycles"]), sum(cycles))
        self.assertEqual(float(row["p50_latency_cycles"]), 20)
        self.assertEqual(float(row["mean_latency_cycles"]), (8 + 12 + 40) / 3)
        expected_bw = sum(96 / (c * 0.375) for c in (200, 250, 300)) / 3
        self.assertAlmostEqual(float(row["model_bandwidth_gbs"]), expected_bw)

    def test_actual_mix_and_completed_probe_bytes(self):
        row = mess.make_row(50, 1, 250, 2, 45, 6, 2)
        self.assertEqual(row["mean_latency_ns"], 225)
        self.assertEqual(row["bandwidth_gbs"], 0.128)
        self.assertEqual(row["total_read_pct"], 80)
        self.assertEqual(row["bg_read_pct"], 75)

    def test_probe_wait_and_lpddr_timebase(self):
        fast = mess.make_row(50, 1, 100, 2, 80, 6, 2)
        stalled = mess.make_row(50, 1, 160, 2, 80, 6, 2)
        self.assertEqual(fast["model_probe_loop_ns"], 18.75)
        self.assertEqual(stalled["model_probe_loop_ns"], 30)
        self.assertEqual(stalled["model_accepted_latency_ns"], fast["model_accepted_latency_ns"])
        self.assertEqual(stalled["model_accepted_latency_ns"], 15)
        self.assertAlmostEqual(stalled["model_bandwidth_gbs"], 320 / 60)
        self.assertEqual(stalled["model_probe_loop_ns"] - stalled["model_accepted_latency_ns"], 15)

    def test_baseline_is_measured_once(self):
        points = mess.sweep_points([50, 90], [100, 0, 1])
        self.assertEqual(list(points), [(100, 0), (50, 100), (50, 1), (90, 100), (90, 1)])

    def test_default_and_quick_sweeps_measure_all_figure10a_ratios(self):
        ratios = (100, 95, 90, 85, 80, 75, 70, 65, 60)
        for options, nops in [([], mess.NOPS), (["--quick"], mess.QUICK_NOPS)]:
            with self.subTest(options=options), patch.object(mess, "hardware_rows") as acquire, patch.object(mess, "write_csv"), contextlib.redirect_stderr(io.StringIO()):
                mess.main(["sweep", "--device", "unused", *options])
                args, points = acquire.call_args.args
                self.assertEqual(points, [(100, 0)] + [(pct, nop) for pct in ratios for nop in nops])
                self.assertIn(1, nops)
                self.assertEqual((args.repeats, args.warmup_cycles, args.probes), (1, 1000, 256) if options else (5, 200000, 16384))

    def test_plot_keeps_each_load_and_expands_to_fit_measurements(self):
        from matplotlib.figure import Figure

        rows = [mess.make_row(100, 0, 500, 1, 230, 0, 0, p50_cycles=230),
                mess.make_row(60, 4, 500, 1, 240, 10, 0, p50_cycles=240),
                mess.make_row(60, 1, 500, 1, 440, 200, 0, p50_cycles=440)]
        with patch.object(Figure, "savefig", autospec=True) as save:
            mess.plot_rows(rows, Path("curve.png"), latency="both")
        self.assertEqual([call.args[1].name for call in save.call_args_list], ["curve_mean.png", "curve_p50.png"])
        for call in save.call_args_list:
            fig = call.args[0]
            ax, = fig.axes
            self.assertEqual(ax.get_title(), "")
            self.assertEqual([item.get_text() for item in fig.legends[0].get_texts()], ["60%"])
            self.assertEqual(list(ax.lines[0].get_ydata()), [165, 90])
            self.assertGreaterEqual(ax.get_ylim()[1], 165)
            self.assertGreaterEqual(ax.get_xlim()[1], rows[2]["model_bandwidth_gbs"])

    def test_figure10a_keeps_high_load_points_and_only_measured_paper_ratios(self):
        from matplotlib.figure import Figure

        rows = [mess.make_row(pct, nop, 500, 1, 230, 0 if nop == 0 else 20, 0, p50_cycles=p50)
                for pct, nop, p50 in [(100, 0, 240), (55, 1, 250), (65, 4, 260), (65, 1, 280), (100, 1, 270)]]
        with patch.object(Figure, "savefig", autospec=True) as save:
            mess.plot_rows(rows, Path("curve.png"), figure10a=True)
        fig = save.call_args.args[0]
        ax, = fig.axes
        self.assertEqual(ax.get_xlim(), (0, 30))
        self.assertEqual(ax.get_ylim(), (80, 150))
        self.assertEqual([item.get_text() for item in fig.legends[0].get_texts()], ["100%", "65%"])
        self.assertEqual(list(ax.lines[0].get_ydata()), [270 * 0.375])
        self.assertEqual(list(ax.lines[1].get_ydata()), [280 * 0.375, 260 * 0.375])

    def test_fractional_stream_intervals(self):
        intervals = mess.parse_nops("2,1.875,1.5,1,0")
        self.assertEqual([mess.nop_registers(n) for n in intervals],
                         [(2, 0), (1, 57344), (1, 32768), (1, 0), (0, 0)])
        self.assertEqual(list(mess.sweep_points([50], intervals)),
                         [(100, 0), (50, 2), (50, 1.875), (50, 1.5), (50, 1)])
        with self.assertRaises(ValueError):
            list(mess.sweep_points([50], [0.5]))

    def test_csv_keeps_raw_counters_and_metadata(self):
        row = mess.make_row(100, 0, 400, 10, 390, 0, 0)
        row["source"] = "test"
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "output.csv"
            mess.write_csv([row], path)
            with path.open(newline="") as stream:
                saved, = csv.DictReader(stream)
            self.assertEqual(saved["latency_sum"], "390")
            self.assertEqual(saved["source"], "test")
            self.assertEqual(saved["bg_read_pct"], "")

    def test_host_sweep_reads_full_width_samples_and_writes_both_statistics(self):
        with tempfile.TemporaryDirectory() as directory:
            device = Path(directory) / "registers"
            output = Path(directory) / "curve.csv"
            registers = bytearray(4096)
            latencies = (20, 25, 26, (1 << 32) + 99)
            total = sum(latencies)
            struct.pack_into("<I", registers, mess.REG_MAGIC, mess.MAGIC)
            struct.pack_into("<I", registers, mess.REG_SAMPLE_DEPTH, 16384)
            struct.pack_into("<I", registers, 0x004, 2)
            struct.pack_into("<QQQ", registers, mess.REG_RES_CYCLES_LO, total + 8, 4, total)
            struct.pack_into("<4Q", registers, mess.SAMPLE_WINDOW, *latencies)
            device.write_bytes(registers)
            with contextlib.redirect_stderr(io.StringIO()):
                mess.main(["sweep", "--device", str(device), "--out", str(output),
                             "--read-percents", "100", "--nops", "0", "--probes", "4"])
            with output.open() as stream:
                row, = csv.DictReader(stream)
            self.assertEqual(float(row["mean_latency_cycles"]), total / 4)
            self.assertEqual(float(row["p50_latency_cycles"]), 25.5)
            self.assertEqual(float(row["model_p50_latency_ns"]), 25.5 * 0.375)

    def test_p50_checks_capacity_before_starting(self):
        for depth, message in [(0, "rebuild"), (2, "at most 2")]:
            with tempfile.TemporaryDirectory() as directory:
                device = Path(directory) / "registers"
                registers = bytearray(4096)
                struct.pack_into("<I", registers, mess.REG_MAGIC, mess.MAGIC)
                struct.pack_into("<I", registers, mess.REG_SAMPLE_DEPTH, depth)
                device.write_bytes(registers)
                with self.assertRaisesRegex((RuntimeError, ValueError), message):
                    mess.main(["sweep", "--probes", "3", "--device", str(device)])
                self.assertEqual(device.read_bytes(), registers)

    def test_wrong_bitstream_cannot_be_started(self):
        # A regular file exercises the same aligned seek/read/write path as QDMA.
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "wrong-registers"
            initial = bytearray(4096)
            initial[mess.REG_MAGIC:mess.REG_MAGIC + 4] = (0x4D533332).to_bytes(4, "little")
            path.write_bytes(initial)
            with self.assertRaisesRegex(RuntimeError, "magic"):
                with contextlib.redirect_stdout(None):
                    mess.main(["sweep", "--quick", "--device", str(path)])
            self.assertEqual(path.read_bytes(), initial)


if __name__ == "__main__":
    unittest.main()
