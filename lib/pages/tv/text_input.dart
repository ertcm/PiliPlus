import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A one-line input that also fits above a landscape IME. The parent
/// controller (notably login) is only updated after explicit confirmation.
Future<String?> tvInput(
  BuildContext context,
  String title, {
  String initial = '',
  String? hint,
  String? Function(String text)? validate,
  TextInputType keyboard = TextInputType.text,
  int? maxLength,
  bool secret = false,
  bool trim = true,
  bool search = false,
  List<TextInputFormatter>? formatters,
  Future<List<String>> Function(String)? suggest,
}) => showDialog<String>(
  context: context,
  builder: (_) => _Input(
    title: title,
    initial: initial,
    hint: hint,
    keyboard: keyboard,
    validate: validate,
    maxLength: maxLength,
    secret: secret,
    trim: trim,
    search: search,
    formatters: formatters,
    suggest: secret ? null : suggest,
  ),
);

class _Input extends StatefulWidget {
  const _Input({
    required this.title,
    required this.initial,
    required this.hint,
    required this.validate,
    required this.keyboard,
    required this.maxLength,
    required this.secret,
    required this.trim,
    required this.search,
    required this.formatters,
    required this.suggest,
  });
  final String title, initial;
  final String? hint;
  final String? Function(String)? validate;
  final TextInputType keyboard;
  final int? maxLength;
  final bool secret, trim, search;
  final List<TextInputFormatter>? formatters;
  final Future<List<String>> Function(String)? suggest;
  @override
  State<_Input> createState() => _InputState();
}

class _InputState extends State<_Input> {
  late final input = TextEditingController(text: widget.initial)
    ..selection = TextSelection(
      baseOffset: widget.search ? widget.initial.length : 0,
      extentOffset: widget.initial.length,
    );
  final edit = FocusNode();
  final first = FocusNode();
  final submitButton = FocusNode();
  String? error;
  Timer? debounce;
  int generation = 0;
  List<String> suggestions = const [];
  bool closing = false;

  @override
  void dispose() {
    debounce?.cancel();
    first.dispose();
    edit.dispose();
    submitButton.dispose();
    input.dispose();
    super.dispose();
  }

  void onChanged(String value) {
    debounce?.cancel();
    final id = ++generation;
    if (error != null || suggestions.isNotEmpty) {
      setState(() {
        error = null;
        suggestions = const [];
      });
    }
    final fetch = widget.suggest;
    final query = value.trim();
    if (fetch == null || query.isEmpty) return;
    debounce = Timer(const Duration(milliseconds: 270), () async {
      try {
        final words = await fetch(query);
        if (!mounted || id != generation || closing) return;
        setState(
          () => suggestions = words
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toSet()
              .take(5)
              .toList(),
        );
      } catch (_) {
        // The typed query is still usable when suggestions fail.
      }
    });
  }

  void submit([String? word]) {
    if (closing || !mounted || ModalRoute.isCurrentOf(context) != true) return;
    final raw = word ?? input.text;
    final text = widget.trim ? raw.trim() : raw;
    final problem = widget.validate?.call(text);
    if (problem != null) {
      setState(() => error = problem);
      edit.requestFocus();
      return;
    }
    closing = true;
    debounce?.cancel();
    Navigator.pop(context, text);
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent || !edit.hasFocus) {
      return KeyEventResult.ignored;
    }
    switch (event.logicalKey) {
      case LogicalKeyboardKey.select:
      case LogicalKeyboardKey.gameButtonA:
        submit();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowDown:
        (suggestions.isEmpty ? submitButton : first).requestFocus();
        return KeyEventResult.handled;
      default:
        return KeyEventResult.ignored;
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 5),
    clipBehavior: Clip.antiAlias,
    child: SizedBox(
      width: 490,
      child: LayoutBuilder(
        builder: (context, bounds) {
          final compact = bounds.maxHeight < 154;
          final title = !compact || bounds.maxHeight >= 98 && error == null;
          return SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: 20,
              vertical: compact ? 2 : 18,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (title)
                  Padding(
                    padding: EdgeInsets.only(bottom: compact ? 1 : 8),
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: compact
                          ? Theme.of(context).textTheme.labelLarge
                          : Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                Focus(
                  key: const ValueKey('tv-input-field'),
                  canRequestFocus: false,
                  onKeyEvent: _key,
                  child: TextField(
                    focusNode: edit,
                    autofocus: true,
                    controller: input,
                    maxLength: widget.maxLength,
                    textInputAction: widget.search
                        ? TextInputAction.search
                        : TextInputAction.done,
                    keyboardType: widget.keyboard,
                    obscureText: widget.secret,
                    enableIMEPersonalizedLearning: !widget.secret,
                    autocorrect: false,
                    enableSuggestions: false,
                    inputFormatters: widget.formatters,
                    onSubmitted: (_) => submit(),
                    onChanged: onChanged,
                    decoration: InputDecoration(
                      isDense: compact,
                      counterText: compact ? '' : null,
                      hintText: widget.hint ?? (title ? null : widget.title),
                      hintMaxLines: 1,
                      errorText: error,
                      suffixIcon: IconButton(
                        focusNode: submitButton,
                        onPressed: submit,
                        tooltip: widget.search ? '搜索' : '确定',
                        icon: Icon(widget.search ? Icons.search : Icons.done),
                      ),
                    ),
                  ),
                ),
                for (final (index, word) in suggestions.indexed)
                  TextButton(
                    focusNode: index == 0 ? first : null,
                    onPressed: () => submit(word),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        word,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    ),
  );
}
