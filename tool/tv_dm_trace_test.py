# Copyright (c) 2026 ertcm
# SPDX-License-Identifier: LicenseRef-MITNC-1.0 (see ../LICENSE-MITNC)
"""Run with python tool/tv_dm_trace_test.py to check the local DM reader."""
from contextlib import redirect_stdout
from io import StringIO
import unittest

from tv_dm_trace import summarize


class TraceTest(unittest.TestCase):
    def report(self, lines):
        output = StringIO()
        with redirect_stdout(output):
            totals = summarize(lines, timeline=True)
        return totals, output.getvalue()

    def test_control_transitions_and_weighted_costs(self):
        row = ("dm=2 hud=true spanMs=1000 frames=25 direct=25 movingPeak=3 "
               "lockUs=1000 drawUs=350 postUs=2100 gap50=2 maxGapUs=80000")
        totals, out = self.report([
            "1000 " + row,
            "1001 dm=2 foreground=false hud=false",
            "3020 " + row.replace("true", "false").replace("direct=25", "direct=0"),
            "4020 " + row.replace("=25", "=50").replace("lockUs=1000", "lockUs=4000"),
            "4100 dm=2 hud=true spanMs=80 frames=4 direct=4 movingPeak=2",
            "4200 " + row.replace("=25", "=1"),
            "5200 " + row.replace("movingPeak=3", "movingPeak=0"),
            "5500 dm=2 scrollIn=30 active=10 exited=16 removed=4",
        ])
        self.assertEqual(totals[2, "shown", "surface"].frames, 75)
        self.assertEqual(totals[2, "hidden", "texture"].frames, 25)
        self.assertEqual(out.count("phase "), 3)
        self.assertIn("3.00/0.35/2.10ms", out)
        self.assertIn("37.5/s", out)
        self.assertIn("unaccounted=0", out)
        self.assertIn("skipped=2 incomplete=1", out)

    def test_network_outcomes_are_distinct_from_empty_segments(self):
        totals, out = self.report([
            "20 segment part=1 ms=10 result=ok rows=0",
            "71 segment part=2 ms=50 result=failed rows=0",
            "4512 segmentFallback part=2 route=web",
            "4970 segmentWeb part=2 status=200 bytes=1101 text=false encoding=gzip",
            "5081 segmentWeb part=2 status=400 bytes=672 text=true",
            "5188 segmentWeb part=2 status=-1 bytes=0 text=false",
            "5189 segmentWeb part=2 status=200 bytes=PRIVATE text=false",
            "12100 segment part=2 ms=10001 result=timeout rows=0",
            "24000 segment part=2 ms=115 result=ok rows=100",
            "24800 segment part=2 ms=150 result=ok rows=bad",
            "25000 segment part=2 ms=150 result=PRIVATE rows=0",
            "25033 dm=2 close error=PRIVATE",
        ])
        self.assertFalse(totals)
        self.assertNotIn("PRIVATE", out)
        self.assertIn("segments=4 timeout=1 failed=1 empty=1 slowest=10001ms", out)
        self.assertIn("webFallbacks=1", out)
        self.assertIn("webResponses=3 non200=2 textResponses=1", out)
        self.assertIn("encoding=gzip", out)

    def test_video_samples_exclude_user_pauses(self):
        _, out = self.report([
            "1 video playing=false buffering=true requested=true aheadMs=5000",
            "2 video playing=false buffering=true requested=true aheadMs=4999",
            "3 video playing=false buffering=true requested=false aheadMs=6000",
            "4 video playing=true buffering=false fps=0 decoder=PRIVATE",
            "5 video playing=true buffering=false fps=24",
            "6 video playing=false buffering=false fps=0",
        ])
        self.assertIn("playing=2 zeroFps=1 buffering=2 aheadAtLeast5s=1", out)
        self.assertNotIn("PRIVATE", out)


if __name__ == "__main__":
    unittest.main()
