import 'dart:async';

import 'package:speech_to_text/speech_to_text.dart';

/// Words heard so far in one recognition session. Partials replace each
/// other (the text is cumulative for the session); a final one ends the
/// segment.
class SpeechEvent {
  const SpeechEvent(this.words, {this.isFinal = false});
  final String words;
  final bool isFinal;
}

/// A session ended with an error. [benign] ones (nothing recognized, silence
/// timeout) are expected on Android and just mean "start another session";
/// the others (permission, audio, no engine) must stop listening.
class SpeechFailure implements Exception {
  const SpeechFailure({required this.benign});
  final bool benign;
}

/// On-device speech-to-text, behind an interface so tests can fake it.
abstract class SpeechInput {
  /// False when permission is denied or no recognition engine exists.
  Future<bool> available();

  /// One recognition session: partial and final [SpeechEvent]s, then the
  /// stream closes (or errors with a [SpeechFailure]). Android ends a session
  /// after a short silence, so callers restart it for continuous dictation.
  Stream<SpeechEvent> listen();

  Future<void> stop();
}

/// The real engine (Android SpeechRecognizer through `speech_to_text`).
class DeviceSpeechInput implements SpeechInput {
  static const _benignErrors = {'error_no_match', 'error_speech_timeout'};

  final SpeechToText _stt = SpeechToText();
  bool _ready = false;
  StreamController<SpeechEvent>? _session;

  @override
  Future<bool> available() async {
    if (_ready) return true;
    // initialize() asks for the microphone permission and returns false when
    // it is denied or no recognition service exists; it does not throw for
    // those, so a false answer is the user-facing "unavailable" state.
    _ready = await _stt.initialize(
      onStatus: (status) {
        if (status == 'done' || status == 'notListening') _finish();
      },
      onError: (e) =>
          _finish(SpeechFailure(benign: _benignErrors.contains(e.errorMsg))),
    );
    return _ready;
  }

  void _finish([SpeechFailure? failure]) {
    final s = _session;
    _session = null;
    if (s == null || s.isClosed) return;
    if (failure != null) s.addError(failure);
    s.close();
  }

  @override
  Stream<SpeechEvent> listen() {
    _finish();
    final controller = StreamController<SpeechEvent>();
    _session = controller;
    _stt.listen(
      onResult: (r) {
        if (!controller.isClosed) {
          controller.add(
            SpeechEvent(r.recognizedWords, isFinal: r.finalResult),
          );
        }
      },
      // Android may ignore pauseFor; restarting sessions is the real
      // mechanism for long notes.
      listenOptions: SpeechListenOptions(
        listenFor: const Duration(minutes: 5),
        pauseFor: const Duration(seconds: 5),
        partialResults: true,
        listenMode: ListenMode.dictation,
      ),
    );
    return controller.stream;
  }

  @override
  Future<void> stop() async {
    await _stt.stop();
    _finish();
  }
}
