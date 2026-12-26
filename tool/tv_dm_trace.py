# Copyright (c) 2026 ertcm
# SPDX-License-Identifier: LicenseRef-MITNC-1.0 (see ../LICENSE-MITNC)
"""Compare moving danmaku submissions with and without player controls.

Reads local PiliPlus-DM logs. Only prints known counters, never raw log lines.
Submission rate is not the number of distinct frames seen on the display.
"""
import argparse
from collections import defaultdict
from dataclasses import dataclass
from pathlib import Path
import re


@dataclass
class Sample:
    ms: int = 0
    frames: int = 0
    long_gaps: int = 0
    longest_us: int = 0
    lock_us: int = 0
    draw_us: int = 0
    post_us: int = 0

    def add(self, row):
        n = row["frames"]
        self.frames += n
        self.ms += row["spanMs"]
        self.long_gaps += row["gap50"]
        self.longest_us = max(self.longest_us, row["maxGapUs"])
        # The log stores per-batch means. Weight them by submitted frames.
        self.lock_us += n * row["lockUs"]
        self.draw_us += n * row["drawUs"]
        self.post_us += n * row["postUs"]

    def describe(self):
        costs = "/".join(f"{us / self.frames / 1000:.2f}"
                         for us in (self.lock_us, self.draw_us, self.post_us))
        return (f"{self.ms / 1000:.1f}s  {1000 * self.frames / self.ms:.1f}/s  "
                f">50ms {self.long_gaps}/{self.frames}  "
                f"max {self.longest_us / 1000:.1f}ms  lock/draw/post {costs}ms")


_COUNTER = re.compile(r"\b(\w+)=(\d{1,18})(?=\s|$)")
_SEGMENT = re.compile(r"^(\d{1,18}) segment part=(\d{1,9}) ms=(\d{1,18}) "
                      r"result=(ok|timeout|failed) rows=(\d{1,9})(?=\s|$)")
_WEB = re.compile(r"^(\d{1,18}) segmentWeb part=(\d{1,9}) status=(-?\d{1,3}) "
                  r"bytes=(\d{1,12}) text=(true|false)(?: encoding=(gzip|br|identity|other))?(?=\s|$)")
_REQUIRED = {"dm", "spanMs", "frames", "movingPeak", "direct", "gap50",
             "maxGapUs", "lockUs", "drawUs", "postUs"}


def summarize(lines, timeline=False):
    totals = defaultdict(Sample)
    phases = []
    latest = {}
    skips = invalid = misses = fallbacks = 0
    parts = timeouts = failed = empty = slowest = web = 0
    web_responses = web_text = web_errors = 0
    playing = buffering = no_frames = buffered = 0
    current = {}
    for line in lines:
        if not line[:1].isdigit():
            continue
        if " segmentFallback " in line:
            web += int("route=web" in line)
            continue
        if " segmentWeb " in line:
            response = _WEB.match(line)
            if response:
                when, index, status, size, text, coding = response.groups()
                web_responses += 1
                web_text += text == "true"
                web_errors += status != "200"
                if timeline:
                    suffix = f" encoding={coding}" if coding else ""
                    print(f"web t={when}ms part={index} status={status} bytes={size} text={text}{suffix}")
            continue
        if " segment " in line:
            segment = _SEGMENT.match(line)
            if segment:
                when, index, ms, result, rows = segment.groups()
                parts += 1
                timeouts += result == "timeout"
                failed += result == "failed"
                empty += result == "ok" and int(rows) == 0
                slowest = max(slowest, int(ms))
                if timeline:
                    print(f"segment t={when}ms part={index} {result} rows={rows} load={ms}ms")
            continue
        if " video playing=" in line:
            # These are periodic samples. Buffer duration cannot be inferred
            # from a count because a busy player can delay the next report.
            row = dict(_COUNTER.findall(line))
            if " playing=true " in line and "fps" in row:
                playing += 1
                no_frames += int(row["fps"]) == 0
            elif " buffering=true " in line and " requested=true " in line:
                buffering += 1
                buffered += int(row.get("aheadMs", 0)) >= 5000
            continue
        if " dm=" not in line:
            continue
        fields = {k: int(v) for k, v in _COUNTER.findall(line)}
        if "dm" not in fields:
            continue
        layer = fields["dm"]
        misses += int("canvasMiss" in fields)
        fallbacks += int("fallback=texture" in line)
        if "scrollIn" in fields and {"active", "exited", "removed"} <= fields.keys():
            latest[layer] = tuple(fields[k] for k in ("scrollIn", "active", "exited", "removed"))
        if "spanMs=" not in line:
            if any(key in line for key in (" paused=", " foreground=", " clear ", " surface=", " close ")):
                current.pop(layer, None)
            continue
        if not _REQUIRED <= fields.keys() or fields["direct"] > fields["frames"]:
            invalid += 1
            continue
        hud = "shown" if "hud=true" in line else "hidden" if "hud=false" in line else None
        if hud is None:
            invalid += 1
            continue
        mode = ("texture" if not fields["direct"] else
                "surface" if fields["direct"] == fields["frames"] else "mixed")
        key = (layer, hud, mode)
        if timeline and (layer not in current or current[layer][0] != key):
            current[layer] = (key, Sample())
            phases.append(current[layer])
        # Ignore isolated redraws, empty lanes and short transition fragments.
        if fields["spanMs"] < 500 or fields["frames"] < 2 or not fields["movingPeak"]:
            skips += 1
            continue
        totals[key].add(fields)
        if timeline:
            current[layer][1].add(fields)
    if timeline:
        for i, (key, sample) in enumerate(phases):
            if sample.frames:
                print("phase", i + 1, *key, sample.describe())
    for key, sample in sorted(totals.items()):
        print("layer", *key, sample.describe())
    for layer, (entered, active, exited, removed) in sorted(latest.items()):
        print(f"layer {layer}  scrollIn={entered} active={active} exited={exited} "
              f"removed={removed} unaccounted={entered - active - exited - removed}")
    print(f"canvasMiss={misses} textureFallback={fallbacks} skipped={skips} incomplete={invalid}")
    if parts or web:
        print(f"segments={parts} timeout={timeouts} failed={failed} empty={empty} "
              f"slowest={slowest}ms webFallbacks={web}")
    if web_responses:
        print(f"webResponses={web_responses} non200={web_errors} textResponses={web_text}")
    if playing or buffering:
        print(f"videoSamples playing={playing} zeroFps={no_frames} "
              f"buffering={buffering} aheadAtLeast5s={buffered}")
    if not totals:
        print("No complete moving intervals. Play a video with scrolling comments for longer.")
    return totals


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=Path, nargs="+")
    parser.add_argument("--timeline", action="store_true", help="Show consecutive control states")
    args = parser.parse_args()
    for i, path in enumerate(args.log, 1):
        print(f"Report {i}")
        with path.open(encoding="utf-8-sig", errors="replace") as file:
            summarize(file, args.timeline)


if __name__ == "__main__":
    main()
