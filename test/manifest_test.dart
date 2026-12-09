import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final manifest = File(
    'android/app/src/main/AndroidManifest.xml',
  ).readAsStringSync();

  test('declares the Health Connect and camera permissions', () {
    for (final p in [
      'android.permission.health.READ_NUTRITION',
      'android.permission.health.WRITE_NUTRITION',
      'android.permission.CAMERA',
    ]) {
      expect(manifest, contains(p));
    }
  });

  test('declares the Health Connect query, rationale and Android 14 alias', () {
    expect(manifest, contains('com.google.android.apps.healthdata'));
    expect(
      manifest,
      contains('androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE'),
    );
    expect(manifest, contains('android.intent.action.VIEW_PERMISSION_USAGE'));
    expect(manifest, contains('android.intent.category.HEALTH_PERMISSIONS'));
    expect(
      manifest,
      contains('android.permission.START_VIEW_PERMISSION_USAGE'),
    );
  });

  test('declares RECORD_AUDIO and the speech RecognitionService query', () {
    expect(manifest, contains('android.permission.RECORD_AUDIO'));
    expect(manifest, contains('android.speech.RecognitionService'));
  });

  test('MainActivity extends FlutterFragmentActivity', () {
    final kt = File(
      'android/app/src/main/kotlin/com/aruna/snapmacros/app/MainActivity.kt',
    ).readAsStringSync();
    expect(kt, contains('class MainActivity : FlutterFragmentActivity()'));
  });
}
