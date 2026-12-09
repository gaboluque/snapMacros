import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';

/// A multi-line note field with a mic button. The transcript is appended to
/// the text and stays editable. When speech is denied or unavailable an inline
/// message appears and typing keeps working.
class NoteInput extends ConsumerStatefulWidget {
  const NoteInput({
    super.key,
    required this.controller,
    required this.fieldKey,
    required this.micKey,
    this.hint,
    this.autofocus = false,
    this.minLines = 2,
    this.maxLines = 4,
  });
  final TextEditingController controller;
  final Key fieldKey;
  final Key micKey;
  final String? hint;
  final bool autofocus;
  final int minLines;
  final int maxLines;

  @override
  ConsumerState<NoteInput> createState() => _NoteInputState();
}

class _NoteInputState extends ConsumerState<NoteInput> {
  StreamSubscription<String>? _sub;
  bool _listening = false;
  bool _unavailable = false;

  @override
  void dispose() {
    _sub?.cancel();
    if (_listening) ref.read(speechInputProvider).stop();
    super.dispose();
  }

  void _append(String words) {
    final c = widget.controller;
    final text = c.text.trimRight();
    final next = text.isEmpty ? words : '$text $words';
    c.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  Future<void> _toggle() async {
    final speech = ref.read(speechInputProvider);
    if (_listening) {
      await speech.stop();
      return;
    }
    final ok = await speech.available();
    if (!mounted) return;
    if (!ok) {
      setState(() => _unavailable = true);
      return;
    }
    setState(() {
      _unavailable = false;
      _listening = true;
    });
    _sub = speech.listen().listen(
      _append,
      onDone: () {
        if (mounted) setState(() => _listening = false);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          key: widget.fieldKey,
          controller: widget.controller,
          autofocus: widget.autofocus,
          minLines: widget.minLines,
          maxLines: widget.maxLines,
          keyboardType: TextInputType.multiline,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            hintText: widget.hint,
            suffixIcon: IconButton(
              key: widget.micKey,
              icon: Icon(_listening ? Icons.stop_circle_outlined : Icons.mic),
              color: _listening ? theme.colorScheme.error : null,
              tooltip: _listening ? 'Stop dictation' : 'Dictate',
              onPressed: _toggle,
            ),
          ),
        ),
        if (_unavailable)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Voice input is unavailable (microphone permission or speech '
              'service missing). You can still type.',
              key: const Key('speech-message'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
      ],
    );
  }
}
