import 'package:flutter/foundation.dart' show kReleaseMode;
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

/// Optional daily targets; null means "no goal, just show totals".
class MacroGoals {
  const MacroGoals({this.kcal, this.proteinG, this.carbsG, this.fatG});
  final int? kcal, proteinG, carbsG, fatG;

  static const max = 99999;

  /// Whole number 1..[max], else null (blank and invalid both give null).
  static int? parse(String text) {
    final v = int.tryParse(text.trim());
    return v != null && v >= 1 && v <= max ? v : null;
  }

  /// Blank is valid (it clears the goal); anything else must [parse].
  static bool isValid(String text) =>
      text.trim().isEmpty || parse(text) != null;
}

class AppConfig {
  AppConfig({
    required this.secure,
    required this.prefs,
    // A dart-define would bake the key into the APK: ignored in release.
    this.dartDefineApiKey = kReleaseMode
        ? ''
        : const String.fromEnvironment('ANTHROPIC_API_KEY'),
  });

  final SecureStore secure;
  final SharedPreferences prefs;
  final String dartDefineApiKey;

  static const _modelKey = 'model';
  // The kcal key predates macro goals and is kept as is: no migration.
  static const _goalKey = 'daily_goal_kcal';
  static const _privacyKey = 'privacy_accepted';
  static const _firstRunKey = 'first_run_dismissed';
  static const _hcBannerKey = 'hc_banner_dismissed_for';
  static const _proteinKey = 'daily_goal_protein_g';
  static const _carbsKey = 'daily_goal_carbs_g';
  static const _fatKey = 'daily_goal_fat_g';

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

  Future<MacroGoals> macroGoals() async => MacroGoals(
    kcal: prefs.getInt(_goalKey),
    proteinG: prefs.getInt(_proteinKey),
    carbsG: prefs.getInt(_carbsKey),
    fatG: prefs.getInt(_fatKey),
  );

  Future<void> setMacroGoals(MacroGoals g) async {
    Future<void> put(String key, int? v) =>
        v == null ? prefs.remove(key) : prefs.setInt(key, v);
    await put(_goalKey, g.kcal);
    await put(_proteinKey, g.proteinG);
    await put(_carbsKey, g.carbsG);
    await put(_fatKey, g.fatG);
  }

  /// The user has seen what is sent to Anthropic and agreed to it.
  bool privacyAccepted() => prefs.getBool(_privacyKey) ?? false;
  Future<void> setPrivacyAccepted() => prefs.setBool(_privacyKey, true);

  /// The Home first-run card was closed by hand.
  bool firstRunDismissed() => prefs.getBool(_firstRunKey) ?? false;
  Future<void> setFirstRunDismissed() => prefs.setBool(_firstRunKey, true);

  /// The Health Connect problem (a HealthStatus name) the user closed the
  /// banner for. Stored, not widget state: Home is rebuilt on every launch.
  String? hcBannerDismissedFor() => prefs.getString(_hcBannerKey);
  Future<void> setHcBannerDismissedFor(String? status) => status == null
      ? prefs.remove(_hcBannerKey)
      : prefs.setString(_hcBannerKey, status);
}
