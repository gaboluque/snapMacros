import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../models/meal.dart';
import '../providers.dart';
import '../services/macro_estimator.dart';
import '../services/meal_repository.dart';
import '../theme.dart';
import '../widgets/food_picker_sheet.dart';
import '../widgets/macro_widgets.dart';
import '../widgets/note_input.dart';

/// Review, edit and save a meal. Nothing is written until Save.
///
/// [photo] is the prepared JPEG (or the stored thumbnail when [editing] a
/// saved meal, where Save overwrites the same record). Null or empty means
/// a text-only meal: no photo header and nothing to re-send.
class ConfirmScreen extends ConsumerStatefulWidget {
  const ConfirmScreen({
    super.key,
    required this.draft,
    this.photo,
    this.thumbnail,
    this.editing = false,
    this.foodItems = 0,
  });
  final Meal draft;
  final Uint8List? photo;
  final Uint8List? thumbnail;
  final bool editing;

  /// The first this-many items came from My foods: Re-analyze keeps them
  /// and replaces only Claude's.
  final int foodItems;

  @override
  ConsumerState<ConfirmScreen> createState() => _ConfirmScreenState();
}

class _ConfirmScreenState extends ConsumerState<ConfirmScreen> {
  static const _step = 0.25;
  static const _portionButtonStep = 0.5;
  static const _gramStep = 5.0;

  /// Null when there is no photo to show or re-send.
  Uint8List? get _photo {
    final p = widget.photo;
    return p == null || p.isEmpty ? null : p;
  }

  late Meal _meal;

  /// What the screen opened with: a saved meal is dirty only once changed.
  late final String _initialJson = jsonEncode(widget.draft.toJson());
  late List<double>
  _original; // Claude's quantity per item, for the slider range
  late List<double> _originalGrams; // same, for the grams slider range
  /// Parallel to the items: true when the item came from My foods.
  late List<bool> _fromFoods;
  int? _editing;
  // The expanded card edits this copy; totals only move on its Save.
  MealItem? _draft;
  bool _grams = false;
  bool _busy = false;

  /// Rebuilds the open editor sheet too: it lives in its own route, so the
  /// screen's setState alone does not reach it.
  StateSetter? _sheetSet;

  @override
  void initState() {
    super.initState();
    _adopt(
      widget.draft,
      fromFoods: [
        for (var i = 0; i < widget.draft.items.length; i++)
          i < widget.foodItems,
      ],
    );
  }

  void _adopt(Meal meal, {required List<bool> fromFoods}) {
    _meal = meal;
    _fromFoods = fromFoods;
    _original = meal.items.map((i) => i.quantity).toList();
    _originalGrams = meal.items.map((i) => i.grams).toList();
    _editing = null;
    _draft = null;
    _grams = false;
    // Low confidence: put the first item in front of the user.
    if (meal.confidence == Confidence.low && meal.items.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _editing == null && _meal.items.isNotEmpty) {
          _openEditor(0);
        }
      });
    }
  }

  void _update(VoidCallback change) {
    setState(change);
    _sheetSet?.call(() {});
  }

  /// The editor is a bottom sheet over the list. It edits a copy: totals move
  /// only on its Save; closing it any other way drops the draft.
  Future<void> _openEditor(int i) async {
    setState(() {
      _editing = i;
      _draft = _meal.items[i];
      _grams = false;
    });
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => StatefulBuilder(
        builder: (_, set) {
          _sheetSet = set;
          if (_draft == null || _editing != i) return const SizedBox.shrink();
          return _sheetBody(i, sheet);
        },
      ),
    );
    _sheetSet = null;
    if (!mounted) return;
    setState(() {
      _editing = null;
      _draft = null;
      _grams = false;
    });
  }

  void _saveItem(int i, BuildContext sheet) {
    final items = List.of(_meal.items)..[i] = _draft!;
    setState(() => _meal = _meal.copyWith(items: items));
    Navigator.of(sheet).pop();
  }

  /// Adds one portion of a remembered food, with no Claude call. The same food
  /// twice is two items (simplest; the editor changes either quantity).
  Future<void> _addFromFoods() async {
    final foods = await ref.read(foodStoreProvider).list();
    if (!mounted) return;
    final picked = await showFoodPicker(context, foods);
    if (picked == null || !mounted) return;
    final item = mealItemFromFood(picked);
    setState(() {
      _meal = _meal.copyWith(items: [..._meal.items, item]);
      _original.add(item.quantity);
      _originalGrams.add(item.grams);
      _fromFoods.add(true);
    });
  }

  /// Removes the item at once (no dialog): it is cheap to undo while the
  /// meal is still a draft, so Undo is offered instead of asking.
  void _removeItem(int i, BuildContext sheet) {
    final messenger = ScaffoldMessenger.of(context);
    final item = _meal.items[i];
    final qty = _original[i];
    final grams = _originalGrams[i];
    final food = _fromFoods[i];
    _deleteItem(i);
    if (sheet.mounted) Navigator.of(sheet).pop();
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text('Removed ${item.food}'),
        duration: const Duration(seconds: 7),
        action: SnackBarAction(
          key: const Key('undo-delete-item'),
          label: 'Undo',
          onPressed: () {
            if (!mounted) return;
            setState(() {
              final at = math.min(i, _meal.items.length);
              final items = List.of(_meal.items)..insert(at, item);
              _meal = _meal.copyWith(items: items);
              _original.insert(at, qty);
              _originalGrams.insert(at, grams);
              _fromFoods.insert(at, food);
            });
          },
        ),
      ),
    );
  }

  void _setDraft(MealItem item) => _update(() => _draft = item);

  void _deleteItem(int i) {
    final items = List.of(_meal.items)..removeAt(i);
    setState(() {
      _original.removeAt(i);
      _originalGrams.removeAt(i);
      _fromFoods.removeAt(i);
      _meal = _meal.copyWith(items: items);
      final e = _editing;
      if (e == i) {
        _editing = null;
        _draft = null;
      } else if (e != null && e > i) {
        _editing = e - 1;
      }
    });
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_meal.time),
    );
    if (picked == null) return;
    final t = _meal.time;
    setState(
      () => _meal = _meal.copyWith(
        time: DateTime(t.year, t.month, t.day, picked.hour, picked.minute),
      ),
    );
  }

  Future<void> _reanalyze() async {
    final note = await showDialog<String>(
      context: context,
      builder: (_) => const _NoteDialog(),
    );
    if (note == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      // Items from My foods are the user's own values: Claude neither sees
      // nor replaces them.
      final foodItems = [
        for (var i = 0; i < _meal.items.length; i++)
          if (_fromFoods[i]) _meal.items[i],
      ];
      final claudeItems = [
        for (var i = 0; i < _meal.items.length; i++)
          if (!_fromFoods[i]) _meal.items[i],
      ];
      final result = await ref
          .read(macroEstimatorProvider)
          .estimate(_photo, note: note, currentItems: claudeItems);
      if (!mounted) return;
      setState(
        () => _adopt(
          _meal.copyWith(
            name: result.name,
            confidence: result.confidence,
            assumptions: result.assumptions,
            items: [...foodItems, ...result.items],
          ),
          fromFoods: [
            for (var i = 0; i < foodItems.length + result.items.length; i++)
              i < foodItems.length,
          ],
        ),
      );
    } on EstimatorException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    HapticFeedback.mediumImpact();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final repo = ref.read(mealRepositoryProvider);
    final foods = ref.read(foodStoreProvider);
    setState(() => _busy = true);
    try {
      final saved = widget.editing
          ? await repo.update(_meal)
          : await repo.add(_meal, thumbnailJpeg: widget.thumbnail);
      try {
        await foods.upsertItems(_meal.items);
      } on Exception catch (e) {
        // The meal is already saved; the food memory is a convenience.
        developer.log('Food memory update failed: ${e.runtimeType}');
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            saved.synced
                ? 'Logged to Health Connect'
                : 'Saved, but not synced to Health Connect.',
          ),
          action: saved.synced
              ? null
              : SnackBarAction(
                  key: const Key('save-retry'),
                  label: 'Retry',
                  onPressed: () async {
                    final again = await repo.retrySync(saved.id);
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text(
                          again?.synced == true
                              ? 'Logged to Health Connect'
                              : 'Still not synced. Try again from Home.',
                        ),
                      ),
                    );
                  },
                ),
        ),
      );
      navigator.pop();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static double _ceilToStep(double v) => _ceilTo(v, _step);
  static double _ceilTo(double v, double step) => (v / step).ceil() * step;

  /// Buttons move 0.5 portion or 5 g, never below the slider minimum:
  /// removing an item is the delete button's job.
  void _nudge(double direction) {
    final item = _draft!;
    final useGrams = _grams && item.gramsPerPortion > 0;
    _setDraft(
      useGrams
          ? item.withGrams(
              math.max(_gramStep, item.grams + direction * _gramStep),
            )
          : item.withQuantity(
              math.max(_step, item.quantity + direction * _portionButtonStep),
            ),
    );
  }

  /// 0.25 -> "0.25", 4 -> "4": slider ends are exact, unlike [fmt].
  static String _plain(double v) {
    final s = v.toStringAsFixed(2);
    return s.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  Widget _slider(int i) {
    final theme = Theme.of(context);
    final item = _draft!;
    final perPortion = item.gramsPerPortion;
    final useGrams = _grams && perPortion > 0;
    final maxPortions = math.max(
      4.0,
      math.max(_ceilToStep(_original[i] * 2), _ceilToStep(item.quantity)),
    );
    // Grams mode is a plain gram scale: 5 g steps up to 3x what Claude
    // estimated (at least 500 g), so a 150 g bowl is not stuck at quarters.
    final maxGrams = _ceilTo(
      math.max(500.0, math.max(_originalGrams[i] * 3, item.grams)),
      _gramStep,
    );
    final divisions = useGrams
        ? ((maxGrams - _gramStep) / _gramStep).round()
        : ((maxPortions - _step) / _step).round();
    final min = useGrams ? _gramStep : _step;
    final max = useGrams ? maxGrams : maxPortions;
    final current = useGrams ? item.grams : item.quantity;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    String end(double v) => useGrams ? '${fmtGrams(v)} g' : _plain(v);
    return Column(
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 6,
            tickMarkShape: SliderTickMarkShape.noTickMark,
          ),
          child: Slider(
            key: const Key('quantity-slider'),
            min: min,
            max: max,
            divisions: divisions,
            value: current.clamp(min, max),
            label: useGrams
                ? '${fmt(current)} g'
                : '${fmt(current)} ${item.unitLabel}',
            onChanged: (v) =>
                _setDraft(useGrams ? item.withGrams(v) : item.withQuantity(v)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.sm),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(end(min), key: Key('slider-min-$i'), style: muted),
              Text(end(max), key: Key('slider-max-$i'), style: muted),
            ],
          ),
        ),
      ],
    );
  }

  Widget _unitSwitch(bool useGrams) => SizedBox(
    width: double.infinity,
    child: SegmentedButton<bool>(
      key: const Key('unit-switch'),
      showSelectedIcon: false,
      segments: [
        ButtonSegment(
          value: false,
          label: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('Portions', key: const Key('unit-portions')),
          ),
        ),
        ButtonSegment(
          value: true,
          label: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('Grams', key: const Key('unit-grams')),
          ),
        ),
      ],
      selected: {useGrams},
      onSelectionChanged: (s) => _update(() => _grams = s.first),
    ),
  );

  Widget _roundButton(Key key, IconData icon, String tip, VoidCallback onTap) =>
      IconButton.filledTonal(
        key: key,
        style: IconButton.styleFrom(
          fixedSize: const Size(48, 48),
          minimumSize: const Size(48, 48),
          padding: EdgeInsets.zero,
        ),
        icon: Icon(icon),
        tooltip: tip,
        onPressed: onTap,
      );

  Widget _macroChip(String key, String letter, double g, Color color) {
    final theme = Theme.of(context);
    final word = switch (letter) {
      'P' => 'Protein',
      'C' => 'Carbs',
      _ => 'Fat',
    };
    return Semantics(
      label: '$word ${fmtGrams(g)} g',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.md,
          vertical: Space.xs,
        ),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(Radii.field),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            MacroDot(color),
            const SizedBox(width: 6),
            Text(
              '$letter ${fmtGrams(g)} g',
              key: Key(key),
              style: theme.textTheme.labelLarge,
            ),
          ],
        ),
      ),
    );
  }

  Widget _sheetBody(int i, BuildContext sheet) {
    final theme = Theme.of(context);
    final item = _draft!;
    final useGrams = _grams && item.gramsPerPortion > 0;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        Space.page,
        0,
        Space.page,
        // Clear the system nav bar, or the keyboard when it is up (the sheet
        // does not pad the bottom itself; the content scrolls above it).
        Space.lg +
            math.max(
              MediaQuery.viewPaddingOf(sheet).bottom,
              MediaQuery.viewInsetsOf(sheet).bottom,
            ),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: Space.lg),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    item.food,
                    key: Key('sheet-title-$i'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                const SizedBox(width: Space.md),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      '${fmtKcal(item.kcal)} kcal',
                      key: Key('sheet-kcal-$i'),
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (item.gramsPerPortion > 0) ...[
            _unitSwitch(useGrams),
            const SizedBox(height: Space.lg),
          ],
          // A Wrap-free row: 48 + 120 + 48 plus gaps fits 320 dp inside the
          // card; the number shrinks (Flexible) before anything overflows.
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _roundButton(
                Key('item-dec-$i'),
                Icons.remove,
                'Less',
                () => _nudge(-1),
              ),
              const SizedBox(width: Space.sm),
              Flexible(
                child: SizedBox(
                  width: 120,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      useGrams
                          ? _NumberField(
                              fieldKey: Key('item-grams-$i'),
                              value: item.grams,
                              decimals: 1,
                              style: theme.textTheme.headlineMedium,
                              onValid: (v) => _setDraft(item.withGrams(v)),
                            )
                          : _NumberField(
                              fieldKey: Key('item-qty-$i'),
                              value: item.quantity,
                              decimals: 2,
                              style: theme.textTheme.headlineMedium,
                              onValid: (v) => _setDraft(item.withQuantity(v)),
                            ),
                      Text(
                        useGrams
                            ? 'grams'
                            : '${item.unitLabel} of ${item.food.toLowerCase()}',
                        key: Key('item-unit-caption-$i'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: Space.sm),
              _roundButton(
                Key('item-inc-$i'),
                Icons.add,
                'More',
                () => _nudge(1),
              ),
            ],
          ),
          const SizedBox(height: Space.sm),
          _slider(i),
          const SizedBox(height: Space.sm),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              _macroChip(
                'item-macro-p-$i',
                'P',
                item.proteinG,
                MacroColors.protein,
              ),
              _macroChip(
                'item-macro-c-$i',
                'C',
                item.carbsG,
                MacroColors.carbs,
              ),
              _macroChip('item-macro-f-$i', 'F', item.fatG, MacroColors.fat),
            ],
          ),
          const SizedBox(height: Space.lg),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: TextButton(
                  key: Key('item-delete-$i'),
                  style: TextButton.styleFrom(
                    foregroundColor: theme.colorScheme.error,
                    minimumSize: const Size(0, 48),
                  ),
                  onPressed: () => _removeItem(i, sheet),
                  child: const Text('Delete'),
                ),
              ),
              FilledButton(
                key: Key('item-save-$i'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(88, 48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(Radii.field),
                  ),
                ),
                onPressed: () => _saveItem(i, sheet),
                child: const Text('Save'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _itemCard(int i) {
    final theme = Theme.of(context);
    final item = _meal.items[i];
    // While the sheet is open the row shows the draft too, like the sheet.
    final shown = _editing == i && _draft != null ? _draft! : item;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.sm),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('item-$i'),
          onTap: () => _openEditor(i),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Space.lg,
              vertical: Space.md,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.food,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      Text(
                        '${fmtGrams(shown.grams)} g',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Space.md),
                // Flexible + scaleDown: big kcal at large text sizes shrinks
                // instead of pushing the name out of the row.
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      '${fmtKcal(shown.kcal)} kcal',
                      key: Key('item-kcal-$i'),
                      textAlign: TextAlign.right,
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _macroTile(String label, String key, double g, Color color) =>
      Expanded(
        child: Container(
          key: Key('macro-tile-$key'),
          padding: const EdgeInsets.symmetric(
            horizontal: Space.sm,
            vertical: Space.md,
          ),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(Radii.field),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  MacroDot(color),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.xs),
              Text(
                '${fmtGrams(g)} g',
                key: Key('total-$key'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ],
          ),
        ),
      );

  Widget _secondary(String key, String label, double? value) => Text(
    '$label ${value == null ? '–' : '${fmtGrams(value)} g'}',
    key: Key('total-$key'),
    style: Theme.of(context).textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );

  /// [onPhoto]: the icon sits over the photo, so it gets a dark circle and a
  /// white glyph (the default dark icon vanishes on a dark photo).
  Widget _menu({bool onPhoto = false}) => PopupMenuButton<void>(
    key: const Key('meal-menu'),
    enabled: !_busy,
    tooltip: 'More',
    icon: onPhoto
        ? const DecoratedBox(
            key: Key('header-icon-scrim'),
            decoration: BoxDecoration(
              color: Color(0x66000000),
              shape: BoxShape.circle,
            ),
            child: Padding(
              padding: EdgeInsets.all(Space.sm),
              child: Icon(Icons.more_vert, color: Colors.white),
            ),
          )
        : null,
    itemBuilder: (_) => [
      // A saved meal is deleted (same repository path as the Home swipe); a
      // new one has nothing stored, so it is only discarded.
      if (widget.editing)
        PopupMenuItem<void>(
          key: const Key('delete-meal-menu-item'),
          onTap: _confirmDeleteMeal,
          child: const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.delete_outline),
            title: Text('Delete meal'),
          ),
        )
      else
        PopupMenuItem<void>(
          key: const Key('discard-menu-item'),
          onTap: _confirmDiscard,
          child: const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.close),
            title: Text('Discard meal'),
          ),
        ),
    ],
  );

  Future<void> _confirmDeleteMeal() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this meal?'),
        content: Text(_meal.name),
        actions: [
          TextButton(
            key: const Key('delete-cancel'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('delete-confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await ref.read(mealRepositoryProvider).delete(_meal.id);
    } on DeleteFailedException {
      messenger.showSnackBar(
        SnackBar(
          content: const Text('Could not remove it from Health Connect. Kept.'),
          action: SnackBarAction(
            key: const Key('remove-local'),
            label: 'Remove from app only',
            onPressed: () async {
              await ref
                  .read(mealRepositoryProvider)
                  .delete(_meal.id, localOnly: true);
              if (navigator.mounted) navigator.pop();
            },
          ),
        ),
      );
      return;
    }
    navigator.pop();
  }

  Future<void> _confirmDiscard() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard this meal?'),
        content: Text(
          widget.editing
              ? 'Your changes will be lost.'
              : 'It has not been saved yet.',
        ),
        actions: [
          TextButton(
            key: const Key('delete-cancel'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            key: const Key('delete-confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) Navigator.of(context).pop();
  }

  Widget _header(BuildContext context) {
    final theme = Theme.of(context);
    final title = Text(widget.editing ? 'Edit meal' : 'Confirm meal');
    final photo = _photo;
    if (photo == null) {
      return SliverMainAxisGroup(
        slivers: [
          SliverAppBar(pinned: true, title: title, actions: [_menu()]),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.page,
                Space.sm,
                Space.page,
                0,
              ),
              child: Text(
                _meal.name,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      );
    }
    const expanded = 200.0;
    final top = MediaQuery.paddingOf(context).top;
    return SliverAppBar(
      pinned: true,
      expandedHeight: expanded,
      leading: const BackButton(
        style: ButtonStyle(
          backgroundColor: WidgetStatePropertyAll(Color(0x66000000)),
          foregroundColor: WidgetStatePropertyAll(Colors.white),
        ),
      ),
      actions: [_menu(onPhoto: true)],
      // One name, in one place at a time: over the photo while expanded, as
      // the bar title once collapsed. Two overlapping labels was the bug.
      flexibleSpace: LayoutBuilder(
        builder: (context, box) {
          final range = expanded + top - (kToolbarHeight + top);
          final t = (1 - (box.maxHeight - kToolbarHeight - top) / range).clamp(
            0.0,
            1.0,
          );
          final collapsed = t > 0.6;
          return Stack(
            fit: StackFit.expand,
            children: [
              Opacity(
                opacity: 1 - t,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(
                      color: theme.colorScheme.surfaceContainerHighest,
                    ),
                    Image.memory(
                      photo,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.center,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x00000000), Color(0xCC000000)],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (collapsed)
                Positioned(
                  left: 72,
                  right: 56,
                  top: top,
                  height: kToolbarHeight,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      _meal.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                )
              else
                Positioned(
                  left: Space.page,
                  right: Space.page,
                  bottom: Space.lg,
                  child: Text(
                    _meal.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _confidence() {
    final theme = Theme.of(context);
    final low = _meal.confidence == Confidence.low;
    final (icon, text) = switch (_meal.confidence) {
      Confidence.high => (Icons.check_circle_outline, 'Good estimate'),
      Confidence.medium => (Icons.info_outline, 'Fair estimate'),
      Confidence.low => (
        Icons.warning_amber_rounded,
        'Unsure: check the items',
      ),
    };
    final color = low
        ? MacroColors.warningOf(context)
        : theme.colorScheme.onSurfaceVariant;
    return Row(
      key: Key(low ? 'confidence-badge-low' : 'confidence-badge'),
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(color: color),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // A new meal is a paid-for estimate nobody has saved yet; a saved one is
    // only at risk once edited. Back asks before dropping either.
    final dirty = !widget.editing || jsonEncode(_meal.toJson()) != _initialJson;
    return PopScope(
      canPop: !dirty || _busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmDiscard();
      },
      child: Scaffold(
        body: Column(
          children: [
            if (_busy) const LinearProgressIndicator(),
            Expanded(
              child: CustomScrollView(
                slivers: [
                  _header(context),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(Space.page),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_busy)
                            const Padding(
                              padding: EdgeInsets.only(bottom: 8),
                              child: Text(
                                'Estimating…',
                                key: Key('estimating'),
                              ),
                            ),
                          Text(
                            '${fmtKcal(_meal.kcal)} kcal',
                            key: const Key('total-kcal'),
                            style: theme.textTheme.displaySmall,
                          ),
                          const SizedBox(height: Space.md),
                          Row(
                            children: [
                              _macroTile(
                                'Protein',
                                'protein',
                                _meal.proteinG,
                                MacroColors.protein,
                              ),
                              const SizedBox(width: Space.sm),
                              _macroTile(
                                'Carbs',
                                'carbs',
                                _meal.carbsG,
                                MacroColors.carbs,
                              ),
                              const SizedBox(width: Space.sm),
                              _macroTile(
                                'Fat',
                                'fat',
                                _meal.fatG,
                                MacroColors.fat,
                              ),
                            ],
                          ),
                          const SizedBox(height: Space.sm),
                          Wrap(
                            spacing: Space.lg,
                            children: [
                              _secondary('fiber', 'Fiber', _meal.fiberG),
                              _secondary('sugar', 'Sugar', _meal.sugarG),
                            ],
                          ),
                          const SizedBox(height: Space.lg),
                          _confidence(),
                          if (_meal.assumptions.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: Space.xs,
                                left: 28,
                              ),
                              child: Text(
                                _meal.assumptions,
                                key: const Key('assumptions'),
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                          const SizedBox(height: Space.lg),
                          SizedBox(
                            width: double.infinity,
                            child: SegmentedButton<MealType>(
                              key: const Key('meal-type'),
                              showSelectedIcon: false,
                              style: const ButtonStyle(
                                padding: WidgetStatePropertyAll(
                                  EdgeInsets.symmetric(horizontal: Space.xs),
                                ),
                              ),
                              segments: [
                                for (final t in MealType.values)
                                  ButtonSegment(
                                    value: t,
                                    label: Text(
                                      t.name[0].toUpperCase() +
                                          t.name.substring(1),
                                      key: Key('meal-type-${t.name}'),
                                      maxLines: 1,
                                    ),
                                  ),
                              ],
                              selected: {_meal.type},
                              onSelectionChanged: (s) => setState(
                                () => _meal = _meal.copyWith(type: s.first),
                              ),
                            ),
                          ),
                          const SizedBox(height: Space.sm),
                          FilledButton.tonalIcon(
                            key: const Key('meal-time'),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(64, 48),
                            ),
                            icon: const Icon(Icons.schedule, size: 18),
                            label: Text(
                              MaterialLocalizations.of(context).formatTimeOfDay(
                                TimeOfDay.fromDateTime(_meal.time),
                              ),
                            ),
                            onPressed: _pickTime,
                          ),
                          const SizedBox(height: Space.lg),
                          for (var i = 0; i < _meal.items.length; i++)
                            _itemCard(i),
                          TextButton.icon(
                            key: const Key('add-from-foods'),
                            icon: const Icon(Icons.add),
                            onPressed: _busy ? null : _addFromFoods,
                            label: const Text('Add from my foods'),
                          ),
                          if (!widget.editing)
                            TextButton.icon(
                              key: const Key('reanalyze-button'),
                              icon: const Icon(Icons.refresh),
                              onPressed: _busy ? null : _reanalyze,
                              label: const Text('Re-analyze with a note'),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: Material(
          elevation: 3,
          color: theme.colorScheme.surface,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.lg,
                Space.xs,
                Space.lg,
                Space.md,
              ),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('save-button'),
                  onPressed: _busy || _meal.items.isEmpty ? null : _save,
                  child: const Text('Save'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tap-to-edit number. Valid positive input is reported at once; anything
/// else is ignored and the field reverts to [value] on blur.
class _NumberField extends StatefulWidget {
  const _NumberField({
    required this.fieldKey,
    required this.value,
    required this.decimals,
    required this.onValid,
    this.style,
  });
  final Key fieldKey;
  final double value;
  final int decimals;
  final TextStyle? style;
  final ValueChanged<double> onValid;

  @override
  State<_NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<_NumberField> {
  late final TextEditingController _c = TextEditingController(text: _show());
  late final FocusNode _focus = FocusNode()..addListener(_onFocus);

  String _show() {
    final s = widget.value.toStringAsFixed(widget.decimals);
    return s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
  }

  static double? _parse(String t) {
    final v = double.tryParse(t.trim().replaceAll(',', '.'));
    return v != null && v.isFinite && v > 0 ? v : null;
  }

  void _onFocus() {
    if (!_focus.hasFocus) _c.text = _show();
  }

  @override
  void didUpdateWidget(_NumberField old) {
    super.didUpdateWidget(old);
    // Keep what the user is typing when it already means the new value
    // ("1.2" must not be rewritten to "1.2" rounded differently mid-edit).
    final typed = _parse(_c.text);
    final same =
        typed != null &&
        (typed - widget.value).abs() <= 1e-6 * widget.value.abs();
    if (!same) _c.text = _show();
  }

  @override
  void dispose() {
    _focus.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    key: widget.fieldKey,
    controller: _c,
    focusNode: _focus,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    textAlign: TextAlign.center,
    style: widget.style,
    decoration: InputDecoration(
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
    ),
    onChanged: (t) {
      final v = _parse(t);
      if (v != null) widget.onValid(v);
    },
  );
}

class _NoteDialog extends StatefulWidget {
  const _NoteDialog();

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Re-analyze with a note'),
    content: NoteInput(
      controller: _controller,
      fieldKey: const Key('note-field'),
      micKey: const Key('note-mic'),
      hint: '200 g chicken, 1 tbsp oil',
      autofocus: true,
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        key: const Key('reanalyze-submit'),
        onPressed: () => Navigator.of(context).pop(_controller.text),
        child: const Text('Re-analyze'),
      ),
    ],
  );
}
