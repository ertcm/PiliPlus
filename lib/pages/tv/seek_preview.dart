part of 'player.dart';

extension _SeekPreview on TvPlayerState {
  void _togglePreview() {
    previewEnabled = !previewEnabled;
    if (tvPref('tv.global', false)) {
      GStorage.setting.put(SettingBoxKey.showSeekPreview, previewEnabled);
    }
    SmartDialog.showToast(previewEnabled ? '已开启缩略图预览' : '已关闭缩略图预览');
    _show();
  }

  Future<VideoShotData?> _shots((String, int) source) async {
    final data = (await VideoHttp.videoshot(
      bvid: source.$1,
      cid: source.$2,
    )).dataOrNull;
    if (data == null ||
        data.image.isEmpty ||
        data.index.isEmpty ||
        data.imgXLen <= 0 ||
        data.imgYLen <= 0 ||
        data.imgXLen > 128 ||
        data.imgYLen > 128) {
      return null;
    }
    return data;
  }

  void _startSeekPreview((String, int) source, int second) {
    if (previewSource != source) {
      _shotSheets.clear();
      previewSource = source;
      previewData = null;
    }
    if (!previewEnabled ||
        video!.isFileSource ||
        source.$1.isEmpty ||
        source.$2 <= 0) {
      return;
    }
    previewSecond = second;
    previewData = _shotRequest.get(source, () => _shots(source));
    previewTimer?.cancel();
    previewTimer = Timer(const Duration(milliseconds: 1650), _clearSeekPreview);
  }

  Widget _seekPreview() => Obx(() {
    final playingSource = (video!.bvid, video!.cid.value);
    final second = previewSecond;
    if (second == null || !_seekCurrent) {
      return const SizedBox.shrink();
    }
    final duration = player.duration.value;
    return FutureBuilder<VideoShotData?>(
      key: ValueKey(playingSource),
      future: previewData,
      builder: (context, snapshot) {
        final data = snapshot.data;
        final tile = data == null
            ? null
            : tvShotTile(
                timestamps: data.index,
                columns: data.imgXLen,
                rows: data.imgYLen,
                sheets: data.image.length,
                second: second,
              );
        final ratio = data != null && data.imgXSize > 0 && data.imgYSize > 0
            ? (data.imgXSize / data.imgYSize).clamp(.5, 2.5)
            : 16 / 9;
        final height = [
          82.0,
          110.0,
          142.0,
        ][tvPref('tv.previewSize', 1).clamp(0, 2)];
        final showFrame =
            tile != null || snapshot.connectionState == ConnectionState.waiting;
        final width = !showFrame ? 114.0 : (height * ratio).clamp(94.0, 240.0);
        final image = tile == null || data == null
            ? null
            : _shotSheet(data, tile, width / height);
        final delta = second - _seekStart;
        return LayoutBuilder(
          builder: (context, bounds) => Align(
            alignment: Alignment.bottomLeft,
            child: Padding(
              padding: EdgeInsets.only(
                left: tvPreviewLeft(
                  bounds.maxWidth,
                  width + 4,
                  second,
                  duration,
                ),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: canvas,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: tvAccent(context), width: 2),
                  boxShadow: const [
                    BoxShadow(color: Colors.black54, blurRadius: 16),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: width,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (showFrame)
                            TvShotWindow(
                              sheet: image ?? 'loading',
                              isCached: image == null
                                  ? null
                                  : () async =>
                                        (await image.obtainCacheStatus(
                                          configuration:
                                              ImageConfiguration.empty,
                                        ))?.tracked ==
                                        true,
                              fast:
                                  _pendingPosition != null &&
                                  (_stepFactor >= 4 ||
                                      _held.isRunning && _stepFactor == 0),
                              position: second,
                              forward: delta == 0 ? _seekDir > 0 : delta > 0,
                              distance: delta == 0
                                  ? null
                                  : '${delta > 0 ? "+" : "−"}${DurationUtils.formatDuration(delta.abs())}',
                              width: width,
                              height: height,
                              frame: (_) =>
                                  tile == null || data == null || image == null
                                  ? const SizedBox.shrink()
                                  : _ShotImage(
                                      image: _shotSheets.track(image),
                                      data: data,
                                      tile: tile,
                                      width: width,
                                      height: height,
                                    ),
                            ),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: Text(
                              DurationUtils.formatDuration(second),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  });
}

ImageProvider? _shotSheet(VideoShotData data, TvShotTile tile, double aspect) {
  var url = data.image[tile.sheet];
  if (url.startsWith('//')) url = 'https:$url';
  url = url.replaceFirst('http://', 'https://');
  final uri = Uri.tryParse(url);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  final decode = tvShotDecodeSize(
    columns: data.imgXLen,
    rows: data.imgYLen,
    aspect: aspect,
  );
  return ResizeImage(
    NetworkImage(url, headers: const {'referer': 'https://www.bilibili.com/'}),
    width: decode.width,
    height: decode.height,
  );
}

class _ShotImage extends StatelessWidget {
  const _ShotImage({
    required this.image,
    required this.data,
    required this.tile,
    required this.width,
    required this.height,
  });

  final ImageProvider image;
  final VideoShotData data;
  final TvShotTile tile;
  final double width, height;

  @override
  Widget build(BuildContext context) {
    // Crop using the sheet's own coordinate system. The same decoded image
    // serves adjacent positions and subsequent seeks.
    return Image(
      image: image,
      key: ValueKey(image),
      width: width * data.imgXLen,
      height: height * data.imgYLen,
      fit: BoxFit.fill,
      filterQuality: FilterQuality.medium,
      frameBuilder: (_, image, frame, _) => frame == null
          ? const SizedBox.shrink()
          : SizedBox(
              width: width,
              height: height,
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  Positioned(
                    left: -tile.x * width,
                    top: -tile.y * height,
                    child: image,
                  ),
                ],
              ),
            ),
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
  }
}
