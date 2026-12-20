import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/pages/tv/emotes.dart';
import 'package:flutter/services.dart' show KeyDownEvent;
import 'package:material_ui/material_ui.dart';

/// System input only produces a draft. The submit action is in a separate
/// remote-controlled preview, with editing selected by default.
class TvDraft extends StatefulWidget {
  const TvDraft({
    super.key,
    required this.title,
    required this.initial,
    required this.limit,
    this.insert,
    this.emotes = const {},
    this.allowEmpty = false,
    this.besideThread = false,
    this.deferKeyboard = false,
    this.emptyError = '请输入评论内容',
  });
  final Future<String?> Function(BuildContext, bool)? insert;
  final Map<String, TvEmote> emotes;
  final bool allowEmpty;
  final bool besideThread;
  final bool deferKeyboard;
  final String emptyError;
  final String title, initial;
  final int limit;
  @override
  State<TvDraft> createState() => _TvDraftState();
}

// Each image takes one UTF-16 position in EditableText, so a single
// backspace removes it. Decode the original Bilibili token before sending.
class TvDraftController extends TextEditingController {
  TvDraftController(String initial, this.emotes) {
    text = encode(initial);
  }
  final Map<String, TvEmote> emotes;
  final _codes = <String, String>{};
  final _tokens = <String, String>{};
  int _next = 0xe000;
  String encode(String raw) {
    final keys =
        emotes.keys.where((k) => k.isNotEmpty && raw.contains(k)).toList()
          ..sort((a, b) => b.length.compareTo(a.length));
    if (keys.isEmpty) return raw;
    return raw.replaceAllMapped(RegExp(keys.map(RegExp.escape).join('|')), (m) {
      final token = m[0]!;
      return _codes.putIfAbsent(token, () {
        while (_next <= 0xf8ff &&
            (raw.contains(String.fromCharCode(_next)) ||
                text.contains(String.fromCharCode(_next)))) {
          _next++;
        }
        if (_next > 0xf8ff) return token;
        final code = String.fromCharCode(_next++);
        _tokens[code] = token;
        return code;
      });
    });
  }

  static final _symbols = RegExp(r'[\ue000-\uf8ff]');
  String decode(String value) =>
      value.replaceAllMapped(_symbols, (m) => _tokens[m[0]] ?? m[0]!);
  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (_tokens.isEmpty || !_symbols.hasMatch(text)) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final spans = <InlineSpan>[];
    final range = value.composing;
    void add(int start, int end) {
      if (start >= end) return;
      if (withComposing &&
          value.isComposingRangeValid &&
          range.start < end &&
          range.end > start) {
        final a = range.start.clamp(start, end),
            b = range.end.clamp(start, end);
        spans
          ..add(TextSpan(text: text.substring(start, a)))
          ..add(
            TextSpan(
              text: text.substring(a, b),
              style: const TextStyle(decoration: TextDecoration.underline),
            ),
          )
          ..add(TextSpan(text: text.substring(b, end)));
      } else {
        spans.add(TextSpan(text: text.substring(start, end)));
      }
    }

    int start = 0;
    for (final m in _symbols.allMatches(text)) {
      final item = emotes[_tokens[m[0]]];
      if (item == null) continue;
      add(start, m.start);
      spans.add(tvEmoteSpan(item, item.large ? 38 : 24));
      start = m.end;
    }
    add(start, text.length);
    return TextSpan(style: style, children: spans);
  }
}

class _TvDraftState extends State<TvDraft> {
  late final input = TvDraftController(widget.initial, widget.emotes);
  final editFocus = FocusNode();
  final emoteFocus = FocusNode();
  final mentionFocus = FocusNode();
  final previewFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    for (final node in [emoteFocus, mentionFocus, previewFocus]) {
      node.addListener(_focusChanged);
    }
  }

  void _focusChanged() {
    if (mounted) setState(() {});
  }

  ButtonStyle _tool(FocusNode focus) {
    final colors = ColorScheme.of(context);
    return TextButton.styleFrom(
      backgroundColor: focus.hasFocus ? colors.primary : Colors.transparent,
      foregroundColor: focus.hasFocus ? colors.onPrimary : colors.primary,
      iconColor: focus.hasFocus ? colors.onPrimary : colors.primary,
    );
  }

  late bool waitingForInput = widget.deferKeyboard;
  void _startTyping() {
    if (!waitingForInput) return;
    setState(() => waitingForInput = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) editFocus.requestFocus();
    });
  }

  bool picking = false;
  String? error;
  @override
  void dispose() {
    input.dispose();
    editFocus.dispose();
    emoteFocus.dispose();
    mentionFocus.dispose();
    previewFocus.dispose();
    super.dispose();
  }

  Future<void> _insert(bool mention) async {
    if (picking) return;
    final original = input.value;
    setState(() => picking = true);
    final String? result;
    try {
      result = await widget.insert!(context, mention);
    } catch (_) {
      if (mounted) setState(() => error = '加载失败，请重试');
      return;
    } finally {
      if (mounted && picking) setState(() => picking = false);
    }
    if (!mounted || ModalRoute.isCurrentOf(context) == false) return;
    (mention ? mentionFocus : emoteFocus).requestFocus();
    if (result == null) return;
    final added = mention ? result : input.encode(result);
    final selection = original.text == input.text
        ? original.selection
        : input.selection;
    final valid = selection.isValid && selection.end <= input.text.length;
    final start = valid ? selection.start : input.text.length;
    final value = input.text.replaceRange(
      start,
      valid ? selection.end : start,
      added,
    );
    if (input.decode(value).characters.length > widget.limit) {
      setState(() => error = '字数超限');
      return;
    }
    input.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: start + added.length),
    );
    setState(() => error = null);
  }

  void preview() {
    if (picking || ModalRoute.isCurrentOf(context) == false) return;
    final text = input.decode(input.text).trim();
    if (text.characters.length > widget.limit) {
      setState(() => error = '字数超限');
      return;
    }
    if (text.isEmpty && !widget.allowEmpty) {
      setState(() => error = widget.emptyError);
      return;
    }
    Navigator.pop(context, text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    alignment: widget.besideThread ? Alignment.centerLeft : Alignment.center,
    scrollable: true,
    insetPadding: EdgeInsets.symmetric(
      horizontal: widget.besideThread ? 14 : 32,
      vertical: 8,
    ),
    contentPadding: const EdgeInsets.all(16),
    content: SizedBox(
      width: widget.besideThread
          ? (MediaQuery.sizeOf(context).width * .44 - 62).clamp(220.0, 490.0)
          : 490,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Focus(
            autofocus: widget.deferKeyboard,
            canRequestFocus: waitingForInput,
            onKeyEvent: (_, event) {
              if (waitingForInput &&
                  event is KeyDownEvent &&
                  tvKey(event.logicalKey) == TvKey.ok) {
                _startTyping();
                return KeyEventResult.handled;
              }
              if (widget.insert != null &&
                  event is KeyDownEvent &&
                  tvKey(event.logicalKey) == TvKey.down) {
                emoteFocus.requestFocus();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: GestureDetector(
              onTap: waitingForInput ? _startTyping : null,
              child: IgnorePointer(
                ignoring: waitingForInput,
                child: TextField(
                  focusNode: editFocus,
                  controller: input,
                  autofocus: !widget.deferKeyboard,
                  readOnly: waitingForInput,
                  canRequestFocus: !waitingForInput,
                  textInputAction: TextInputAction.done,
                  maxLines: 1,
                  maxLength: widget.limit,
                  buildCounter:
                      (
                        context, {
                        required currentLength,
                        required isFocused,
                        required maxLength,
                      }) => Text(
                        '${input.decode(input.text).characters.length} / $maxLength',
                      ),
                  onSubmitted: (_) => preview(),
                  decoration: InputDecoration(
                    labelText: widget.title,
                    floatingLabelBehavior: waitingForInput
                        ? FloatingLabelBehavior.always
                        : FloatingLabelBehavior.auto,
                    hintText: waitingForInput
                        ? '确认 输入文字    ↓ 表情    返回 浏览回复'
                        : '完成后预览，确认后再发送',
                    hintStyle: waitingForInput
                        ? const TextStyle(fontSize: 13)
                        : null,
                    errorText: error,
                    suffixIcon: IconButton(
                      tooltip: '预览',
                      onPressed: preview,
                      icon: const Icon(Icons.arrow_forward_rounded),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (widget.insert != null)
            Wrap(
              alignment: WrapAlignment.end,
              children: [
                TextButton.icon(
                  focusNode: emoteFocus,
                  style: _tool(emoteFocus),
                  icon: picking && emoteFocus.hasFocus
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.emoji_emotions_outlined),
                  onPressed: () => _insert(false),
                  label: const Text('表情'),
                ),
                TextButton(
                  focusNode: mentionFocus,
                  style: _tool(mentionFocus),
                  onPressed: () => _insert(true),
                  child: const Text('@用户'),
                ),
                TextButton(
                  focusNode: previewFocus,
                  style: _tool(previewFocus),
                  onPressed: preview,
                  child: const Text('预览'),
                ),
              ],
            ),
        ],
      ),
    ),
  );
}

class TvCommentReader extends StatefulWidget {
  const TvCommentReader({
    super.key,
    required this.title,
    required this.content,
    required this.actions,
    this.note,
    this.attachment,
    this.emotes = const {},
  });
  final String title, content;
  final List<String> actions;
  final String? note;
  final Widget? attachment;
  final Map<String, TvEmote> emotes;

  @override
  State<TvCommentReader> createState() => _TvCommentReaderState();
}

class _TvCommentReaderState extends State<TvCommentReader> {
  final scroll = ScrollController();
  int cursor = 0;
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void key(TvKey key) {
    switch (key) {
      case TvKey.back:
        Navigator.pop(context);
      case TvKey.left || TvKey.right:
        setState(
          () => cursor = (cursor + (key == TvKey.left ? -1 : 1)).clamp(
            0,
            widget.actions.length - 1,
          ),
        );
      case TvKey.up || TvKey.down:
        if (!scroll.hasClients) return;
        scroll.animateTo(
          (scroll.offset + (key == TvKey.down ? 116 : -116)).clamp(
            0.0,
            scroll.position.maxScrollExtent,
          ),
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
        );
      case TvKey.ok:
        Navigator.pop(context, cursor);
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) => Remote(
    onKey: key,
    child: TvStage(
      child: Align(
        alignment: Alignment.centerRight,
        child: Container(
          width: 520,
          decoration: tvPanel(context),
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 26),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (widget.note case final note?) ...[
                const SizedBox(height: 12),
                Text(
                  note,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    color: tvAccent(context),
                    height: 1.5,
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Expanded(
                child: SingleChildScrollView(
                  controller: scroll,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (widget.content.trim().isNotEmpty)
                        TvEmoteText(
                          widget.content,
                          emotes: widget.emotes,
                          style: const TextStyle(fontSize: 18, height: 1.65),
                        ),
                      if (widget.attachment case final attachment?)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: attachment,
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  for (final (i, title) in widget.actions.indexed)
                    TvButton(
                      title,
                      focused: cursor == i,
                      onTap: () => Navigator.pop(context, i),
                    ),
                ],
              ),
              const SizedBox(height: 15),
              const Text(
                '↑ ↓ 滚动     ← → 选择操作     确认 执行     返回 关闭',
                style: TextStyle(fontSize: 13, color: soft),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
