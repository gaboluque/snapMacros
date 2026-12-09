import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../models/meal.dart';
import '../providers.dart';
import '../services/macro_estimator.dart';
import '../theme.dart';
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
  });
  final Meal draft;
  final Uint8List? photo;
  final Uint8List? thumbnail;
  final bool editing;

  @override
  ConsumerState<ConfirmScreen> createState() => _ConfirmScreenState();
}

class _ConfirmScreenState extends ConsumerState<ConfirmScreen> {
  static const _step = 0.25;
  static const _gramStep = 5.0;

  /// Null when there is no photo to show or re-send.
  Uint8List? get _photo {
    final p = widget.photo;
    return p == null || p.isEmpty ? null : p;
  }

  late Meal _meal;
  late List<double>
  _original; // Claude's quantity per item, for the slider range
  late List<double> _originalGrams; // same, for the grams slider range
  int? _editing;
  // The expanded card edits this copy; totals only move on its Save.
  MealItem? _draft;
  bool _grams = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _adopt(widget.draft);
  }

  void _adopt(Meal meal) {
    _meal = meal;
    _original = meal.items.map((i) => i.quantity).toList();
    _originalGrams = meal.items.map((i) => i.grams).toList();
    // Low confidence: put the first item in front of the user.
    _editing = meal.confidence == Confidence.low && meal.items.isNotEmpty
        ? 0
        : null;
    _draft = _editing == null ? null : meal.items[_editing!];
    _grams = false;
  }

  void _toggle(int i) => setState(() {
    final open = _editing != i;
    _editing = open ? i : null;
    _draft = open ? _meal.items[i] : null;
    _grams = false;
  });

  void _saveItem(int i) {
    final items = List.of(_meal.items)..[i] = _draft!;
    setState(() {
      _meal = _meal.copyWith(items: items);
      _editing = null;
      _draft = null;
      _grams = false;
    });
  }

  Future<void> _confirmDelete(int i) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove this item?'),
        content: Text(_meal.items[i].food),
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
    if (ok == true && mounted) _deleteItem(i);
  }

  void _setDraft(MealItem item) => setState(() => _draft = item);

  void _deleteItem(int i) {
    final items = List.of(_meal.items)..removeAt(i);
    setState(() {
      _original.removeAt(i);
      _originalGrams.removeAt(i);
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
      final result = await ref
          .read(macroEstimatorProvider)
          .estimate(_photo, note: note, currentItems: _meal.items);
      if (!mounted) return;
      setState(
        () => _adopt(
          _meal.copyWith(
            name: result.name,
            confidence: result.confidence,
            assumptions: result.assumptions,
            items: result.items,
          ),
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
      await foods.upsertItems(_meal.items);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            saved.synced
                ? 'Logged to Health Connect'
                : 'Saved, but not synced to Health Connect. Retry from Home.',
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

  void _nudge(double delta) {
    final item = _draft!;
    // Never reach 0: removing an item is the delete button's job.
    _setDraft(item.withQuantity(math.max(_step, item.quantity + delta)));
  }

  Widget _slider(int i) {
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
    return Column(
      children: [
        Slider(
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
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            ChoiceChip(
              key: const Key('unit-portions'),
              label: const Text('portions'),
              selected: !useGrams,
              onSelected: (_) => setState(() => _grams = false),
            ),
            const SizedBox(width: 8),
            if (perPortion > 0)
              ChoiceChip(
                key: const Key('unit-grams'),
                label: const Text('grams'),
                selected: useGrams,
                onSelected: (_) => setState(() => _grams = true),
              ),
          ],
        ),
      ],
    );
  }

  Widget _expanded(int i) {
    final theme = Theme.of(context);
    final item = _draft!;
    return Column(
      children: [
        Row(
          children: [
            IconButton.filledTonal(
              key: Key('item-dec-$i'),
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.remove),
              tooltip: 'Less',
              onPressed: () => _nudge(-_step),
            ),
            const SizedBox(width: 6),
            SizedBox(
              width: 64,
              child: _NumberField(
                fieldKey: Key('item-qty-$i'),
                value: item.quantity,
                decimals: 2,
                onValid: (v) => _setDraft(item.withQuantity(v)),
              ),
            ),
            const SizedBox(width: 6),
            IconButton.filledTonal(
              key: Key('item-inc-$i'),
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.add),
              tooltip: 'More',
              onPressed: () => _nudge(_step),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                item.unitLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            ),
            SizedBox(
              width: 76,
              child: _NumberField(
                fieldKey: Key('item-grams-$i'),
                value: item.grams,
                decimals: 1,
                suffix: 'g',
                onValid: (v) => _setDraft(item.withGrams(v)),
              ),
            ),
            const SizedBox(width: 12),
          ],
        ),
        _slider(i),
        Row(
          children: [
            TextButton.icon(
              key: Key('item-delete-$i'),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Delete'),
              onPressed: () => _confirmDelete(i),
            ),
            const Spacer(),
            FilledButton(
              key: Key('item-save-$i'),
              onPressed: () => _saveItem(i),
              child: const Text('Save'),
            ),
            const SizedBox(width: 12),
          ],
        ),
      ],
    );
  }

  Widget _itemCard(int i) {
    final theme = Theme.of(context);
    final item = _meal.items[i];
    final open = _editing == i && _draft != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        margin: EdgeInsets.zero,
        color: open ? theme.colorScheme.secondaryContainer : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 0, 8),
          child: Column(
            children: [
              InkWell(
                key: Key('item-$i'),
                borderRadius: BorderRadius.circular(8),
                onTap: () => _toggle(i),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 8, 12, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.food,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${fmt(item.grams)} g',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(width: 12),
                      Text(
                        '${fmt(item.kcal)} kcal',
                        key: Key('item-kcal-$i'),
                        style: theme.textTheme.titleSmall,
                      ),
                    ],
                  ),
                ),
              ),
              if (open) _expanded(i),
            ],
          ),
        ),
      ),
    );
  }

  Widget _macroColumn(String label, String key, double g, Color color) =>
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                MacroDot(color),
                const SizedBox(width: 6),
                Text(label, style: Theme.of(context).textTheme.labelMedium),
              ],
            ),
            Text(
              '${fmt(g)} g',
              key: Key('total-$key'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ],
        ),
      );

  Widget _secondary(String key, String label, double? value) => Text(
    '$label ${value == null ? '–' : '${fmt(value)} g'}',
    key: Key('total-$key'),
    style: Theme.of(context).textTheme.bodySmall,
  );

  Widget _header(BuildContext context) {
    final theme = Theme.of(context);
    final title = Text(widget.editing ? 'Edit meal' : 'Confirm meal');
    final photo = _photo;
    if (photo == null) {
      return SliverMainAxisGroup(
        slivers: [
          SliverAppBar(pinned: true, title: title),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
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
    return SliverAppBar(
      pinned: true,
      expandedHeight: 160,
      title: title,
      flexibleSpace: FlexibleSpaceBar(
        collapseMode: CollapseMode.pin,
        background: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: theme.colorScheme.surfaceContainerHighest),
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
            Positioned(
              left: 16,
              right: 16,
              bottom: 8,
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
        ),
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
        ? MacroColors.warning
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
    return Scaffold(
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(),
          Expanded(
            child: CustomScrollView(
              slivers: [
                _header(context),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_busy)
                          const Padding(
                            padding: EdgeInsets.only(bottom: 8),
                            child: Text('Estimating…', key: Key('estimating')),
                          ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: Text(
                                '${fmt(_meal.kcal)} kcal',
                                key: const Key('total-kcal'),
                                style: theme.textTheme.headlineMedium,
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                _secondary('fiber', 'Fiber', _meal.fiberG),
                                _secondary('sugar', 'Sugar', _meal.sugarG),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        MacroBar(
                          proteinG: _meal.proteinG,
                          carbsG: _meal.carbsG,
                          fatG: _meal.fatG,
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            _macroColumn(
                              'Protein',
                              'protein',
                              _meal.proteinG,
                              MacroColors.protein,
                            ),
                            _macroColumn(
                              'Carbs',
                              'carbs',
                              _meal.carbsG,
                              MacroColors.carbs,
                            ),
                            _macroColumn(
                              'Fat',
                              'fat',
                              _meal.fatG,
                              MacroColors.fat,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        _confidence(),
                        if (_meal.assumptions.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4, left: 28),
                            child: Text(
                              _meal.assumptions,
                              key: const Key('assumptions'),
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                        const SizedBox(height: 8),
                        Wrap(
                          key: const Key('meal-type'),
                          spacing: 8,
                          children: [
                            for (final t in MealType.values)
                              ChoiceChip(
                                key: Key('meal-type-${t.name}'),
                                label: Text(
                                  t.name[0].toUpperCase() + t.name.substring(1),
                                ),
                                selected: _meal.type == t,
                                onSelected: (_) => setState(
                                  () => _meal = _meal.copyWith(type: t),
                                ),
                              ),
                            ActionChip(
                              key: const Key('meal-time'),
                              avatar: const Icon(Icons.schedule, size: 18),
                              label: Text(
                                MaterialLocalizations.of(
                                  context,
                                ).formatTimeOfDay(
                                  TimeOfDay.fromDateTime(_meal.time),
                                ),
                              ),
                              onPressed: _pickTime,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        for (var i = 0; i < _meal.items.length; i++)
                          _itemCard(i),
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
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Row(
              children: [
                IconButton(
                  key: const Key('discard-button'),
                  icon: const Icon(Icons.delete_outline),
                  tooltip: 'Discard',
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                ),
                if (!widget.editing)
                  TextButton(
                    key: const Key('reanalyze-button'),
                    onPressed: _busy ? null : _reanalyze,
                    child: const Text('Re-analyze'),
                  ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    key: const Key('save-button'),
                    onPressed: _busy || _meal.items.isEmpty ? null : _save,
                    child: const Text('Save'),
                  ),
                ),
              ],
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
    this.suffix,
  });
  final Key fieldKey;
  final double value;
  final int decimals;
  final String? suffix;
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
    decoration: InputDecoration(
      isDense: true,
      suffixText: widget.suffix,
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
