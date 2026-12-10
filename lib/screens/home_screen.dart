import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../models/meal.dart';
import '../providers.dart';
import '../services/app_config.dart';
import '../services/health_writer.dart';
import '../services/meal_repository.dart';
import '../theme.dart';
import '../widgets/macro_widgets.dart';
import 'analyze_screen.dart';
import 'composer_screen.dart';
import 'confirm_screen.dart';
import 'ideas_screen.dart';
import 'my_foods_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

/// Long enough to notice and react: the real delete also removes the Health
/// Connect record.
const _undoWindow = Duration(seconds: 7);

class _HomeScreenState extends ConsumerState<HomeScreen> {
  List<Meal> _meals = const [];
  HealthStatus _status = HealthStatus.ready;
  bool _loaded = false;
  int? _goal;
  MacroGoals _goals = const MacroGoals();
  bool _hasKey = true;
  bool _firstRunDismissed = true;
  String? _hcDismissedFor;
  int _loads = 0; // bumped on every reload; Ideas refreshes its strip on it
  int _tab = 0; // 0 Today, 1 My foods, 2 Ideas

  /// Swiped away but not yet deleted: the undo window is still open.
  final _pending = <String>{};
  final _openWindows = <String, VoidCallback>{};

  @override
  void dispose() {
    for (final end in _openWindows.values.toList()) {
      end();
    }
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final meals = await ref.read(mealRepositoryProvider).forDay(DateTime.now());
    final status = await ref.read(healthWriterProvider).status();
    final config = ref.read(appConfigProvider);
    final goals = await config.macroGoals();
    final hasKey = await config.apiKey() != null;
    // A recovery resets the choice, so a later problem is shown again.
    if (status == HealthStatus.ready && config.hcBannerDismissedFor() != null) {
      await config.setHcBannerDismissedFor(null);
    }
    if (!mounted) return;
    setState(() {
      _meals = [
        for (final m in meals)
          if (!_pending.contains(m.id)) m,
      ];
      _loads++;
      _hasKey = hasKey;
      _firstRunDismissed = config.firstRunDismissed();
      _hcDismissedFor = config.hcBannerDismissedFor();
      _goals = goals;
      _goal = goals.kcal;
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

  Future<void> _logMeal({String? initialText}) async {
    // No key check here: foods-only logging needs none. The Composer asks for
    // a key (and consent) when it is about to call Claude.
    if (!mounted) return;
    final result = await Navigator.of(context).push<AnalysisResult>(
      MaterialPageRoute(
        builder: (_) => ComposerScreen(initialText: initialText),
      ),
    );
    if (result == null || !mounted) return;
    await _push<void>(
      ConfirmScreen(
        draft: result.draft,
        photo: result.photo,
        thumbnail: result.thumbnail,
        foodItems: result.foodItems,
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
    // null: the meal was deleted meanwhile; the reload below drops its row.
    await ref.read(mealRepositoryProvider).retrySync(meal.id);
    await _load();
  }

  /// Swipe-to-delete: the meal leaves the list at once, the real delete (which
  /// also removes it from Health Connect) runs when the undo window ends. Our
  /// own timer ends the window, so it does not depend on the snackbar's.
  void _swipeDelete(Meal meal) {
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(mealRepositoryProvider);
    setState(() {
      _pending.add(meal.id);
      _meals = [
        for (final m in _meals)
          if (m.id != meal.id) m,
      ];
    });

    var settled = false;
    Future<void> commit() async {
      if (settled) return;
      settled = true;
      try {
        await repo.delete(meal.id);
      } on DeleteFailedException {
        messenger.showSnackBar(
          SnackBar(
            content: const Text(
              'Could not remove it from Health Connect. Kept.',
            ),
            action: SnackBarAction(
              key: const Key('remove-local'),
              label: 'Remove from app only',
              onPressed: () async {
                await repo.delete(meal.id, localOnly: true);
                if (mounted) await _load();
              },
            ),
          ),
        );
      } finally {
        _pending.remove(meal.id);
      }
      if (mounted) await _load();
    }

    // Hiding an earlier snackbar closes it, which commits its delete.
    messenger.hideCurrentSnackBar();
    final controller = messenger.showSnackBar(
      SnackBar(
        content: Text('Deleted "${meal.name}"'),
        duration: _undoWindow,
        action: SnackBarAction(label: 'Undo', onPressed: () {}),
      ),
      // The swipe is already the motion; Undo must be tappable at once.
      snackBarAnimationStyle: AnimationStyle.noAnimation,
    );
    final timer = Timer(_undoWindow, () {
      commit();
      controller.close();
    });
    // Leaving the screen ends the window early: the delete must not be lost.
    _openWindows[meal.id] = () {
      timer.cancel();
      commit();
    };
    controller.closed.then((reason) async {
      timer.cancel();
      _openWindows.remove(meal.id);
      if (reason == SnackBarClosedReason.action) {
        settled = true;
        _pending.remove(meal.id);
        if (mounted) await _load();
      } else {
        await commit();
      }
    });
  }

  /// Only for a current, not yet dismissed problem.
  bool get _showBanner =>
      _status != HealthStatus.ready && _hcDismissedFor != _status.name;

  Widget _banner() {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      key: const Key('hc-banner'),
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(
          children: [
            Icon(
              Icons.health_and_safety_outlined,
              color: scheme.onSecondaryContainer,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                _status == HealthStatus.notInstalled
                    ? 'Health Connect is not installed'
                    : 'Allow nutrition access in Health Connect',
                style: TextStyle(color: scheme.onSecondaryContainer),
              ),
            ),
            FilledButton.tonal(
              key: const Key('hc-fix-button'),
              style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
              onPressed: _fixHealth,
              child: const Text('Fix'),
            ),
            IconButton(
              key: const Key('hc-banner-dismiss'),
              tooltip: 'Dismiss',
              color: scheme.onSecondaryContainer,
              icon: const Icon(Icons.close),
              onPressed: () async {
                await ref
                    .read(appConfigProvider)
                    .setHcBannerDismissedFor(_status.name);
                await _load();
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _macroRow(
    String label,
    String key,
    String barKey,
    double grams,
    double share,
    Color color, {
    int? goal,
  }) {
    final theme = Theme.of(context);
    // The bar keeps the macro's colour (a colour always means one nutrient);
    // with a goal it is progress towards it, and reaching it shows a check
    // rather than a different colour.
    final reached = goal != null && grams >= goal;
    final barColor = color;
    final value = goal == null ? share : (grams / goal).clamp(0.0, 1.0);
    return Column(
      children: [
        Row(
          children: [
            MacroDot(color),
            const SizedBox(width: Space.sm),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium,
              ),
            ),
            if (reached)
              Padding(
                padding: const EdgeInsets.only(right: Space.xs),
                child: Icon(
                  Icons.check_circle,
                  key: Key(
                    'goal-reached-${barKey.replaceFirst('macro-bar-', '')}',
                  ),
                  size: 16,
                  color: color,
                ),
              ),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  goal == null
                      ? '${fmtGrams(grams)} g'
                      : '${fmtGrams(grams)} / $goal g',
                  key: Key(key),
                  textAlign: TextAlign.right,
                  style: theme.textTheme.labelLarge,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.xs),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            key: Key(barKey),
            value: value,
            minHeight: 6,
            color: barColor,
            backgroundColor: theme.colorScheme.surfaceContainerHighest,
          ),
        ),
      ],
    );
  }

  Widget _totals() {
    double sum(double Function(Meal) f) => _meals.fold(0.0, (a, m) => a + f(m));
    final theme = Theme.of(context);
    final kcal = sum((m) => m.kcal);
    final protein = sum((m) => m.proteinG);
    final carbs = sum((m) => m.carbsG);
    final fat = sum((m) => m.fatG);
    final goal = _goal;
    final over = goal != null && kcal > goal;
    // No macro targets exist, so each bar is that macro's share of eaten kcal.
    double share(double grams, int kcalPerGram) =>
        kcal <= 0 ? 0 : (grams * kcalPerGram / kcal).clamp(0.0, 1.0);
    final kcalText = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _SwapText(
          fmtKcal(kcal),
          textKey: const Key('daily-total-kcal'),
          style: theme.textTheme.headlineMedium,
        ),
        Text('kcal', style: theme.textTheme.labelMedium),
      ],
    );
    final ring = SizedBox(
      width: 112,
      height: 112,
      child: TweenAnimationBuilder<double>(
        key: const Key('calorie-ring'),
        tween: Tween(end: goal == null ? 0.0 : (kcal / goal).clamp(0.0, 1.0)),
        duration: const Duration(milliseconds: 600),
        curve: Curves.easeOutCubic,
        builder: (_, value, child) => Stack(
          alignment: Alignment.center,
          children: [
            SizedBox.expand(
              child: CircularProgressIndicator(
                value: value,
                strokeWidth: 10,
                strokeCap: StrokeCap.round,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
                color: theme.colorScheme.primary,
              ),
            ),
            child!,
          ],
        ),
        // Scales down inside the ring instead of overflowing with big text.
        child: Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: FittedBox(fit: BoxFit.scaleDown, child: kcalText),
        ),
      ),
    );
    return Card(
      key: const Key('summary-card'),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          children: [
            if (goal != null && goal > 0)
              Row(
                children: [
                  ring,
                  const SizedBox(width: Space.xl),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          over
                              ? '${fmtKcal(kcal - goal)} kcal over'
                              : '${fmtKcal(goal - kcal)} kcal left',
                          key: const Key('goal-remaining'),
                          style: theme.textTheme.titleLarge,
                        ),
                        const SizedBox(height: Space.xs),
                        Text(
                          '${fmtKcal(kcal)} / ${fmtKcal(goal.toDouble())} kcal',
                          key: const Key('goal-target'),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              )
            else
              kcalText,
            const SizedBox(height: Space.md),
            _macroRow(
              'Protein',
              'daily-total-protein',
              'macro-bar-protein',
              protein,
              share(protein, 4),
              MacroColors.protein,
              goal: _goals.proteinG,
            ),
            const SizedBox(height: Space.sm),
            _macroRow(
              'Carbs',
              'daily-total-carbs',
              'macro-bar-carbs',
              carbs,
              share(carbs, 4),
              MacroColors.carbs,
              goal: _goals.carbsG,
            ),
            const SizedBox(height: Space.sm),
            _macroRow(
              'Fat',
              'daily-total-fat',
              'macro-bar-fat',
              fat,
              share(fat, 9),
              MacroColors.fat,
              goal: _goals.fatG,
            ),
          ],
        ),
      ),
    );
  }

  Widget _thumb(Meal m) {
    final scheme = Theme.of(context).colorScheme;
    final path = m.thumbnailPath;
    final placeholder = ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Icon(Icons.restaurant, color: scheme.onSurfaceVariant),
    );
    return ClipRRect(
      key: Key('meal-thumb-${m.id}'),
      borderRadius: BorderRadius.circular(Radii.field),
      child: SizedBox(
        width: 64,
        height: 64,
        child: path != null && File(path).existsSync()
            ? Image.file(
                File(path),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => placeholder,
              )
            : placeholder,
      ),
    );
  }

  String _typeLabel(MealType t) =>
      t.name[0].toUpperCase() + t.name.substring(1);

  Widget _macroDot(Color c, double g, String letter) => Padding(
    padding: const EdgeInsets.only(right: Space.md),
    child: ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          MacroDot(c),
          const SizedBox(width: 4),
          Text(
            '${fmtGrams(g)}$letter',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    ),
  );

  Widget _tile(Meal m) {
    final theme = Theme.of(context);
    final time = MaterialLocalizations.of(
      context,
    ).formatTimeOfDay(TimeOfDay.fromDateTime(m.time));
    return Dismissible(
      key: Key('meal-${m.id}'),
      direction: DismissDirection.endToStart,
      resizeDuration: const Duration(milliseconds: 120),
      onDismissed: (_) => _swipeDelete(m),
      background: Container(
        decoration: BoxDecoration(
          color: theme.colorScheme.errorContainer,
          borderRadius: BorderRadius.circular(Radii.card),
        ),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        child: Icon(
          Icons.delete_outline,
          color: theme.colorScheme.onErrorContainer,
        ),
      ),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openMeal(m),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Semantics(
                  // One spoken line per meal; dots and letters are decoration.
                  label:
                      '${m.name}, ${fmtKcal(m.kcal)} kcal, ${_typeLabel(m.type)} $time. '
                      'Protein ${fmtGrams(m.proteinG)} g, carbs ${fmtGrams(m.carbsG)} g, '
                      'fat ${fmtGrams(m.fatG)} g',
                  button: true,
                  excludeSemantics: true,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _thumb(m),
                      const SizedBox(width: Space.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    m.name,
                                    key: Key('meal-title-${m.id}'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleMedium,
                                  ),
                                ),
                                const SizedBox(width: Space.sm),
                                // Capped and scaled down instead of overflowing
                                // at 320 dp or with large text.
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: MediaQuery.textScalerOf(
                                      context,
                                    ).scale(96),
                                  ),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      '${fmtKcal(m.kcal)} kcal',
                                      key: Key('meal-kcal-${m.id}'),
                                      style: theme.textTheme.titleSmall,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              '${_typeLabel(m.type)} · $time',
                              style: theme.textTheme.bodySmall,
                            ),
                            const SizedBox(height: Space.sm),
                            Wrap(
                              children: [
                                _macroDot(MacroColors.protein, m.proteinG, 'P'),
                                _macroDot(MacroColors.carbs, m.carbsG, 'C'),
                                _macroDot(MacroColors.fat, m.fatG, 'F'),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (!m.synced)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      key: Key('not-synced-${m.id}'),
                      children: [
                        Icon(
                          Icons.sync_problem,
                          size: 18,
                          color: MacroColors.warningOf(context),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Not synced',
                            style: TextStyle(
                              color: MacroColors.warningOf(context),
                            ),
                          ),
                        ),
                        TextButton(
                          key: Key('retry-${m.id}'),
                          style: TextButton.styleFrom(
                            foregroundColor: MacroColors.warningOf(context),
                            minimumSize: const Size(64, 48),
                          ),
                          onPressed: () => _retry(m),
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _empty() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 32),
    child: Column(
      children: [
        Icon(
          Icons.restaurant_menu,
          size: 56,
          color: Theme.of(context).colorScheme.outline,
        ),
        const SizedBox(height: 12),
        const Text(
          'No meals logged today. Snap one!',
          key: Key('empty-history'),
          textAlign: TextAlign.center,
        ),
      ],
    ),
  );

  bool get _showFirstRun =>
      _loaded &&
      !_firstRunDismissed &&
      (!_hasKey || _status != HealthStatus.ready);

  Widget _step(bool done, String text, {Key? doneKey, Widget? action}) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: Space.sm),
      child: Row(
        children: [
          Icon(
            done ? Icons.check_circle : Icons.radio_button_unchecked,
            key: done ? doneKey : null,
            color: done ? scheme.primary : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: Space.md),
          Expanded(child: Text(text)),
          if (!done && action != null) action,
        ],
      ),
    );
  }

  /// Two things stand between a new user and a logged meal: a key and the
  /// Health Connect permission. Goes away once both are done, or when closed.
  Widget _firstRun() {
    final theme = Theme.of(context);
    return Card(
      key: const Key('first-run-card'),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Get started', style: theme.textTheme.titleMedium),
            _step(
              _hasKey,
              'Add your Anthropic API key',
              doneKey: const Key('first-run-key-done'),
              action: TextButton(
                key: const Key('first-run-settings'),
                style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
                onPressed: _openSettings,
                child: const Text('Settings'),
              ),
            ),
            _step(
              _status == HealthStatus.ready,
              'Allow nutrition access in Health Connect',
              doneKey: const Key('first-run-health-done'),
              action: TextButton(
                key: const Key('first-run-health'),
                style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
                onPressed: _fixHealth,
                child: const Text('Fix'),
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                key: const Key('first-run-dismiss'),
                style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
                onPressed: () async {
                  final config = ref.read(appConfigProvider);
                  await config.setFirstRunDismissed();
                  // Closing the card is also "I know": no banner right after.
                  if (_status != HealthStatus.ready) {
                    await config.setHcBannerDismissedFor(_status.name);
                  }
                  await _load();
                },
                child: const Text('Dismiss'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// P / C / F appear as bare letters on the meal rows: spell them out once.
  Widget _legend() {
    final style = Theme.of(context).textTheme.bodySmall;
    Widget item(Color c, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        MacroDot(c),
        const SizedBox(width: Space.xs),
        Text(text, style: style),
      ],
    );
    return Padding(
      key: const Key('macro-legend'),
      padding: const EdgeInsets.symmetric(horizontal: Space.xs),
      child: Wrap(
        spacing: Space.lg,
        runSpacing: Space.xs,
        children: [
          item(MacroColors.protein, 'P protein'),
          item(MacroColors.carbs, 'C carbs'),
          item(MacroColors.fat, 'F fat'),
        ],
      ),
    );
  }

  Widget _today() => ListView(
    padding: const EdgeInsets.fromLTRB(Space.page, Space.sm, Space.page, 96),
    children: [
      if (_showFirstRun) ...[
        _firstRun(),
        const SizedBox(height: 12),
      ] else if (_showBanner) ...[
        _banner(),
        const SizedBox(height: 12),
      ],
      _totals(),
      const SizedBox(height: Space.sm),
      _legend(),
      const SizedBox(height: 12),
      if (_loaded && _meals.isEmpty) _empty(),
      for (final m in _meals) ...[
        _FadeIn(key: ValueKey('in-${m.id}'), child: _tile(m)),
        const SizedBox(height: Space.md),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final date = MaterialLocalizations.of(
      context,
    ).formatMediumDate(DateTime.now());
    final today = _tab == 0;
    return Scaffold(
      appBar: AppBar(
        title: _tab == 2
            ? const Text('Ideas')
            : today
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Today'),
                  Text(date, style: Theme.of(context).textTheme.bodySmall),
                ],
              )
            : const Text('My foods'),
        actions: [
          if (today)
            IconButton(
              key: const Key('open-settings'),
              icon: const Icon(Icons.settings_outlined),
              tooltip: 'Settings',
              onPressed: _openSettings,
            ),
        ],
      ),
      // All tabs stay alive (note, photo, search and scroll survive a
      // switch); My foods and Ideas reload on `_loads` and when selected.
      body: IndexedStack(
        index: _tab,
        children: [
          _today(),
          MyFoodsScreen(refreshToken: _loads),
          IdeasScreen(
            refreshToken: _loads,
            onOpenSettings: _openSettings,
            onLogIt: (text) => _logMeal(initialText: text),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() {
          _tab = i;
          _loads++; // fresh foods and totals when a tab is shown
        }),
        destinations: const [
          NavigationDestination(
            key: Key('tab-today'),
            icon: Icon(Icons.today_outlined),
            selectedIcon: Icon(Icons.today),
            label: 'Today',
          ),
          NavigationDestination(
            key: Key('tab-foods'),
            icon: Icon(Icons.restaurant_menu_outlined),
            selectedIcon: Icon(Icons.restaurant_menu),
            label: 'My foods',
          ),
          NavigationDestination(
            key: Key('tab-ideas'),
            icon: Icon(Icons.lightbulb_outline),
            selectedIcon: Icon(Icons.lightbulb),
            label: 'Ideas',
          ),
        ],
      ),
      floatingActionButton: today
          ? FloatingActionButton.extended(
              key: const Key('log-meal'),
              icon: const Icon(Icons.add),
              label: const Text('Log a meal'),
              onPressed: _logMeal,
            )
          : null,
    );
  }
}

/// Cross-fades a number when its text changes (150 ms).
class _SwapText extends StatelessWidget {
  const _SwapText(this.text, {required this.textKey, this.style});
  final String text;
  final Key textKey;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 150),
    child: KeyedSubtree(
      key: ValueKey(text),
      child: Text(text, key: textKey, style: style),
    ),
  );
}

/// One-off 150 ms fade and slight slide when a list row first appears.
class _FadeIn extends StatelessWidget {
  const _FadeIn({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 150),
    curve: Curves.easeOut,
    builder: (_, t, child) => Opacity(
      opacity: t,
      child: Transform.translate(offset: Offset(0, 8 * (1 - t)), child: child),
    ),
    child: child,
  );
}
