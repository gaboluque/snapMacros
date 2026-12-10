import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snap_macros/screens/home_screen.dart';
import 'package:snap_macros/services/health_writer.dart';

import 'support/harness.dart';

/// The Health Connect banner is a nudge, not a fixture: closing it sticks.
void main() {
  late Harness h;
  final banner = find.byKey(const Key('hc-banner'));

  setUp(() async {
    h = Harness();
    await h.init();
    h.health.statusResult = HealthStatus.permissionDenied;
  });

  testWidgets('it can be closed and stays closed across tabs', (t) async {
    await h.pump(t, const HomeScreen());
    expect(banner, findsOneWidget);
    await t.tap(find.byKey(const Key('hc-banner-dismiss')));
    await t.pumpAndSettle();
    expect(banner, findsNothing);

    await t.tap(find.byKey(const Key('tab-ideas')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('tab-today')));
    await t.pumpAndSettle();
    expect(banner, findsNothing);
  });

  testWidgets('it stays closed when Home is rebuilt (new launch)', (t) async {
    await h.pump(t, const HomeScreen());
    await t.tap(find.byKey(const Key('hc-banner-dismiss')));
    await t.pumpAndSettle();

    await h.pump(t, const SizedBox());
    await h.pump(t, const HomeScreen());
    expect(banner, findsNothing);
  });

  testWidgets('closing the first-run card does not bring the banner up', (
    t,
  ) async {
    await h.init(firstRunDismissed: false);
    await h.pump(t, const HomeScreen());
    expect(find.byKey(const Key('first-run-card')), findsOneWidget);
    await t.tap(find.byKey(const Key('first-run-dismiss')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('first-run-card')), findsNothing);
    expect(banner, findsNothing);
  });

  testWidgets('it comes back for a different problem', (t) async {
    await h.pump(t, const HomeScreen());
    await t.tap(find.byKey(const Key('hc-banner-dismiss')));
    await t.pumpAndSettle();

    h.health.statusResult = HealthStatus.notInstalled;
    await h.pump(t, const SizedBox());
    await h.pump(t, const HomeScreen());
    expect(banner, findsOneWidget);
  });

  testWidgets('it comes back after a recovery and a new problem', (t) async {
    await h.pump(t, const HomeScreen());
    await t.tap(find.byKey(const Key('hc-banner-dismiss')));
    await t.pumpAndSettle();

    h.health.statusResult = HealthStatus.ready;
    await h.pump(t, const SizedBox());
    await h.pump(t, const HomeScreen());
    expect(banner, findsNothing);

    h.health.statusResult = HealthStatus.permissionDenied;
    await h.pump(t, const SizedBox());
    await h.pump(t, const HomeScreen());
    expect(banner, findsOneWidget);
  });

  testWidgets('it is never shown when everything is fine', (t) async {
    h.health.statusResult = HealthStatus.ready;
    await h.pump(t, const HomeScreen());
    expect(banner, findsNothing);
    expect(find.byKey(const Key('hc-banner-dismiss')), findsNothing);
  });
}
