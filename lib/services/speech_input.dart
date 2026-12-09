import 'dart:async';

import 'package:speech_to_text/speech_to_text.dart';

/// On-device speech-to-text, behind an interface so tests can fake it.
abstract class SpeechInput {
  /// False when permission is denied or no recognition engine exists.
  Future<bool> available();

  /// Emits the transcript recognized in one listening session, then closes.
  Stream<String> listen();

  Future<void> stop();
}

/// The real engine (Android SpeechRecognizer through `speech_to_text`).
class DeviceSpeechInput implements SpeechInput {
  final SpeechToText _stt = SpeechToText();
  bool _ready = false;
  StreamController<String>? _session;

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
      onError: (_) => _finish(),
    );
    return _ready;
  }

  void _finish() {
    final s = _session;
    _session = null;
    if (s != null && !s.isClosed) s.close();
  }

  @override
  Stream<String> listen() {
    _finish();
    final controller = StreamController<String>();
    _session = controller;
    _stt.listen(
      onResult: (r) {
        if (r.finalResult && r.recognizedWords.isNotEmpty) {
          controller.add(r.recognizedWords);
        }
      },
      listenOptions: SpeechListenOptions(
        partialResults: false,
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
