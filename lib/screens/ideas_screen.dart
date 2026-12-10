import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../models/suggestion.dart';
import '../providers.dart';
import '../services/app_config.dart';
import '../services/photo_source.dart';
import '../theme.dart';
import '../widgets/macro_widgets.dart';
import '../widgets/note_input.dart';

/// "Ideas" tab: what is left today, what the user has at hand, and three
/// meal suggestions from Claude. Results live in [suggestionsProvider] so they
/// survive tab switches; the Log it action hands text back through [onLogIt].
class IdeasScreen extends ConsumerStatefulWidget {
  const IdeasScreen({
    super.key,
    required this.onOpenSettings,
    required this.onLogIt,
    this.refreshToken = 0,
  });
  final Future<void> Function() onOpenSettings;

  /// Home bumps it whenever it reloads today's meals, so the strip follows.
  final int refreshToken;
  final void Function(String text) onLogIt;

  @override
  ConsumerState<IdeasScreen> createState() => _IdeasScreenState();
}

class _IdeasScreenState extends ConsumerState<IdeasScreen> {
  final _note = TextEditingController();
  Uint8List? _photo;
  bool _busy = false;
  MacroGoals _goals = const MacroGoals();
  MacroTotals _totals = const MacroTotals();

  @override
  void initState() {
    super.initState();
    _loadToday();
  }

  @override
  void didUpdateWidget(IdeasScreen old) {
    super.didUpdateWidget(old);
    if (old.refreshToken != widget.refreshToken) _loadToday();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _loadToday() async {
    final goals = await ref.read(appConfigProvider).macroGoals();
    final meals = await ref.read(mealRepositoryProvider).forDay(DateTime.now());
    if (!mounted) return;
    setState(() {
      _goals = goals;
      _totals = MacroTotals.of(meals);
    });
  }

  bool get _anyGoal =>
      _goals.kcal != null ||
      _goals.proteinG != null ||
      _goals.carbsG != null ||
      _goals.fatG != null;

  Future<void> _settings() async {
    await widget.onOpenSettings();
    if (mounted) await _loadToday();
  }

  Future<void> _pick(Future<Uint8List?> Function(PhotoSource) pick) async {
    final bytes = await pick(ref.read(photoSourceProvider));
    if (bytes == null || !mounted) return;
    setState(() => _photo = bytes);
  }

  Future<void> _suggest() async {
    // Set before any await: a second quick tap must not start a second call.
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _suggestOnce();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _suggestOnce() async {
    // Same gate as Analyze: no key, no call.
    if (await ref.read(appConfigProvider).apiKey() == null) {
      if (!mounted) return;
      final open = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          key: const Key('settings-prompt'),
          title: const Text('API key needed'),
          content: const Text('Add your Anthropic API key in Settings first.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('settings-prompt-open'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Open Settings'),
            ),
          ],
        ),
      );
      if (open == true) await _settings();
      return;
    }
    final text = _note.text.trim();
    await _loadToday();
    await ref
        .read(suggestionsProvider.notifier)
        .suggest(note: text.isEmpty ? null : text, photo: _photo);
  }

  Widget _left(String key, String label, int? goal, double eaten, String unit) {
    if (goal == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final diff = goal - eaten;
    final over = diff < 0;
    return Expanded(
      child: Column(
        children: [
          Text(label, style: theme.textTheme.labelMedium),
          const SizedBox(height: Space.xs),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              over
                  ? '+${fmtGrams(-diff)} over'
                  : '${fmtGrams(diff)} $unit left',
              key: Key(key),
              style: theme.textTheme.labelLarge,
            ),
          ),
        ],
      ),
    );
  }

  Widget _leftCard() {
    final theme = Theme.of(context);
    if (!_anyGoal) {
      return Card(
        key: const Key('ideas-set-goals'),
        child: Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Set goals to get targeted ideas',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              const SizedBox(width: Space.sm),
              FilledButton.tonal(
                key: const Key('ideas-settings'),
                style: FilledButton.styleFrom(minimumSize: const Size(64, 40)),
                onPressed: _settings,
                child: const Text('Settings'),
              ),
            ],
          ),
        ),
      );
    }
    return Card(
      key: const Key('ideas-left'),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Left today', style: theme.textTheme.titleSmall),
            const SizedBox(height: Space.md),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _left('left-kcal', 'kcal', _goals.kcal, _totals.kcal, 'kcal'),
                _left(
                  'left-protein',
                  'Protein',
                  _goals.proteinG,
                  _totals.proteinG,
                  'g',
                ),
                _left(
                  'left-carbs',
                  'Carbs',
                  _goals.carbsG,
                  _totals.carbsG,
                  'g',
                ),
                _left('left-fat', 'Fat', _goals.fatG, _totals.fatG, 'g'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _photoButton(Key key, IconData icon, String label, VoidCallback tap) =>
      Expanded(
        child: FilledButton.tonalIcon(
          key: key,
          style: FilledButton.styleFrom(
            minimumSize: const Size(64, 48),
            maximumSize: const Size(double.infinity, 48),
          ),
          icon: Icon(icon),
          label: Text(label),
          onPressed: tap,
        ),
      );

  Widget _thumb() => Padding(
    padding: const EdgeInsets.only(top: Space.md),
    child: AspectRatio(
      aspectRatio: 16 / 9,
      child: Stack(
        key: const Key('ideas-photo'),
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.card),
            child: Image.memory(
              _photo!,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) =>
                  const ColoredBox(color: Colors.black12),
            ),
          ),
          Positioned(
            top: Space.sm,
            right: Space.sm,
            child: IconButton.filled(
              key: const Key('ideas-photo-remove'),
              visualDensity: VisualDensity.compact,
              tooltip: 'Remove photo',
              icon: const Icon(Icons.close, size: 18),
              onPressed: () => setState(() => _photo = null),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _results(SuggestionsState s) {
    final theme = Theme.of(context);
    if (s.error != null) {
      return Card(
        key: const Key('ideas-error'),
        child: Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: Row(
            children: [
              Expanded(child: Text(s.error!)),
              TextButton(
                key: const Key('ideas-retry'),
                onPressed: () => ref.read(suggestionsProvider.notifier).retry(),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }
    final results = s.results;
    if (results == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < results.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.md),
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: Key('suggestion-$i'),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => SuggestionDetailScreen(
                      suggestion: results[i],
                      onLogIt: widget.onLogIt,
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(Space.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(results[i].name, style: theme.textTheme.titleMedium),
                      const SizedBox(height: Space.xs),
                      Text(results[i].why, style: theme.textTheme.bodyMedium),
                      const SizedBox(height: Space.md),
                      _MacroChips(results[i], key: Key('suggestion-macros-$i')),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(suggestionsProvider);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        Space.page,
        Space.sm,
        Space.page,
        Space.xl,
      ),
      children: [
        _leftCard(),
        const SizedBox(height: Space.xl),
        Text(
          'What do you have?',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: Space.sm),
        NoteInput(
          controller: _note,
          fieldKey: const Key('ideas-field'),
          micKey: const Key('ideas-mic'),
          hint: 'Fridge contents or restaurant menu',
          minLines: 3,
          maxLines: 6,
        ),
        const SizedBox(height: Space.md),
        Row(
          children: [
            _photoButton(
              const Key('ideas-camera'),
              Icons.photo_camera_outlined,
              'Camera',
              () => _pick((p) => p.fromCamera()),
            ),
            const SizedBox(width: Space.md),
            _photoButton(
              const Key('ideas-gallery'),
              Icons.photo_library_outlined,
              'Gallery',
              () => _pick((p) => p.fromGallery()),
            ),
          ],
        ),
        if (_photo != null) _thumb(),
        const SizedBox(height: Space.lg),
        FilledButton(
          key: const Key('ideas-suggest'),
          onPressed: s.loading || _busy ? null : _suggest,
          child: s.loading
              ? const SizedBox(
                  key: Key('ideas-loading'),
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Suggest meals'),
        ),
        const SizedBox(height: Space.xl),
        _results(s),
      ],
    );
  }
}

class _MacroChips extends StatelessWidget {
  const _MacroChips(this.s, {super.key});
  final Suggestion s;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    Widget chip(Color c, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        MacroDot(c),
        const SizedBox(width: 4),
        Text(text, style: style),
      ],
    );
    return Wrap(
      spacing: Space.md,
      runSpacing: Space.xs,
      children: [
        Text('${fmtKcal(s.kcal)} kcal', style: style),
        chip(MacroColors.protein, '${fmtGrams(s.proteinG)}P'),
        chip(MacroColors.carbs, '${fmtGrams(s.carbsG)}C'),
        chip(MacroColors.fat, '${fmtGrams(s.fatG)}F'),
      ],
    );
  }
}

/// Full page for one idea: ingredients, steps, macros and a pinned Log it.
class SuggestionDetailScreen extends StatelessWidget {
  const SuggestionDetailScreen({
    super.key,
    required this.suggestion,
    required this.onLogIt,
  });
  final Suggestion suggestion;
  final void Function(String text) onLogIt;

  Widget _section(
    BuildContext context,
    Key key,
    String title,
    List<String> lines, {
    bool numbered = false,
  }) {
    final theme = Theme.of(context);
    return Padding(
      key: key,
      padding: const EdgeInsets.only(top: Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(height: Space.sm),
          for (var i = 0; i < lines.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.sm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 24,
                    child: Text(numbered ? '${i + 1}.' : '•'),
                  ),
                  Expanded(child: Text(lines[i])),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Idea')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          Space.page,
          Space.sm,
          Space.page,
          Space.xl,
        ),
        children: [
          Text(suggestion.name, style: theme.textTheme.titleLarge),
          const SizedBox(height: Space.xs),
          Text(suggestion.why, style: theme.textTheme.bodyMedium),
          const SizedBox(height: Space.md),
          _MacroChips(suggestion),
          _section(
            context,
            const Key('detail-ingredients'),
            'Ingredients',
            suggestion.ingredients,
          ),
          if (suggestion.steps.isNotEmpty)
            _section(
              context,
              const Key('detail-steps'),
              'Steps',
              suggestion.steps,
              numbered: true,
            ),
        ],
      ),
      // SafeArea keeps the button above the Android nav bar.
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.page,
            Space.sm,
            Space.page,
            Space.md,
          ),
          child: FilledButton(
            key: const Key('suggestion-log-it'),
            onPressed: () {
              Navigator.of(context).pop();
              onLogIt(suggestion.logText);
            },
            child: const Text('Log it'),
          ),
        ),
      ),
    );
  }
}
