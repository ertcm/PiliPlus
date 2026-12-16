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
    try {
      final data = (await VideoHttp.videoshot(
        bvid: source.$1,
        cid: source.$2,
      )).dataOrNull;
      if (data != null && data.image.isNotEmpty && data.index.isNotEmpty) {
        return data;
      }
    } catch (_) {
      // A failed preview must not delay or cancel the actual seek.
      if (mounted && previewSource == source) previewData = null;
    }
    return null;
  }

  void _startSeekPreview((String, int) source, int second) {
    if (previewSource != source) {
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
    previewData ??= _shots(source);
    previewTimer?.cancel();
    previewTimer = Timer(const Duration(milliseconds: 1650), _clearSeekPreview);
  }

  Widget _seekPreview() => Obx(() {
    final playingSource = (video!.bvid, video!.cid.value);
    final second = previewSecond;
    if (second == null || playingSource != previewSource) {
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
        final height = [82.0, 110.0, 142.0][tvPref('tv.previewSize', 1)];
        final width = tile == null
            ? 114.0
            : (height * ratio).clamp(94.0, 240.0);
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
                          if (tile != null && data != null)
                            _ShotImage(
                              data: data,
                              tile: tile,
                              width: width,
                              height: height,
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

class _ShotImage extends StatelessWidget {
  const _ShotImage({
    required this.data,
    required this.tile,
    required this.width,
    required this.height,
  });

  final VideoShotData data;
  final TvShotTile tile;
  final double width, height;

  @override
  Widget build(BuildContext context) {
    var url = data.image[tile.sheet];
    if (url.startsWith('//')) url = 'https:$url';
    url = url.replaceFirst('http://', 'https://');
    if (!url.startsWith('https://')) return const SizedBox.shrink();
    // Crop the sprite in the image's coordinate system. Flutter's image cache
    // shares the decoded sheet between adjacent positions and repeated seeks.
    return Image.network(
      url,
      key: ValueKey(url),
      headers: const {'referer': 'https://www.bilibili.com/'},
      cacheWidth: (data.imgXLen * 170).clamp(1, 1920),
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
