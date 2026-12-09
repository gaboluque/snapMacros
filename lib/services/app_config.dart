import 'package:shared_preferences/shared_preferences.dart';

const defaultModel = 'claude-sonnet-5-5';
const haikuModel = 'claude-haiku-5-5';

/// Secure-storage entry holding the user's API key.
const apiKeyStorageKey = 'anthropic_api_key';

abstract class SecureStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class AppConfig {
  AppConfig({
    required this.secure,
    required this.prefs,
    this.dartDefineApiKey = const String.fromEnvironment('ANTHROPIC_API_KEY'),
  });

  final SecureStore secure;
  final SharedPreferences prefs;
  final String dartDefineApiKey;

  static const _modelKey = 'model';
  static const _goalKey = 'daily_goal_kcal';

  /// Secure storage wins over the dart-define; blank counts as unset.
  Future<String?> apiKey() async {
    final stored = (await secure.read(apiKeyStorageKey))?.trim();
    if (stored != null && stored.isNotEmpty) return stored;
    final define = dartDefineApiKey.trim();
    return define.isEmpty ? null : define;
  }

  Future<void> setApiKey(String key) async {
    final trimmed = key.trim();
    if (trimmed.isEmpty) {
      await secure.delete(apiKeyStorageKey);
    } else {
      await secure.write(apiKeyStorageKey, trimmed);
    }
  }

  Future<String> model() async => prefs.getString(_modelKey) ?? defaultModel;
  Future<void> setModel(String model) => prefs.setString(_modelKey, model);

  /// Optional daily calorie goal; absent means "just show totals".
  Future<int?> dailyGoalKcal() async => prefs.getInt(_goalKey);
  Future<void> setDailyGoalKcal(int? kcal) async {
    if (kcal == null) {
      await prefs.remove(_goalKey);
    } else {
      await prefs.setInt(_goalKey, kcal);
    }
  }
}
