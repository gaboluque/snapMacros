import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snap_macros/services/app_config.dart';

import 'support/fakes.dart';

Future<AppConfig> config({String define = '', FakeSecureStore? secure}) async {
  SharedPreferences.setMockInitialValues({});
  return AppConfig(
    secure: secure ?? FakeSecureStore(),
    prefs: await SharedPreferences.getInstance(),
    dartDefineApiKey: define,
  );
}

void main() {
  test('secure storage beats the dart-define', () async {
    final c = await config(define: 'from-define');
    await c.setApiKey('from-secure');
    expect(await c.apiKey(), 'from-secure');
  });

  test('falls back to the dart-define when nothing is stored', () async {
    expect(await (await config(define: 'from-define')).apiKey(), 'from-define');
  });

  test('is null when neither is set or both are blank', () async {
    expect(await (await config()).apiKey(), isNull);
    final secure = FakeSecureStore()..values['anthropic_api_key'] = '  ';
    expect(await (await config(secure: secure)).apiKey(), isNull);
  });

  test('model defaults to sonnet and can be switched to haiku', () async {
    final c = await config();
    expect(await c.model(), 'claude-sonnet-5-5');
    await c.setModel(haikuModel);
    expect(await c.model(), 'claude-haiku-5-5');
  });
}
