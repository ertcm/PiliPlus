import 'dart:async';
import 'dart:math' as math;

import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Negative positions are commands above the six rows of keys.
class TvSearchPosition {
  static const keys = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890';
  int column = 0, key = 0, middle = 0, hot = 0;
  String query = '';
  Future<List<String>>? _discover, _trending;
  (String, Future<List<String>>)? _suggestion;

  void invalidate() {
    _discover = _trending = null;
    _suggestion = null;
  }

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

  bool move(TvKey k, int m, int h, {int page = 1}) {
    clamp(m, h);
    if (k == .previous || k == .next) {
      final step = (k == .next ? 1 : -1) * math.max<int>(1, page);
      if (column == 1) middle += step;
      if (column == 2) hot += step;
      clamp(m, h);
      return true;
    }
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
    this.edit,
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
  final ValueChanged<String>? edit;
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
  static const _rowHeight = 45.0;

  // Count and label the same snapshot. The history can change while a
  // suggestion is loading or a confirmation dialog is on top of this board.
  ({List<String> words, int local, bool clearable, int count}) get _matches {
    final query = p.query.toLowerCase();
    final values = <String>{
      for (final word in widget.history())
        if (word.isNotEmpty && word.toLowerCase().contains(query)) word,
    };
    final local = values.length;
    final clearable = query.isEmpty && local > 0;
    values.addAll(query.isEmpty ? discover : suggest);
    return (
      words: values.toList(),
      local: local,
      clearable: clearable,
      count: values.length + (clearable ? 1 : 0),
    );
  }

  String? _word(List<String> middle) {
    final list = p.column == 1
        ? middle
        : p.column == 2
        ? trending
        : const <String>[];
    return p.cursor >= 0 && p.cursor < list.length ? list[p.cursor] : null;
  }

  @override
  void initState() {
    super.initState();
    _load();
    _suggest();
    _reveal();
  }

  @override
  void didUpdateWidget(TvSearchBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.position != widget.position) {
      loading = true;
      discover = [];
      trending = [];
      _load();
      _suggest();
      _reveal();
    }
  }

  bool _discoverBusy = true, _suggestBusy = false;
  bool get _waiting => p.query.isEmpty ? _discoverBusy : _suggestBusy;
  // A response from one column must not clamp the saved scroll position in
  // the other column while its request is still pending.
  void _syncPosition() {
    final count = _matches.count;
    if (!_waiting) {
      p.middle = p.middle.clamp(0, math.max(0, count - 1));
      if (count == 0 && p.column == 1) {
        p.column = 0;
        p.key = -3;
      }
    }
    if (!loading) p.hot = p.hot.clamp(0, math.max(0, trending.length - 1));
    _reveal();
  }

  void refresh() {
    if (loading) return;
    p.invalidate();
    setState(() {
      loading = true;
      _suggest(keep: true);
    });
    _load();
  }

  int _request = 0;
  Future<void> _readDiscover(int id) async {
    try {
      final result = await (p._discover ??= widget.discover());
      if (mounted && id == _request) discover = result;
    } catch (_) {
      // A failed refresh keeps the last usable list.
    } finally {
      if (mounted && id == _request) {
        _discoverBusy = false;
        if (p.query.isEmpty) setState(_syncPosition);
      }
    }
  }

  Future<void> _load() async {
    final id = ++_request;
    _discoverBusy = true;
    unawaited(_readDiscover(id));
    try {
      final result = await (p._trending ??= widget.trending());
      if (mounted && id == _request) trending = result;
    } catch (_) {
    } finally {
      if (mounted && id == _request) {
        loading = false;
        setState(_syncPosition);
      }
    }
  }

  void _suggest({bool keep = false}) {
    debounce?.cancel();
    final id = ++revision;
    if (!keep) suggest = [];
    _suggestBusy = p.query.trim().isNotEmpty;
    if (!_suggestBusy) return;
    final term = p.query;
    debounce = Timer(const Duration(milliseconds: 260), () async {
      bool current() => mounted && revision == id && term == p.query;
      try {
        if (p._suggestion?.$1 != term) {
          p._suggestion = (term, widget.suggest(term));
        }
        final result = await p._suggestion!.$2;
        if (current()) suggest = result;
      } catch (_) {
      } finally {
        if (current()) {
          _suggestBusy = false;
          setState(_syncPosition);
        }
      }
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
        final row = (i == 0 ? p.middle : p.hot) * _rowHeight;
        final edge = math.max(0.0, position.viewportDimension - _rowHeight);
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
    final matches = col == 1 ? _matches : null;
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
    } else if (matches != null &&
        matches.clearable &&
        i == matches.words.length) {
      _clear(null);
    } else if (col == 2 && trending.isEmpty) {
      refresh();
    } else {
      final words = matches?.words ?? trending;
      if (i < 0 || i >= words.length) {
        setState(_syncPosition);
        return;
      }
      final word = words[i];
      p.query = word;
      p.middle = 0;
      widget.search(word);
    }
  }

  Future<void> _clear(String? word) async {
    await widget.clear(word);
    if (mounted) {
      setState(_syncPosition);
    }
  }

  void hold() {
    final matches = _matches;
    final value = _word(matches.words);
    if (p.column == 1 && value != null && p.middle < matches.local) {
      _clear(value);
    } else if (value != null && widget.edit != null) {
      widget.edit!(value);
    } else {
      widget.input();
    }
  }

  void key(TvKey k) {
    final matches = _matches;
    final hotCount = math.max(1, trending.length);
    if (k == TvKey.back) {
      widget.exit();
      return;
    }
    if (k == TvKey.menu) {
      widget.input();
      return;
    }
    if (p.column == 1 && _waiting && p.middle >= matches.count ||
        p.column == 2 && loading && p.hot >= trending.length) {
      // Don't submit an unrelated keyboard key when a selected row has
      // temporarily disappeared. Left and right can still leave the column.
      if (k != TvKey.left && k != TvKey.right) return;
    }
    p.clamp(matches.count, hotCount);
    if (k == TvKey.ok) {
      _activate(p.column, p.cursor);
      return;
    }
    if (k == TvKey.play || k == TvKey.toggle) {
      if (_word(matches.words) != null) {
        _activate(p.column, p.cursor);
      } else {
        _go();
      }
      return;
    }
    final list = p.column > 0 ? scroll[p.column - 1] : null;
    final page =
        list != null && list.hasClients && list.position.hasViewportDimension
        ? (list.position.viewportDimension / _rowHeight).floor()
        : 1;
    if (!p.move(k, matches.count, hotCount, page: page)) {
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
    VoidCallback? hold,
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
      onLongPress: hold,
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
                        ? TvLook.light
                              ? const Color(0xffa6450f)
                              : const Color(0xffffaa71)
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

  Widget _list(
    int col,
    String title,
    List<String> words, {
    int localCount = 0,
    bool clearable = false,
  }) {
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
                            _waiting ? '加载中…' : '暂无内容',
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
                    itemExtent: _rowHeight,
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
                            hold: col == 1 && i < localCount
                                ? () => _clear(words[i])
                                : widget.edit == null
                                ? null
                                : () => widget.edit!(words[i]),
                            rank: col == 2 ? '${i + 1}' : null,
                            icon: col == 2
                                ? null
                                : i < localCount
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
    final matches = _matches;
    final preview = widget.active ? _word(matches.words) : null;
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
                        : matches.local == 0
                        ? '搜索发现'
                        : '历史与发现',
                    matches.words,
                    localCount: matches.local,
                    clearable: matches.clearable,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(flex: 11, child: _list(2, '热搜榜', trending)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 23,
            child: preview == null
                ? FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '长按菜单键  中文输入      ·      长按历史词  删除      ·      播放键  搜索      ·      返回  侧栏',
                      style: TextStyle(fontSize: 13, color: TvLook.hint),
                    ),
                  )
                : Row(
                    children: [
                      Icon(
                        Icons.search_rounded,
                        color: tvLabelAccent(context),
                        size: 19,
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: TvLook.text,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        p.column == 1 && p.middle < matches.local
                            ? '长按删除历史'
                            : '长按编辑',
                        style: TextStyle(fontSize: 13, color: TvLook.hint),
                      ),
                      Text(
                        '    ·    翻页键翻页',
                        style: TextStyle(fontSize: 13, color: TvLook.hint),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
