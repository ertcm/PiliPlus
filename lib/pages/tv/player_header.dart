part of 'player.dart';

extension _PlayerHeader on TvPlayerState {
  int? get _authorId => streaming
      ? live!.ruid
      : intro is UgcIntroController
      ? intro!.videoDetail.value.owner?.mid
      : null;
  bool get _hasAuthor =>
      tvPref('tv.author', true) &&
      (_authorId ?? 0) > 0 &&
      _authorName?.trim().isNotEmpty == true;
  bool get _canFollow => _hasAuthor && _authorId != Accounts.main.mid;

  Widget _authorBar() => Obx(() {
    final name = _authorName;
    final id = _authorId;
    if (name == null || id == null) return const SizedBox.shrink();
    final face = streaming
        ? live!.roomInfoH5.value?.anchorInfo?.baseInfo?.face
        : intro?.videoDetail.value.owner?.face;
    if (streaming &&
        id != Accounts.main.mid &&
        !_checkedAuthors.contains(id) &&
        Accounts.main.isLogin) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _readLiveRelation(id),
      );
    }
    final followed = streaming
        ? liveFollow[id] == true
        : const {-10, 1, 2, 6}.contains(
            (intro as UgcIntroController).followStatus.value.attribute,
          );
    final color = tvAccent(context);
    final foreground = authorFocus || !followed ? ink : Colors.white;
    return Row(
      children: [
        GestureDetector(
          onTap: _member,
          child: Container(
            padding: EdgeInsets.all(authorFocus && !_canFollow ? 3 : 1.5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: authorFocus && !_canFollow ? color : Colors.white70,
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
                    color: foreground,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    followed ? '已关注' : '关注',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: foreground,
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

  Widget _audienceBadge() => Obx(() {
    if (live case final room?) {
      final active = room.onlineCount.value;
      final watched = room.watchedShow.value;
      return _countLabel(active == null ? watched : '高能观众  $active');
    }
    final ctr = video!;
    final cid = ctr.cid.value;
    if (cid < 1) return const SizedBox.shrink();
    final bv = ctr.bvid;
    return TvVideoAudience(
      key: ValueKey((bv, cid)),
      load: () async {
        final response = await VideoHttp.onlineTotal(bvid: bv, cid: cid);
        return response.isSuccess && response.data.isNotEmpty
            ? '${response.data} 人正在看'
            : null;
      },
    );
  });
}

Widget _countLabel(String? label) => label == null || label.isEmpty
    ? const SizedBox.shrink()
    : Text(label, maxLines: 1);
