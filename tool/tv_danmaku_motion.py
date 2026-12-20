# Copyright (c) 2026 ertcm
# SPDX-License-Identifier: LicenseRef-MITNC-1.0 (see ../LICENSE-MITNC)
"""Measure one visible moving comment in a short Android screen recording.

Requires numpy, ffmpeg and ffprobe. Select a distinctive line with a sharp
outline, then check the first/last tracked frames visually. Example for a
1560x720 capture, starting at 2.95 seconds with a 114x40 text box:

python tool/tv_danmaku_motion.py recording.mp4 2.95 1282 134 114 40 4.97

Positions are measured on decoded source frames, never a resampled FPS grid.
The display and recorder can both contribute to gaps between timestamps.
"""
import argparse
import json
import subprocess

import numpy as np


def edges(gray):
    # Emphasize strokes and their outlines over the changing video background.
    v = gray.astype(np.float32)
    return np.clip(v[:, 1:-1] * 2 - v[:, :-2] - v[:, 2:], -150, 150)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("clip")
    parser.add_argument("start", type=float)
    for name in ("x", "y", "width", "height"):
        parser.add_argument(name, type=int)
    parser.add_argument("seconds", type=float)
    parser.add_argument("--hz", type=float, default=60)
    parser.add_argument("--csv")
    args = parser.parse_args()
    data = json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-select_streams", "v:0", "-show_frames",
        "-show_entries", "stream=width,height:frame=best_effort_timestamp_time",
        "-of", "json", args.clip,
    ]))
    video = data["streams"][0]
    width = video["width"]
    x, w, h = args.x, args.width, args.height
    if (min(args.start, x, args.y) < 0 or min(w, h) < 4 or x + w > width - 2
            or args.y + h > video["height"] or args.seconds <= 0 or args.hz <= 0):
        parser.error("Check ROI, start time, duration and refresh rate")
    times = np.array([float(f["best_effort_timestamp_time"]) for f in data["frames"]])
    times -= times[0]
    ids = np.flatnonzero((times >= args.start) & (times < args.start + args.seconds))
    if len(ids) < 3:
        parser.error("Choose a longer interval within the recording")
    filters = (f"trim=start_frame={ids[0]}:end_frame={ids[-1]+1},"
               f"format=gray,crop={width}:{h}:0:{args.y},setpts=PTS-STARTPTS")
    raw = subprocess.check_output([
        "ffmpeg", "-v", "error", "-noautorotate", "-i", args.clip, "-map", "0:v:0",
        "-vf", filters, "-fps_mode", "passthrough", "-enc_time_base", "1:90000",
        "-f", "rawvideo", "-",
    ])
    frames = np.frombuffer(raw, np.uint8).reshape(len(ids), h, width)
    trace = []
    for i, frame in zip(ids, frames):
        z = edges(frame)
        if not trace:
            template = z[:, x:x+w].copy()
            template *= np.minimum(1, np.abs(template) / 60)
            energy = np.sum(template**2)
            if energy < 1:
                parser.error("No visible strokes in the initial box")
        left, right = max(x - 48, 0), min(x + 6, width - 2 - w)
        windows = np.lib.stride_tricks.sliding_window_view(z[:, left:right+w], w, axis=1)
        scores = np.einsum("ijk,ik->j", windows, template) / np.sqrt(
            energy * np.einsum("ijk,ijk->j", windows, windows) + 1e-9)
        j = np.argmax(scores)
        if scores[j] < .25:
            print(f"Tracking lost at {times[i]:.4f}s. Verify the selected text and shorten the window.")
            break
        x = left + j
        offset = 0
        if 0 < j < len(scores) - 1:
            a, b, c = scores[j-1:j+2]
            offset = .5 * (a-c) / (a+c-2*b + 1e-9)
        trace.append((i, times[i], x + offset, scores[j]))
        if x < 30:
            break
    if len(trace) < 3:
        parser.error("Not enough matches")
    if args.csv:
        np.savetxt(args.csv, trace, fmt=["%d", "%.6f", "%.3f", "%.3f"],
                   delimiter=",", header="frame,time,x,match")
    _, t, pos, score = np.array(trace).T
    dt = np.diff(t)
    dx = -np.diff(pos)
    speed = np.polyfit(t, -pos, 1)[0]
    step = speed / args.hz
    if step < 1:
        parser.error("Select a moving comment with at least one pixel of travel per refresh")
    gaps = dt > 1.5 / args.hz
    stalls = np.abs(dx) < .7
    jumps = dx > 1.5 * step
    print(f"{t[0]:.4f}–{t[-1]:.4f}s, {len(dt)} intervals, {speed:.2f} px/s, "
          f"match min/median {min(score):.2f}/{np.median(score):.2f}")
    print(f"Timestamp gaps {gaps.sum()}, repeated positions {stalls.sum()}, "
          f"large steps {jumps.sum()}, large steps without a gap {(jumps & ~gaps).sum()}")
    for i in np.flatnonzero(stalls | (jumps & ~gaps))[:8]:
        print(f"{t[i]:.4f}s  {dt[i]*1000:.2f} ms  {dx[i]:+.2f} px")


if __name__ == "__main__":
    main()
