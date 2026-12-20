import 'dart:async';

import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:material_ui/material_ui.dart';

typedef TvChat = ({
  int id,
  String author,
  String message,
  int price,
  int start,
  int end,
});

List<TvChat> tvVisibleChat(
  Iterable<TvChat> items,
  int now, {
  required bool persist,
}) {
  final seen = <int>{};
  final rows =
      [
        for (final item in items)
          if ((persist || item.end > now) &&
              item.message.isNotEmpty &&
              seen.add(item.id))
            item,
      ]..sort((a, b) {
        final diff = b.start.compareTo(a.start);
        return diff == 0 ? b.id.compareTo(a.id) : diff;
      });
  return rows;
}

class TvChatRail extends StatefulWidget {
  const TvChatRail({
    super.key,
    required this.items,
    required this.persist,
    required this.reload,
    required this.read,
  });
  final List<TvChat> items;
  final bool persist;
  final Future<void> Function() reload;
  final Future<void> Function(TvChat) read;
  @override
  State<TvChatRail> createState() => _TvChatRailState();
}

class _TvChatRailState extends State<TvChatRail> {
  final scroll = ScrollController();
  Timer? timer;
  bool refreshing = false, failed = false;
  List<TvChat> rows = [];
  int now = 0, index = 0;
  int? _nextExpiry;
  double get _rowHeight => 116 + (TvLook.font - 1).clamp(0.0, .15) * 80;
  int get _seconds => DateTime.now().millisecondsSinceEpoch ~/ 1000;

  @override
  void initState() {
    super.initState();
    _sync();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reload();
    });
  }

  @override
  void didUpdateWidget(TvChatRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  // Incoming messages already rebuild the rail through the room observer.
  // Between expirations only countdown labels change. In particular, don't
  // copy and sort the entire retained history on every tick.
  void _tick(Timer _) {
    final stamp = _seconds;
    if (!mounted || stamp == now) return;
    if (stamp < now || _nextExpiry == null || stamp >= _nextExpiry!) {
      setState(_sync);
    } else {
      setState(() => now = stamp);
    }
  }

  void _sync() {
    now = _seconds;
    final current = rows.isEmpty ? null : rows[index].id;
    rows = tvVisibleChat(widget.items, now, persist: widget.persist);
    _nextExpiry = null;
    for (final v in rows) {
      if (v.end > now && (_nextExpiry == null || v.end < _nextExpiry!)) {
        _nextExpiry = v.end;
      }
    }
    if (_nextExpiry == null) {
      timer?.cancel();
      timer = null;
    } else {
      timer ??= Timer.periodic(const Duration(seconds: 1), _tick);
    }
    final i = rows.indexWhere((item) => item.id == current);
    final next = i >= 0
        ? i
        : rows.isEmpty
        ? 0
        : index.clamp(0, rows.length - 1);
    if (next != index) {
      index = next;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reveal();
      });
    }
  }

  void _reveal() {
    if (!scroll.hasClients) return;
    final p = scroll.position;
    final top = index * _rowHeight, bottom = top + _rowHeight;
    if (top < p.pixels || bottom > p.pixels + p.viewportDimension) {
      scroll.jumpTo(
        (top < p.pixels ? top : bottom - p.viewportDimension).clamp(
          0.0,
          p.maxScrollExtent,
        ),
      );
    }
  }

  Future<void> _reload() async {
    if (refreshing) return;
    setState(() {
      refreshing = true;
      failed = false;
    });
    try {
      await widget.reload();
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => refreshing = false);
    }
  }

  void _key(TvKey key) {
    switch (key) {
      case TvKey.back:
        Navigator.pop(context);
      case TvKey.menu:
        _reload();
      case TvKey.ok:
        if (rows.isEmpty) {
          _reload();
        } else {
          widget.read(rows[index]);
        }
      case TvKey.up || TvKey.down || TvKey.left || TvKey.right:
        if (rows.isEmpty) return;
        final delta = switch (key) {
          TvKey.up => -1,
          TvKey.down => 1,
          TvKey.left => -3,
          _ => 3,
        };
        setState(() => index = (index + delta).clamp(0, rows.length - 1));
        _reveal();
      default:
        break;
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = tvAccent(context);
    return Remote(
      onKey: _key,
      child: Material(
        color: Colors.transparent,
        child: TvStage(
          child: Align(
            alignment: Alignment.centerRight,
            child: Container(
              width: 460,
              decoration: tvPanel(context),
              padding: const EdgeInsets.fromLTRB(23, 26, 23, 21),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.chat_rounded, color: accent),
                      const SizedBox(width: 11),
                      const Text(
                        '醒目留言',
                        style: TextStyle(
                          fontSize: 23,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        refreshing
                            ? '刷新中'
                            : failed
                            ? '刷新失败'
                            : '${rows.length} 条',
                        style: const TextStyle(color: soft),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.persist ? '保留本次直播间收到的留言' : '有效时间内显示',
                    style: const TextStyle(color: soft, fontSize: 14),
                  ),
                  const SizedBox(height: 18),
                  Expanded(
                    child: rows.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.forum_outlined,
                                  color: accent,
                                  size: 46,
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  refreshing
                                      ? '正在获取留言'
                                      : failed
                                      ? '暂时无法加载，按确认重试'
                                      : '暂无醒目留言',
                                  style: const TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (!refreshing && !failed)
                                  const Padding(
                                    padding: EdgeInsets.only(top: 9),
                                    child: Text(
                                      '新留言会自动出现在这里',
                                      style: TextStyle(
                                        color: soft,
                                        fontSize: 15,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          )
                        : ListView.builder(
                            itemExtent: _rowHeight,
                            controller: scroll,
                            itemCount: rows.length,
                            itemBuilder: (_, i) {
                              final v = rows[i];
                              final focus = i == index;
                              final fg = focus ? ink : Colors.white;
                              final dt = DateTime.fromMillisecondsSinceEpoch(
                                v.start.clamp(0, 253402300799) * 1000,
                              );
                              final time =
                                  '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
                              final remain = v.end - now;
                              return GestureDetector(
                                onTap: () {
                                  setState(() => index = i);
                                  widget.read(v);
                                },
                                child: Container(
                                  margin: const EdgeInsets.only(bottom: 9),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 12,
                                  ),
                                  decoration: BoxDecoration(
                                    color: focus ? accent : surface,
                                    borderRadius: BorderRadius.circular(15),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Text(
                                            '¥${v.price}',
                                            style: TextStyle(
                                              color: focus ? ink : accent,
                                              fontWeight: FontWeight.w900,
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Text(
                                              v.author,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: fg,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            remain > 0 ? '剩余 ${remain}s' : time,
                                            style: TextStyle(
                                              color: focus ? ink : soft,
                                              fontSize: 13,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 9),
                                      Text(
                                        v.message,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: fg,
                                          fontSize: 17,
                                          height: 1.35,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    '上下 浏览    左右 翻页    确认 全文    菜单 刷新',
                    style: TextStyle(color: soft, fontSize: 14),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
