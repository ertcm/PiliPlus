import 'package:PiliPlus/pages/tv/widgets.dart';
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
    this.allowEmpty = false,
    this.emptyError = '请输入评论内容',
  });
  final Future<String?> Function(BuildContext, bool)? insert;
  final bool allowEmpty;
  final String emptyError;
  final String title, initial;
  final int limit;
  @override
  State<TvDraft> createState() => _TvDraftState();
}

class _TvDraftState extends State<TvDraft> {
  late final input = TextEditingController(text: widget.initial);
  String? error;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> _insert(bool mention) async {
    final selection = input.selection;
    final added = await widget.insert!(context, mention);
    if (!mounted || added == null) return;
    final start = selection.isValid ? selection.start : input.text.length;
    final value = input.text.replaceRange(
      start,
      selection.isValid ? selection.end : start,
      added,
    );
    if (value.characters.length > widget.limit) {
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
    final text = input.text.trim();
    if (text.isEmpty && !widget.allowEmpty) {
      setState(() => error = widget.emptyError);
      return;
    }
    Navigator.pop(context, text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 8),
    contentPadding: const EdgeInsets.all(16),
    content: SizedBox(
      width: 490,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: input,
            autofocus: true,
            textInputAction: TextInputAction.done,
            maxLines: 1,
            maxLength: widget.limit,
            onSubmitted: (_) => preview(),
            decoration: InputDecoration(
              labelText: widget.title,
              hintText: '完成后预览，确认后再发送',
              errorText: error,
              suffixIcon: IconButton(
                tooltip: '预览',
                onPressed: preview,
                icon: const Icon(Icons.arrow_forward_rounded),
              ),
            ),
          ),
          if (widget.insert != null)
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => _insert(false),
                  child: const Text('表情'),
                ),
                TextButton(
                  onPressed: () => _insert(true),
                  child: const Text('@用户'),
                ),
                TextButton(onPressed: preview, child: const Text('预览')),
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
  });
  final String title, content;
  final List<String> actions;
  final String? note;
  final Widget? attachment;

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
                        Text(
                          widget.content,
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
