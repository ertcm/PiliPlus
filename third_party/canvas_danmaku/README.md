# canvas_danmaku for PiliPlus TV

The files in `lib/`, `pubspec.yaml` and `LICENSE` were copied from
[bggRGjQaUbCoE/canvas_danmaku at 23246ac](https://github.com/bggRGjQaUbCoE/canvas_danmaku/tree/23246ac7de8bd6b53426999806dfa80ffd10146c).
They are covered by the [MIT license](LICENSE). The pinned source includes
[PR #20](https://github.com/bggRGjQaUbCoE/canvas_danmaku/pull/20), which
keeps a self-sent fixed comment out of the fallback scroll lanes.

The TV version draws only the visible parts of images at the edges of
the playback HUD. It keeps the original row allocation, speed and timing.
The full-screen controls use a single rectangular region aligned to rows.
Animation ticks invalidate the active painters directly. After a resize,
discarded tracks release their image handles. Row counts, hit tests, and
fixed/scroll fallback handle transitional zero-size surfaces. Long and
rotated text retains logical dimensions with a reduced texture scale.
The application resolves this package by path and keeps its license in the
Flutter license bundle.

## TV rendering

The [blbl-up player](https://github.com/MyMaskKing/blbl-up/blob/7bb39bd5affe6227167d75e627cf1c616f55e225/app/src/main/java/blbl/cat3399/feature/player/danmaku/DanmakuPlayer.kt)
and [MyBili engine](https://github.com/chenyyoung/bilibili-MyTVB/blob/9dc5668c2d00f78c546c6eea133533b5edeeeb32/app/src/main/java/com/tutu/myblbl/feature/player/danmaku/DanmakuEngine.kt)
informed the design. The implementation uses Flutter's ticker and canvas.
Every moving line gets the same microsecond timestamp for a frame. Painters
draw directly into the framework display list. The TV player applies opacity
to each image, so intersecting lines in massive mode can look more opaque
where they overlap. The special animation's own alpha still applies.

A per-screen LRU keeps at most 128 raster handles and 1,048,576 pixels
(about 4 MiB of RGBA pixels before allocator overhead). Visible items hold
independent handles. Changing typography, seeking with clear(), receiving
a memory pressure notification, or disposing the screen clears the cache.
It holds neither message IDs nor authors. Self-sent and scripted messages
bypass the LRU. The same collision checks apply on hits and misses.

### Reproducing the microbenchmark

Run `flutter test --no-pub tool/tv_danmaku_bench.dart` from the application
root with the test dependencies resolved. Compare the same harness against
the vendored library from `tv-v2.2.1-17` and this version. Alternate builds
in the order old, new, new, old. The following are the two run medians per
version on Windows, in microseconds. Each admission test samples 60 batches
after warmup. The paint test samples 600 display lists.

| Workload | +17 | Updated |
| --- | --- | --- |
| 31 new strings | 3713 / 3854 | 3841 / 3989 |
| 31 repeated strings after the previous set leaves | 2252 / 2191 | 106 / 130 |
| Record a frame with 60 moving images | 48 / 44 | 30 / 31 |

These figures measure the Dart side of the renderer in a Flutter test
process. They exclude video decoding, GPU completion and actual presentation.
For Android measurements use the separate [frame probe](../../tool/tv_frame_probe.dart)
and [frame statistics tool](../../tool/tv_frame_stats.dart).

### Android TV rendering

TV playback and live rooms send ordinary items in batches to
[the Android renderer](../../android/app/src/main/kotlin/com/example/piliplus/TvDanmaku.kt).
During uninterrupted fullscreen playback, a transparent Android SurfaceView
presents the configured rows directly. Windowed players, dialogs and playback
controls use a Flutter texture backed by the same Android scheduler. Bringing
up the UI does not reserve rows or cut holes around the clock or audience
count. Scripted effects retain the original Flutter painter. A missing
platform channel or a reported rendering error switches subsequent items
to this library for the current route. Users can also select Canvas in
the TV danmaku settings before opening a video.

Run the platform bridge tests in `test/tv_native_danmaku_test.dart`. The
`tvNativeChecks` Gradle task also exercises the Android track scheduler.
`PiliPlusDm` log entries report CPU-side time through buffer submission,
including time spent waiting for a buffer. They do not measure display
presentation. To check visible motion, use an original, variable-frame-rate
screen recording and [track a distinctive comment](../../tool/tv_danmaku_motion.py)
through a short interval. Confirm the match against the footage and compare
repeated positions and jumps separately from timestamp gaps. The Flutter
timings below cover the Canvas path only.

### Android spot check

One complete sample per version was captured on a OnePlus 13T (PLZ110)
with scrcpy running at a maximum of 30 fps, Android 16 and ExoPlayer.
Both runs used the same online video, “中国人不骗洋迪”, at 1×. These are
Flutter frame timings for the 8–39 s playback window. Counts and positions
are sampled per callback batch. The test phone no longer held the offline
fixture used in the earlier performance report.

| Metric | +17 | Updated |
| --- | ---: | ---: |
| Frames | 1825 | 1821 |
| Mean moving comments | 18 | 15 |
| Mean raster time (ms) | 5.71 | 5.70 |
| Raster P95 (ms) | 10.43 | 9.61 |
| Raster P99 (ms) | 17.90 | 12.06 |
| Raster above 16.67 ms | 30 | 3 |
| Frame interval above 25 ms | 10 | 12 |

Density and start conditions differed. The original sample resumed near
5 s and the updated sample was rewound to the start. These observations
do not establish an improvement in presentation cadence. Two original
trials failed in native Flutter code, another updated trial aborted in
Android MediaCodec and a subsequent attempt was interrupted by a SystemUI
crash. Incomplete trials are excluded. The causes remain unresolved.

When updating, compare against the revision above, preserve the local
drawing changes, update this reference, and run the layer and track tests in
`test/tv_danmaku_layer_test.dart` and `test/tv_danmaku_tracks_test.dart`.
