import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../models/meal.dart';
import '../providers.dart';
import '../services/health_writer.dart';
import '../services/meal_repository.dart';
import '../services/photo_source.dart';
import 'analyze_screen.dart';
import 'confirm_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  List<Meal> _meals = const [];
  HealthStatus _status = HealthStatus.ready;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final meals = await ref.read(mealRepositoryProvider).forDay(DateTime.now());
    final status = await ref.read(healthWriterProvider).status();
    if (!mounted) return;
    setState(() {
      _meals = meals;
      _status = status;
      _loaded = true;
    });
  }

  Future<void> _push<T>(Widget screen) =>
      Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => screen));

  Future<void> _openSettings() async {
    await _push<void>(const SettingsScreen());
    await _load();
  }

  Future<void> _capture(Future<Uint8List?> Function(PhotoSource) pick) async {
    // Blocked before any photo is taken when there is no key to use it with.
    if (await ref.read(appConfigProvider).apiKey() == null) {
      if (!mounted) return;
      final open = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          key: const Key('settings-prompt'),
          title: const Text('API key needed'),
          content: const Text('Add your Anthropic API key in Settings first.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('settings-prompt-open'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Open Settings'),
            ),
          ],
        ),
      );
      if (open == true) await _openSettings();
      return;
    }
    final photo = await pick(ref.read(photoSourceProvider));
    if (photo == null || !mounted) return;
    final result = await Navigator.of(context).push<AnalysisResult>(
      MaterialPageRoute(builder: (_) => AnalyzeScreen(photo: photo)),
    );
    if (result == null || !mounted) return;
    await _push<void>(
      ConfirmScreen(
        draft: result.draft,
        photo: result.photo,
        thumbnail: result.thumbnail,
      ),
    );
    await _load();
  }

  Future<void> _openMeal(Meal meal) async {
    final path = meal.thumbnailPath;
    final bytes = path != null && File(path).existsSync()
        ? File(path).readAsBytesSync()
        : Uint8List(0);
    await _push<void>(ConfirmScreen(draft: meal, photo: bytes, editing: true));
    await _load();
  }

  Future<void> _fixHealth() async {
    await ref.read(healthWriterProvider).fix();
    await _load();
  }

  Future<void> _retry(Meal meal) async {
    await ref.read(mealRepositoryProvider).retrySync(meal.id);
    await _load();
  }

  Future<void> _delete(Meal meal) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete this meal?'),
        content: const Text('It is also removed from Health Connect.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(mealRepositoryProvider).delete(meal.id);
    } on DeleteFailedException {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not remove it from Health Connect. Kept.'),
        ),
      );
    }
    await _load();
  }

  Widget _banner() => Card(
    key: const Key('hc-banner'),
    color: Theme.of(context).colorScheme.errorContainer,
    child: ListTile(
      title: Text(
        _status == HealthStatus.notInstalled
            ? 'Health Connect is not installed'
            : 'Allow nutrition access in Health Connect',
      ),
      trailing: FilledButton(
        key: const Key('hc-fix-button'),
        onPressed: _fixHealth,
        child: const Text('Fix'),
      ),
    ),
  );

  Widget _totals() {
    double sum(double Function(Meal) f) => _meals.fold(0.0, (a, m) => a + f(m));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            Text(
              '${fmt(sum((m) => m.kcal))} kcal',
              key: const Key('daily-total-kcal'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text(
              '${fmt(sum((m) => m.proteinG))} g P',
              key: const Key('daily-total-protein'),
            ),
            Text(
              '${fmt(sum((m) => m.carbsG))} g C',
              key: const Key('daily-total-carbs'),
            ),
            Text(
              '${fmt(sum((m) => m.fatG))} g F',
              key: const Key('daily-total-fat'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tile(Meal m) => ListTile(
    key: Key('meal-${m.id}'),
    title: Text(m.name),
    subtitle: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${m.type.name} · '
          '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(m.time))}'
          ' · ${fmt(m.proteinG)}P ${fmt(m.carbsG)}C ${fmt(m.fatG)}F',
        ),
        if (!m.synced)
          Row(
            children: [
              Chip(
                key: Key('not-synced-${m.id}'),
                label: const Text('Not synced'),
                visualDensity: VisualDensity.compact,
              ),
              TextButton(
                key: Key('retry-${m.id}'),
                onPressed: () => _retry(m),
                child: const Text('Retry'),
              ),
            ],
          ),
      ],
    ),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('${fmt(m.kcal)} kcal', key: Key('meal-kcal-${m.id}')),
        IconButton(
          key: Key('delete-${m.id}'),
          icon: const Icon(Icons.delete_outline),
          tooltip: 'Delete meal',
          onPressed: () => _delete(m),
        ),
      ],
    ),
    onTap: () => _openMeal(m),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Today'),
      actions: [
        IconButton(
          key: const Key('open-settings'),
          icon: const Icon(Icons.settings),
          tooltip: 'Settings',
          onPressed: _openSettings,
        ),
      ],
    ),
    body: ListView(
      children: [
        if (_status != HealthStatus.ready) _banner(),
        _totals(),
        if (_loaded && _meals.isEmpty)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Center(
              child: Text(
                'No meals logged today. Snap one!',
                key: Key('empty-history'),
              ),
            ),
          ),
        for (final m in _meals) _tile(m),
      ],
    ),
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                key: const Key('capture-camera'),
                icon: const Icon(Icons.photo_camera),
                label: const Text('Camera'),
                onPressed: () => _capture((s) => s.fromCamera()),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('capture-gallery'),
                icon: const Icon(Icons.photo_library),
                label: const Text('Gallery'),
                onPressed: () => _capture((s) => s.fromGallery()),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
