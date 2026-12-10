import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:uuid/uuid.dart';

import '../format.dart';
import '../models/meal.dart';
import '../providers.dart';
import '../services/food_store.dart';
import '../services/photo_source.dart';
import '../theme.dart';
import '../widgets/claude_gate.dart';
import '../widgets/food_picker_sheet.dart';
import '../widgets/note_input.dart';
import 'analyze_screen.dart';
import 'settings_screen.dart';

/// One screen to describe a meal: type or dictate, and/or attach a photo.
/// Analyze is enabled when there is text or a photo. Pops with the
/// [AnalysisResult] once analysis succeeds; backing out of the analysis
/// returns here with the text and photo intact.
class ComposerScreen extends ConsumerStatefulWidget {
  const ComposerScreen({super.key, this.initialText});

  /// Prefills the note (an idea from the Ideas tab); still fully editable.
  final String? initialText;

  @override
  ConsumerState<ComposerScreen> createState() => _ComposerScreenState();
}

class _ComposerScreenState extends ConsumerState<ComposerScreen> {
  late final _text = TextEditingController(text: widget.initialText);
  Uint8List? _photo;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// Foods picked from My foods; merged into the meal, never sent to Claude.
  final _foods = <FoodEntry>[];

  /// Anything the user would lose by leaving.
  bool get _dirty =>
      _text.text.trim() != (widget.initialText ?? '').trim() ||
      _photo != null ||
      _foods.isNotEmpty;

  Future<void> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard this meal?'),
        content: const Text('What you entered here will be lost.'),
        actions: [
          TextButton(
            key: const Key('composer-discard-keep'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            key: const Key('composer-discard-confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.of(context).pop();
  }

  bool get _hasInput => _text.text.trim().isNotEmpty || _photo != null;
  bool get _canAnalyze => _hasInput || _foods.isNotEmpty;

  Future<void> _pick(Future<Uint8List?> Function(PhotoSource) pick) async {
    final bytes = await pick(ref.read(photoSourceProvider));
    if (bytes == null || !mounted) return;
    setState(() => _photo = bytes);
  }

  Future<void> _analyze() async {
    final picked = [for (final f in _foods) mealItemFromFood(f)];
    if (!_hasInput) {
      // Foods only: no Claude call and no API key.
      final now = DateTime.now();
      Navigator.of(context).pop(
        AnalysisResult(
          draft: Meal(
            id: const Uuid().v4(),
            name: _foods.first.name,
            confidence: Confidence.high,
            assumptions: '',
            type: defaultMealTypeFor(now),
            time: now,
            items: picked,
          ),
          foodItems: picked.length,
        ),
      );
      return;
    }
    // Key and consent are checked here, only when Claude is really needed.
    if (!await ensureClaudeReady(
      context,
      ref,
      openSettings: () => Navigator.of(
        context,
      ).push<void>(MaterialPageRoute(builder: (_) => const SettingsScreen())),
    )) {
      return;
    }
    if (!mounted) return;
    final text = _text.text.trim();
    final result = await Navigator.of(context).push<AnalysisResult>(
      MaterialPageRoute(
        builder: (_) =>
            AnalyzeScreen(photo: _photo, note: text.isEmpty ? null : text),
      ),
    );
    if (result == null || !mounted) return;
    // One list to review: the picked foods, then Claude's items.
    Navigator.of(context).pop(
      AnalysisResult(
        draft: result.draft.copyWith(items: [...picked, ...result.draft.items]),
        photo: result.photo,
        thumbnail: result.thumbnail,
        foodItems: picked.length,
      ),
    );
  }

  Future<void> _addFood() async {
    final foods = await ref.read(foodStoreProvider).list();
    if (!mounted) return;
    final picked = await showFoodPicker(context, foods);
    if (picked == null || !mounted) return;
    setState(() => _foods.add(picked));
  }

  Widget _foodRows() {
    final theme = Theme.of(context);
    return Column(
      children: [
        for (var i = 0; i < _foods.length; i++)
          Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: Container(
              key: Key('composer-food-$i'),
              padding: const EdgeInsets.only(left: Space.lg),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(Radii.field),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _foods[i].name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                  Flexible(
                    child: Text(
                      '${fmtKcal(_foods[i].kcal)} kcal',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  IconButton(
                    key: Key('composer-food-remove-$i'),
                    tooltip: 'Remove',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => setState(() => _foods.removeAt(i)),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _thumb() {
    final photo = _photo!;
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: Stack(
        key: const Key('composer-photo'),
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.card),
            child: Image.memory(
              photo,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (ctx, _, _) => ColoredBox(
                color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
              ),
            ),
          ),
          Positioned(
            top: Space.sm,
            right: Space.sm,
            child: IconButton.filled(
              key: const Key('composer-photo-remove'),
              visualDensity: VisualDensity.compact,
              tooltip: 'Remove photo',
              icon: const Icon(Icons.close, size: 18),
              onPressed: () => setState(() => _photo = null),
            ),
          ),
        ],
      ),
    );
  }

  Widget _photoButton(Key key, IconData icon, String label, VoidCallback tap) =>
      Expanded(
        child: FilledButton.tonalIcon(
          key: key,
          style: FilledButton.styleFrom(
            minimumSize: const Size(64, 56),
            maximumSize: const Size(double.infinity, 56),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Radii.field),
            ),
          ),
          icon: Icon(icon),
          label: Text(label),
          onPressed: tap,
        ),
      );

  // The body (not bottomNavigationBar) holds the Analyze bar: the Scaffold
  // shrinks the body by the keyboard inset, a bottom bar would stay behind it.
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_dirty,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _confirmLeave();
    },
    child: Scaffold(
      appBar: AppBar(title: const Text('Log a meal')),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                Space.page,
                Space.sm,
                Space.page,
                Space.lg,
              ),
              children: [
                NoteInput(
                  controller: _text,
                  fieldKey: const Key('composer-field'),
                  micKey: const Key('composer-mic'),
                  hint: 'What did you eat? e.g. 200 g chicken, 1 tbsp oil',
                  autofocus: true,
                  minLines: 5,
                  maxLines: 10,
                ),
                const SizedBox(height: Space.lg),
                Row(
                  children: [
                    _photoButton(
                      const Key('composer-camera'),
                      Icons.photo_camera_outlined,
                      'Camera',
                      () => _pick((s) => s.fromCamera()),
                    ),
                    const SizedBox(width: Space.md),
                    _photoButton(
                      const Key('composer-gallery'),
                      Icons.photo_library_outlined,
                      'Gallery',
                      () => _pick((s) => s.fromGallery()),
                    ),
                  ],
                ),
                const SizedBox(height: Space.md),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    key: const Key('composer-add-from-foods'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(64, 56),
                      maximumSize: const Size(double.infinity, 56),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(Radii.field),
                      ),
                    ),
                    icon: const Icon(Icons.restaurant_menu),
                    label: const Text('Add from my foods'),
                    onPressed: _addFood,
                  ),
                ),
                _foodRows(),
                if (_photo != null) ...[
                  const SizedBox(height: Space.lg),
                  _thumb(),
                ],
              ],
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.page,
                Space.sm,
                Space.page,
                Space.lg,
              ),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('composer-analyze'),
                  onPressed: _canAnalyze ? _analyze : null,
                  child: Text(
                    _hasInput || _foods.isEmpty ? 'Analyze' : 'Review',
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
