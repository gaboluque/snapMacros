import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../models/meal.dart';
import '../providers.dart';
import '../services/macro_estimator.dart';

/// Review, edit and save a meal. Nothing is written until Save.
///
/// [photo] is the prepared JPEG (or the stored thumbnail when [editing] a
/// saved meal, where Save overwrites the same record).
class ConfirmScreen extends ConsumerStatefulWidget {
  const ConfirmScreen({
    super.key,
    required this.draft,
    required this.photo,
    this.thumbnail,
    this.editing = false,
  });
  final Meal draft;
  final Uint8List photo;
  final Uint8List? thumbnail;
  final bool editing;

  @override
  ConsumerState<ConfirmScreen> createState() => _ConfirmScreenState();
}

class _ConfirmScreenState extends ConsumerState<ConfirmScreen> {
  static const _step = 0.25;

  late Meal _meal;
  late List<double>
  _original; // Claude's quantity per item, for the slider range
  int? _editing;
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
    // Low confidence: put the first item in front of the user.
    _editing = meal.confidence == Confidence.low && meal.items.isNotEmpty
        ? 0
        : null;
    _grams = false;
  }

  void _setItem(int i, MealItem item) {
    final items = List.of(_meal.items)..[i] = item;
    setState(() => _meal = _meal.copyWith(items: items));
  }

  void _deleteItem(int i) {
    final items = List.of(_meal.items)..removeAt(i);
    setState(() {
      _original.removeAt(i);
      _meal = _meal.copyWith(items: items);
      final e = _editing;
      if (e == i) {
        _editing = null;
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
          .estimate(widget.photo, note: note, currentItems: _meal.items);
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
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final repo = ref.read(mealRepositoryProvider);
    setState(() => _busy = true);
    try {
      final saved = widget.editing
          ? await repo.update(_meal)
          : await repo.add(_meal, thumbnailJpeg: widget.thumbnail);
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

  static double _ceilToStep(double v) => (v / _step).ceil() * _step;

  Widget _editor(int i) {
    final item = _meal.items[i];
    final perPortion = item.gramsPerPortion;
    final useGrams = _grams && perPortion > 0;
    final maxPortions = math.max(
      4.0,
      math.max(_ceilToStep(_original[i] * 2), _ceilToStep(item.quantity)),
    );
    final divisions = ((maxPortions - _step) / _step).round();
    final min = useGrams ? perPortion * _step : _step;
    final max = useGrams ? perPortion * maxPortions : maxPortions;
    final current = useGrams ? item.grams : item.quantity;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Expanded(
              child: Slider(
                key: const Key('quantity-slider'),
                min: min,
                max: max,
                divisions: divisions,
                value: current.clamp(min, max),
                label: useGrams
                    ? '${fmt(current)} g'
                    : '${fmt(current)} ${item.unitLabel}',
                onChanged: (v) => _setItem(
                  i,
                  useGrams ? item.withGrams(v) : item.withQuantity(v),
                ),
              ),
            ),
            ChoiceChip(
              key: const Key('unit-portions'),
              label: const Text('portions'),
              selected: !useGrams,
              onSelected: (_) => setState(() => _grams = false),
            ),
            const SizedBox(width: 4),
            if (perPortion > 0)
              ChoiceChip(
                key: const Key('unit-grams'),
                label: const Text('grams'),
                selected: useGrams,
                onSelected: (_) => setState(() => _grams = true),
              ),
          ],
        ),
      ),
    );
  }

  Widget _total(String key, String label, double? value, String unit) => Text(
    '$label ${value == null ? '–' : '${fmt(value)} $unit'}',
    key: Key('total-$key'),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final low = _meal.confidence == Confidence.low;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.editing ? 'Edit meal' : 'Confirm meal'),
      ),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_busy)
                    const Padding(
                      padding: EdgeInsets.all(8),
                      child: Text('Estimating…', key: Key('estimating')),
                    ),
                  if (widget.photo.isNotEmpty)
                    SizedBox(
                      height: 96,
                      width: double.infinity,
                      child: Image.memory(
                        widget.photo,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) =>
                            const Icon(Icons.image_not_supported),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _meal.name,
                            style: theme.textTheme.titleLarge,
                          ),
                        ),
                        Chip(
                          key: Key(
                            low ? 'confidence-badge-low' : 'confidence-badge',
                          ),
                          label: Text('Confidence: ${_meal.confidence.name}'),
                          backgroundColor: low
                              ? theme.colorScheme.errorContainer
                              : null,
                        ),
                      ],
                    ),
                  ),
                  if (_meal.assumptions.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Text(
                        _meal.assumptions,
                        key: const Key('assumptions'),
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        DropdownButton<MealType>(
                          key: const Key('meal-type'),
                          value: _meal.type,
                          items: [
                            for (final t in MealType.values)
                              DropdownMenuItem(value: t, child: Text(t.name)),
                          ],
                          onChanged: (t) =>
                              setState(() => _meal = _meal.copyWith(type: t)),
                        ),
                        const Spacer(),
                        TextButton.icon(
                          key: const Key('meal-time'),
                          icon: const Icon(Icons.schedule),
                          label: Text(
                            MaterialLocalizations.of(context).formatTimeOfDay(
                              TimeOfDay.fromDateTime(_meal.time),
                            ),
                          ),
                          onPressed: _pickTime,
                        ),
                      ],
                    ),
                  ),
                  for (var i = 0; i < _meal.items.length; i++) ...[
                    ListTile(
                      key: Key('item-$i'),
                      dense: true,
                      selected: _editing == i,
                      title: Text(_meal.items[i].food),
                      subtitle: Text(
                        '${fmt(_meal.items[i].quantity)} '
                        '${_meal.items[i].unitLabel} · '
                        '${fmt(_meal.items[i].grams)} g',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${fmt(_meal.items[i].kcal)} kcal',
                            key: Key('item-kcal-$i'),
                          ),
                          IconButton(
                            key: Key('item-delete-$i'),
                            icon: const Icon(Icons.delete_outline),
                            tooltip: 'Remove item',
                            onPressed: () => _deleteItem(i),
                          ),
                        ],
                      ),
                      onTap: () => setState(() {
                        _editing = _editing == i ? null : i;
                        _grams = false;
                      }),
                    ),
                    if (_editing == i) _editor(i),
                  ],
                  const Divider(),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Wrap(
                      spacing: 16,
                      runSpacing: 4,
                      children: [
                        _total('kcal', 'Calories', _meal.kcal, 'kcal'),
                        _total('protein', 'Protein', _meal.proteinG, 'g'),
                        _total('carbs', 'Carbs', _meal.carbsG, 'g'),
                        _total('fat', 'Fat', _meal.fatG, 'g'),
                        _total('fiber', 'Fiber', _meal.fiberG, 'g'),
                        _total('sugar', 'Sugar', _meal.sugarG, 'g'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              TextButton(
                key: const Key('discard-button'),
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
                child: const Text('Discard'),
              ),
              if (!widget.editing)
                TextButton(
                  key: const Key('reanalyze-button'),
                  onPressed: _busy ? null : _reanalyze,
                  child: const Text('Re-analyze with a note'),
                ),
              const Spacer(),
              FilledButton(
                key: const Key('save-button'),
                onPressed: _busy || _meal.items.isEmpty ? null : _save,
                child: const Text('Save'),
              ),
            ],
          ),
        ),
      ),
    );
  }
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
    content: TextField(
      key: const Key('note-field'),
      controller: _controller,
      autofocus: true,
      decoration: const InputDecoration(hintText: '200 g chicken, 1 tbsp oil'),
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
