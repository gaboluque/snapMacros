import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import '../services/speech_input.dart';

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

class _NoteInputState extends ConsumerState<NoteInput>
    with WidgetsBindingObserver {
  /// Pause before a new session: restarting at once makes Android answer
  /// "busy".
  static const _restartDelay = Duration(milliseconds: 250);

  /// Sessions in a row that heard nothing before we give up.
  static const _maxEmptySessions = 3;

  StreamSubscription<SpeechEvent>? _sub;
  Timer? _restart;
  bool _listening = false;
  bool _unavailable = false;

  /// Text committed before the in-flight segment. Partials replace only what
  /// follows it.
  String _base = '';

  /// Raw words of the in-flight (not yet final) segment.
  String _pending = '';

  /// Words already in the field when the user edited mid-segment: later
  /// partials of the same segment repeat them, so they are skipped.
  String _consumed = '';
  String _lastWritten = '';
  bool _heardWords = false;
  int _emptySessions = 0;

  // Cached: `ref` is off limits inside dispose().
  late final SpeechInput _speech = ref.read(speechInputProvider);

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onText);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_onText);
    _restart?.cancel();
    _sub?.cancel();
    if (_listening) _speech.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _listening) _stop();
  }

  /// The user typed while dictating: what is in the field is the new base.
  void _onText() {
    final c = widget.controller;
    if (!_listening || c.text == _lastWritten) return;
    _base = c.text.trimRight();
    _consumed = _pending;
    _lastWritten = c.text;
  }

  void _write(String text) {
    _lastWritten = text;
    widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _commit() {
    _base = widget.controller.text.trimRight();
    _pending = '';
    _consumed = '';
  }

  void _onEvent(SpeechEvent e) {
    var words = e.words;
    if (_consumed.isNotEmpty && words.startsWith(_consumed)) {
      words = words.substring(_consumed.length).trim();
    }
    if (e.words.isNotEmpty) _heardWords = true;
    _pending = e.words;
    if (words.isNotEmpty) {
      _write(_base.isEmpty ? words : '$_base $words');
    }
    if (e.isFinal) _commit();
  }

  void _startSession() {
    _commit();
    _lastWritten = widget.controller.text;
    _heardWords = false;
    _sub = ref
        .read(speechInputProvider)
        .listen()
        .listen(
          _onEvent,
          onError: (Object e) {
            if (e is SpeechFailure && e.benign) {
              _sessionEnded();
            } else {
              _fail();
            }
          },
          onDone: _sessionEnded,
          cancelOnError: true,
        );
  }

  /// Android closed the session (silence, time limit, nothing matched): keep
  /// what was heard and, unless the user stopped, start the next one.
  void _sessionEnded() {
    _sub = null;
    _commit();
    if (!_listening) return;
    _emptySessions = _heardWords ? 0 : _emptySessions + 1;
    if (_emptySessions >= _maxEmptySessions) {
      _fail();
      return;
    }
    _restart = Timer(_restartDelay, () {
      if (mounted && _listening) _startSession();
    });
  }

  void _fail() {
    _restart?.cancel();
    _sub?.cancel();
    _sub = null;
    _commit();
    _speech.stop();
    if (mounted) {
      setState(() {
        _listening = false;
        _unavailable = true;
      });
    }
  }

  Future<void> _stop() async {
    _restart?.cancel();
    _sub?.cancel();
    _sub = null;
    // The partial is already in the field; keeping it keeps the last words.
    _commit();
    setState(() => _listening = false);
    await _speech.stop();
  }

  Future<void> _toggle() async {
    final speech = _speech;
    if (_listening) {
      await _stop();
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
    _emptySessions = 0;
    _startSession();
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
        if (_listening)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 4),
            child: Text(
              'Listening…',
              key: const Key('speech-listening'),
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.primary,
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
