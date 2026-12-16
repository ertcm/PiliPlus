import 'dart:async';
import 'dart:math' as math;

import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Negative positions are commands above the six rows of keys.
class TvSearchPosition {
  static const keys = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890';
  int column = 0, key = 0, middle = 0, hot = 0;
  String query = '';
  int get cursor => column == 0
      ? key
      : column == 1
      ? middle
      : hot;
  void clamp(int m, int h) {
    middle = middle.clamp(0, math.max(0, m - 1));
    hot = hot.clamp(0, math.max(0, h - 1));
    if (column == 1 && m == 0 || column == 2 && h == 0) column = 0;
  }

  bool move(TvKey k, int m, int h) {
    clamp(m, h);
    final dx = k == TvKey.left
        ? -1
        : k == TvKey.right
        ? 1
        : 0;
    final dy = k == TvKey.up
        ? -1
        : k == TvKey.down
        ? 1
        : 0;
    if (column == 0) {
      if (dx != 0) {
        if (key >= 0 && key < 36 && key % 6 != (dx < 0 ? 0 : 5) ||
            key == -2 && dx > 0 ||
            key == -1 && dx < 0) {
          key += dx;
        } else if (dx < 0) {
          return false;
        } else {
          column = m > 0
              ? 1
              : h > 0
              ? 2
              : 0;
        }
      } else if (dy < 0) {
        key = switch (key) {
          36 => 32,
          >= 6 => key - 6,
          >= 0 => key < 3 ? -2 : -1,
          _ => -3,
        };
      } else if (dy > 0) {
        key = switch (key) {
          -3 => -2,
          -2 => 0,
          -1 => 5,
          _ => math.min(36, key + 6),
        };
      }
    } else if (column == 1) {
      if (dx < 0) {
        column = 0;
      } else if (dx > 0 && h > 0) {
        column = 2;
      } else {
        middle += dy;
      }
    } else {
      if (dx < 0) {
        column = m > 0 ? 1 : 0;
      } else {
        hot += dy;
      }
    }
    clamp(m, h);
    return true;
  }
}

class TvSearchBoard extends StatefulWidget {
  const TvSearchBoard({
    super.key,
    required this.position,
    required this.active,
    required this.search,
    required this.input,
    required this.history,
    required this.clear,
    required this.exit,
    required this.suggest,
    required this.trending,
    required this.discover,
  });
  final TvSearchPosition position;
  final bool active;
  final List<String> Function() history;
  final VoidCallback exit, input;
  final Future<void> Function(String?) clear;
  final ValueChanged<String> search;
  final Future<List<String>> Function(String) suggest;
  final Future<List<String>> Function() trending, discover;
  @override
  State<TvSearchBoard> createState() => TvSearchBoardState();
}

class TvSearchBoardState extends State<TvSearchBoard> {
  TvSearchPosition get p => widget.position;
  final scroll = [ScrollController(), ScrollController()];
  List<String> trending = [], discover = [], suggest = [];
  int revision = 0;
  Timer? debounce;
  bool loading = true;
  List<String> get local => widget
      .history()
      .where((v) => v.toLowerCase().contains(p.query.toLowerCase()))
      .toList();
  List<String> get middle =>
      {...local, ...(p.query.isEmpty ? discover : suggest)}.toList();
  bool get clearable => p.query.isEmpty && local.isNotEmpty;
  int get midCount => middle.length + (clearable ? 1 : 0);
  @override
  void initState() {
    super.initState();
    _load();
    _suggest();
    _reveal();
  }

  Future<void> _load() async {
    widget
        .discover()
        .then((v) {
          if (mounted) setState(() => discover = v);
        })
        .catchError((_) {});
    try {
      final result = await widget.trending();
      if (mounted) setState(() => trending = result);
    } catch (_) {
    } finally {
      if (mounted) setState(() => loading = false);
    }
    _reveal();
  }

  void _suggest() {
    debounce?.cancel();
    final id = ++revision;
    suggest = [];
    if (p.query.trim().isEmpty) return;
    debounce = Timer(const Duration(milliseconds: 260), () async {
      try {
        final result = await widget.suggest(p.query);
        if (mounted && revision == id) {
          setState(() => suggest = result);
          _reveal();
        }
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    debounce?.cancel();
    for (final c in scroll) {
      c.dispose();
    }
    super.dispose();
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final (i, c) in scroll.indexed) {
        if (!c.hasClients) continue;
        final position = c.position;
        final row = (i == 0 ? p.middle : p.hot) * 45.0;
        final edge = position.viewportDimension - 45;
        final to = position.pixels
            .clamp(row - edge, row)
            .clamp(0.0, position.maxScrollExtent);
        if (to != position.pixels) c.jumpTo(to);
      }
    });
  }

  void _change(String s) {
    setState(() {
      p.query = s;
      p.middle = 0;
      _suggest();
    });
    _reveal();
  }

  void _go() {
    if (p.query.trim().isEmpty) {
      widget.input();
    } else {
      widget.search(p.query.trim());
    }
  }

  void _activate(int col, int i) {
    if (col == 0) {
      switch (i) {
        case -3:
          widget.input();
        case -2:
          _change('');
        case -1:
          if (p.query.isNotEmpty) {
            _change(p.query.characters.skipLast(1).toString());
          }
        case 36:
          _go();
        default:
          if (p.query.length < 120) _change(p.query + TvSearchPosition.keys[i]);
      }
    } else if (col == 1 && i == middle.length) {
      _clear(null);
    } else if (col == 2 && trending.isEmpty) {
      if (!loading) {
        setState(() => loading = true);
        _load();
      }
    } else {
      final word = (col == 1 ? middle : trending)[i];
      p.query = word;
      widget.search(word);
    }
  }

  Future<void> _clear(String? word) async {
    await widget.clear(word);
    if (mounted) {
      setState(() => p.clamp(midCount, math.max(1, trending.length)));
    }
  }

  void hold() {
    if (p.column == 1 && p.middle < local.length) {
      _clear(local[p.middle]);
    } else {
      widget.input();
    }
  }

  void key(TvKey k) {
    p.clamp(midCount, math.max(1, trending.length));
    if (k == TvKey.ok) {
      _activate(p.column, p.cursor);
      return;
    }
    if (k == TvKey.menu) {
      widget.input();
      return;
    }
    if (k == TvKey.play || k == TvKey.toggle) {
      _go();
      return;
    }
    if (k == TvKey.back) {
      widget.exit();
      return;
    }
    if (!p.move(k, midCount, math.max(1, trending.length))) {
      widget.exit();
      return;
    }
    setState(() {});
    _reveal();
  }

  Widget _cell(
    int col,
    int i,
    String label, {
    IconData? icon,
    bool primary = false,
    String? rank,
    bool left = false,
  }) {
    final selected = widget.active && col == p.column && p.cursor == i;
    final accent = tvAccent(context);
    final color = selected
        ? ink
        : primary
        ? tvLabelAccent(context)
        : TvLook.text;
    return GestureDetector(
      onTap: () {
        setState(() {
          p.column = col;
          if (col == 0) {
            p.key = i;
          } else if (col == 1) {
            p.middle = i;
          } else {
            p.hot = i;
          }
        });
        _activate(col, i);
      },
      onLongPress: col == 1 && i < local.length ? () => _clear(label) : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 100),
        margin: const EdgeInsets.all(3),
        padding: EdgeInsets.symmetric(horizontal: left ? 10 : 3),
        decoration: BoxDecoration(
          color: selected
              ? accent
              : primary
              ? accent.withValues(alpha: .15)
              : col == 0
              ? TvLook.text.withValues(alpha: .075)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: selected ? Colors.white70 : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisAlignment: left
              ? MainAxisAlignment.start
              : MainAxisAlignment.center,
          children: [
            if (rank != null)
              SizedBox(
                width: 32,
                child: Text(
                  rank,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: selected
                        ? ink
                        : i < 3
                        ? const Color(0xffffaa71)
                        : TvLook.hint,
                  ),
                ),
              ),
            if (icon != null) ...[
              Icon(icon, color: color, size: 17),
              const SizedBox(width: 7),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontWeight: selected || primary
                      ? FontWeight.w700
                      : FontWeight.w500,
                  fontSize: col == 0 ? 18 : 16,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _list(int col, String title, List<String> words) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 10),
      decoration: BoxDecoration(
        color: TvLook.text.withValues(alpha: .043),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 10, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 17,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (words.isNotEmpty)
                  Text(
                    '${(col == 1 ? p.middle : p.hot).clamp(0, words.length - 1) + 1} / ${words.length}',
                    style: TextStyle(color: TvLook.hint, fontSize: 12),
                  ),
              ],
            ),
          ),
          Expanded(
            child: words.isEmpty
                ? col == 1
                      ? Center(
                          child: Text(
                            '暂无内容',
                            style: TextStyle(color: TvLook.hint),
                          ),
                        )
                      : _cell(
                          2,
                          0,
                          loading ? '加载中…' : '重新加载',
                          icon: Icons.refresh,
                        )
                : ListView.builder(
                    controller: scroll[col - 1],
                    itemExtent: 45,
                    itemCount: words.length + (col == 1 && clearable ? 1 : 0),
                    itemBuilder: (_, i) => i == words.length
                        ? _cell(
                            1,
                            i,
                            '清空搜索历史',
                            primary: true,
                            icon: Icons.delete_outline,
                          )
                        : _cell(
                            col,
                            i,
                            words[i],
                            left: true,
                            rank: col == 2 ? '${i + 1}' : null,
                            icon: col == 2
                                ? null
                                : i < local.length
                                ? Icons.history
                                : p.query.isEmpty
                                ? Icons.explore_outlined
                                : Icons.search,
                          ),
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mid = middle;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        children: [
          SizedBox(
            height: 54,
            child: _cell(
              0,
              -3,
              p.query.isEmpty ? '输入关键词或 BV 号    ·    确认打开系统输入法' : p.query,
              left: true,
              icon: Icons.search,
              primary: true,
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 12,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: _cell(0, -2, '清空', icon: Icons.clear_all),
                            ),
                            Expanded(
                              child: _cell(
                                0,
                                -1,
                                '退格',
                                icon: Icons.backspace_outlined,
                              ),
                            ),
                          ],
                        ),
                      ),
                      for (int row = 0; row < 6; row++)
                        Expanded(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (int i = row * 6; i < row * 6 + 6; i++)
                                Expanded(
                                  child: _cell(0, i, TvSearchPosition.keys[i]),
                                ),
                            ],
                          ),
                        ),
                      Expanded(
                        child: _cell(
                          0,
                          36,
                          '搜索',
                          icon: Icons.search,
                          primary: true,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(
                  flex: 10,
                  child: _list(
                    1,
                    p.query.isNotEmpty
                        ? '搜索建议'
                        : local.isEmpty
                        ? '搜索发现'
                        : '历史与发现',
                    mid,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(flex: 11, child: _list(2, '热搜榜', trending)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '菜单键  中文输入      ·      长按历史词  删除      ·      播放键  搜索      ·      返回  侧栏',
            style: TextStyle(fontSize: 13, color: TvLook.hint),
          ),
        ],
      ),
    );
  }
}
