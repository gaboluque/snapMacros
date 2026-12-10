import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final manifest = File(
    'android/app/src/main/AndroidManifest.xml',
  ).readAsStringSync();

  test(
    'main manifest declares INTERNET (release builds have no debug one)',
    () {
      expect(manifest, contains('android.permission.INTERNET'));
    },
  );

  test('app data is not backed up or transferred', () {
    expect(manifest, contains('android:allowBackup="false"'));
  });

  test('release build: signing from key.properties, shrinking on', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    expect(gradle, contains('key.properties'));
    expect(gradle, contains('isMinifyEnabled = true'));
    expect(gradle, contains('isShrinkResources = true'));
    expect(File('android/app/proguard-rules.pro').existsSync(), true);
    expect(gradle, isNot(contains('TODO')));
  });

  test('pubspec has a real description', () {
    expect(
      File('pubspec.yaml').readAsStringSync(),
      isNot(contains('A new Flutter project')),
    );
  });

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

  group('adaptive launcher icon', () {
    String res(String path) {
      final f = File('android/app/src/main/res/$path');
      expect(f.existsSync(), true, reason: '$path must exist');
      return f.readAsStringSync();
    }

    test('keeps the label and points the manifest at the launcher icon', () {
      expect(manifest, contains('android:label="Snap Macros"'));
      expect(manifest, contains('android:icon="@mipmap/ic_launcher"'));
    });

    test('is an adaptive icon with background, foreground and monochrome', () {
      final icon = res('mipmap-anydpi-v26/ic_launcher.xml');
      expect(icon, contains('<adaptive-icon'));
      expect(
        icon,
        contains(
          '<background android:drawable="@color/ic_launcher_background"',
        ),
      );
      expect(
        icon,
        contains(
          '<foreground android:drawable="@drawable/ic_launcher_foreground"',
        ),
      );
      expect(
        icon,
        contains(
          '<monochrome android:drawable="@drawable/ic_launcher_monochrome"',
        ),
      );
    });

    test('the foreground and monochrome layers are vector drawables', () {
      for (final f in ['ic_launcher_foreground', 'ic_launcher_monochrome']) {
        final xml = res('drawable/$f.xml');
        expect(xml, contains('<vector'), reason: f);
        expect(xml, contains('<path'), reason: f);
      }
    });

    test('the background is the theme seed colour', () {
      final colors = res('values/ic_launcher_background.xml');
      expect(
        colors,
        matches(
          RegExp(
            r'<color name="ic_launcher_background">#(FF)?1F9D8A</color>',
            caseSensitive: false,
          ),
        ),
      );
    });

    test('adds no dependency for the icon', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, isNot(contains('flutter_launcher_icons')));
    });
  });
}
