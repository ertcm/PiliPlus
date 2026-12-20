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

When updating, compare against the revision above, preserve the local
drawing changes, update this reference, and run the layer and track tests in
`test/tv_danmaku_layer_test.dart` and `test/tv_danmaku_tracks_test.dart`.
