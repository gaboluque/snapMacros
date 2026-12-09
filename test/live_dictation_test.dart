import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snap_macros/screens/composer_screen.dart';

import 'support/harness.dart';

void main() {
  late Harness h;
  setUp(() async {
    h = Harness();
    await h.init();
  });

  String text(WidgetTester t) => t
      .widget<TextField>(find.byKey(const Key('composer-field')))
      .controller!
      .text;

  Future<void> start(WidgetTester t, {String typed = ''}) async {
    await h.pump(t, const ComposerScreen());
    if (typed.isNotEmpty) {
      await t.enterText(find.byKey(const Key('composer-field')), typed);
    }
    await t.tap(find.byKey(const Key('composer-mic')));
    await t.pump();
    await t.pump();
  }

  Future<void> say(WidgetTester t, String w, {bool isFinal = false}) async {
    h.speech.say(w, isFinal: isFinal);
    await t.pump();
  }

  Future<void> sessionEnds(WidgetTester t) async {
    h.speech.endSession();
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
  }

  testWidgets('partials update the text live after what was typed', (t) async {
    await start(t, typed: 'pizza');
    expect(find.byKey(const Key('speech-listening')), findsOneWidget);
    await say(t, 'with');
    expect(text(t), 'pizza with');
    await say(t, 'with extra cheese');
    expect(text(t), 'pizza with extra cheese');
  });

  testWidgets('a final commits and the next partial appends after it', (
    t,
  ) async {
    await start(t);
    await say(t, 'two eggs', isFinal: true);
    await say(t, 'and toast');
    expect(text(t), 'two eggs and toast');
  });

  testWidgets('a session ending restarts and the text continues', (t) async {
    await start(t);
    await say(t, 'two eggs');
    await sessionEnds(t);
    expect(h.speech.listens, 2);
    expect(text(t), 'two eggs');
    await say(t, 'and toast', isFinal: true);
    expect(text(t), 'two eggs and toast');
  });

  testWidgets('a benign error restarts too', (t) async {
    await start(t);
    h.speech.fail();
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(h.speech.listens, 2);
    expect(find.byKey(const Key('speech-message')), findsNothing);
  });

  testWidgets('stop keeps the pending partial and ends listening', (t) async {
    await start(t, typed: 'rice');
    await say(t, 'and beans');
    await t.tap(find.byKey(const Key('composer-mic')));
    await t.pump();
    expect(text(t), 'rice and beans');
    expect(find.byKey(const Key('speech-listening')), findsNothing);
    expect(h.speech.stops, 1);
    await t.pump(const Duration(seconds: 1));
    expect(h.speech.listens, 1);
  });

  testWidgets('an edit mid-session is kept and dictation goes on after it', (
    t,
  ) async {
    await start(t, typed: 'rice');
    await say(t, 'and beans');
    await t.enterText(
      find.byKey(const Key('composer-field')),
      'rice and black beans',
    );
    await say(t, 'and beans with salsa');
    expect(text(t), 'rice and black beans with salsa');
    await say(t, 'and beans with salsa', isFinal: true);
    await say(t, 'plus water');
    expect(text(t), 'rice and black beans with salsa plus water');
  });

  testWidgets('repeated empty sessions stop with the message', (t) async {
    await start(t);
    for (var i = 0; i < 3; i++) {
      h.speech.fail();
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
    }
    expect(h.speech.listens, 3);
    expect(find.byKey(const Key('speech-message')), findsOneWidget);
    expect(find.byKey(const Key('speech-listening')), findsNothing);
  });

  testWidgets('a hard error stops at once with the message', (t) async {
    await start(t);
    h.speech.fail(benign: false);
    await t.pump();
    expect(find.byKey(const Key('speech-message')), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
    expect(h.speech.listens, 1);
  });

  testWidgets('denied permission shows the message and never listens', (
    t,
  ) async {
    h.speech.isAvailable = false;
    await start(t);
    expect(find.byKey(const Key('speech-message')), findsOneWidget);
    expect(h.speech.listens, 0);
  });

  testWidgets('leaving the screen while listening stops the engine', (t) async {
    await start(t);
    await t.pumpWidget(const SizedBox());
    expect(h.speech.stops, 1);
  });
}
