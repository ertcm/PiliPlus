part of 'player.dart';

extension _PlayerHeader on TvPlayerState {
  int? get _authorId => streaming
      ? live!.ruid
      : intro is UgcIntroController
      ? intro!.videoDetail.value.owner?.mid
      : null;
  bool get _canFollow =>
      tvPref('tv.author', true) &&
      (_authorId ?? 0) > 0 &&
      _authorName != null &&
      _authorId != Accounts.main.mid;

  Widget _authorBar() => Obx(() {
    final name = _authorName;
    final id = _authorId;
    if (name == null || id == null) return const SizedBox.shrink();
    final face = streaming
        ? live!.roomInfoH5.value?.anchorInfo?.baseInfo?.face
        : intro?.videoDetail.value.owner?.face;
    if (streaming && !_checkedAuthors.contains(id) && Accounts.main.isLogin) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _readLiveRelation(id),
      );
    }
    final followed = streaming
        ? liveFollow[id] == true
        : const {1, 2, 6}.contains(
            (intro as UgcIntroController).followStatus.value.attribute,
          );
    final color = tvAccent(context);
    return Row(
      children: [
        GestureDetector(
          onTap: _member,
          child: Container(
            padding: const EdgeInsets.all(1.5),
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white70,
            ),
            child: ClipOval(
              child: SizedBox.square(
                dimension: 34,
                child: TvCover(face, avatar: true),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: GestureDetector(
            onTap: _member,
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                shadows: [Shadow(blurRadius: 5)],
              ),
            ),
          ),
        ),
        if (_canFollow) ...[
          const SizedBox(width: 16),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _quickFollow,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 110),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: authorFocus
                    ? Colors.white
                    : followed
                    ? Colors.black45
                    : color,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: authorFocus ? color : Colors.white30,
                  width: 2,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    followed ? Icons.check : Icons.add,
                    size: 18,
                    color: authorFocus ? Colors.black : Colors.white,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    followed ? '已关注' : '关注',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: authorFocus ? Colors.black : Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  });

  Widget _audienceBadge() => IgnorePointer(
    key: const ValueKey('tv-online-count'),
    child: TvStage(
      child: Align(
        alignment: Alignment.topRight,
        child: Padding(
          padding: const EdgeInsets.only(top: 25, right: 36),
          child: Obx(() {
            if (live case final room?) {
              final active = room.onlineCount.value;
              final watched = room.watchedShow.value;
              return _countLabel(active == null ? watched : '高能观众  $active');
            }
            final ctr = video!;
            final cid = ctr.cid.value;
            if (cid < 1) return const SizedBox.shrink();
            return _VideoAudience(
              key: ValueKey((ctr.bvid, cid)),
              bvid: ctr.bvid,
              cid: cid,
            );
          }),
        ),
      ),
    ),
  );
}

Widget _countLabel(String? label) {
  if (label == null || label.isEmpty) return const SizedBox.shrink();
  return DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xD9212228),
      borderRadius: BorderRadius.circular(18),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.people_alt_outlined, size: 17, color: Colors.white),
          const SizedBox(width: 7),
          Text(
            label,
            style: const TextStyle(fontSize: 14, color: Colors.white),
          ),
        ],
      ),
    ),
  );
}

class _VideoAudience extends StatefulWidget {
  const _VideoAudience({super.key, required this.bvid, required this.cid});
  final String bvid;
  final int cid;
  @override
  State<_VideoAudience> createState() => _VideoAudienceState();
}

class _VideoAudienceState extends State<_VideoAudience> {
  Timer? timer;
  String? count;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _read();
    });
  }

  Future<void> _read() async {
    try {
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
          ModalRoute.of(context)?.isCurrent == false) {
        return;
      }
      final res = await VideoHttp.onlineTotal(
        bvid: widget.bvid,
        cid: widget.cid,
      );
      if (!mounted) return;
      if (res.isSuccess && res.data.isNotEmpty) {
        setState(() => count = '${res.data} 人正在看');
      } else {
        setState(() => count = null);
      }
    } catch (_) {
      if (mounted) setState(() => count = null);
    } finally {
      if (mounted) timer = Timer(const Duration(seconds: 45), _read);
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _countLabel(count);
}
