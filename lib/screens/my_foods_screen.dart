import 'dart:developer' as developer;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../providers.dart';
import '../services/food_store.dart';
import '../services/macro_estimator.dart';
import '../services/photo_source.dart';

/// Remembered foods; edits here mark an entry corrected so it is always sent
/// to Claude as user-verified. Body of the Home "My foods" tab: the Scaffold
/// and app bar belong to Home.
class MyFoodsScreen extends ConsumerStatefulWidget {
  const MyFoodsScreen({super.key});

  @override
  ConsumerState<MyFoodsScreen> createState() => _MyFoodsScreenState();
}

class _MyFoodsScreenState extends ConsumerState<MyFoodsScreen> {
  List<FoodEntry>? _foods;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final foods = await ref.read(foodStoreProvider).list();
    if (mounted) setState(() => _foods = foods);
  }

  Future<void> _edit(FoodEntry? food) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => _FoodEditor(food: food)));
    await _load();
  }

  Future<void> _delete(FoodEntry food) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove this food?'),
        content: Text(food.name),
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
    await ref.read(foodStoreProvider).delete(food.name);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final foods = _foods;
    final list = foods == null
        ? const SizedBox.shrink()
        : foods.isEmpty
        ? const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'No foods yet. Foods you log are remembered here.',
                key: Key('my-foods-empty'),
                textAlign: TextAlign.center,
              ),
            ),
          )
        : ListView(
            // Bottom room so the last card clears the FAB.
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
            children: [
              for (final f in foods)
                Card(
                  child: ListTile(
                    key: Key('food-${f.name}'),
                    title: Text(f.name),
                    subtitle: Text(
                      '1 ${f.unitLabel} = ${fmt(f.gramsPerPortion)} g, '
                      '${fmt(f.kcal)} kcal',
                    ),
                    leading: f.corrected
                        ? const Icon(Icons.verified_outlined)
                        : null,
                    trailing: IconButton(
                      key: Key('food-delete-${f.name}'),
                      tooltip: 'Delete',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => _delete(f),
                    ),
                    onTap: () => _edit(f),
                  ),
                ),
            ],
          );
    // The FAB lives here, not in Home's Scaffold, so the tab body is complete.
    return Stack(
      children: [
        list,
        Positioned(
          right: 16,
          bottom: 16,
          child: FloatingActionButton.extended(
            key: const Key('food-add'),
            icon: const Icon(Icons.add),
            label: const Text('Add food'),
            onPressed: () => _edit(null),
          ),
        ),
      ],
    );
  }
}

class _FoodEditor extends ConsumerStatefulWidget {
  const _FoodEditor({required this.food});

  /// Null when adding a food by hand.
  final FoodEntry? food;

  @override
  ConsumerState<_FoodEditor> createState() => _FoodEditorState();
}

class _FoodEditorState extends ConsumerState<_FoodEditor> {
  late final _name = TextEditingController(text: widget.food?.name ?? '');
  late final _grams = TextEditingController(
    text: _initial((f) => f.gramsPerPortion),
  );
  late final _kcal = TextEditingController(text: _initial((f) => f.kcal));
  late final _protein = TextEditingController(
    text: _initial((f) => f.proteinG),
  );
  late final _carbs = TextEditingController(text: _initial((f) => f.carbsG));
  late final _fat = TextEditingController(text: _initial((f) => f.fatG));

  bool _scanning = false;
  String? _scanError;

  Future<void> _scan(Future<Uint8List?> Function(PhotoSource) pick) async {
    final bytes = await pick(ref.read(photoSourceProvider));
    if (bytes == null || !mounted) return;
    setState(() {
      _scanning = true;
      _scanError = null;
    });
    String? error;
    LabelFood? label;
    try {
      final Uint8List jpeg;
      try {
        jpeg = await ref.read(imagePrepProvider).forUpload(bytes);
      } on Exception catch (e) {
        developer.log('Label photo preparation failed: ${e.runtimeType}');
        throw const EstimatorException(
          EstimatorError.badResponse,
          "Couldn't read that photo, try another",
        );
      }
      label = await ref.read(macroEstimatorProvider).extractLabel(jpeg);
    } on EstimatorException catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    setState(() {
      _scanning = false;
      _scanError = error;
      if (label != null) {
        // Prefill only: the user reviews and taps Save.
        _name.text = label.name;
        _grams.text = fmt(label.servingGrams);
        _kcal.text = fmt(label.kcal);
        _protein.text = fmt(label.proteinG);
        _carbs.text = fmt(label.carbsG);
        _fat.text = fmt(label.fatG);
      }
    });
  }

  Widget _scanBar() => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('food-scan-camera'),
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('Scan label'),
                onPressed: _scanning
                    ? null
                    : () => _scan((p) => p.fromCamera()),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('food-scan-gallery'),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('From photo'),
                onPressed: _scanning
                    ? null
                    : () => _scan((p) => p.fromGallery()),
              ),
            ),
          ],
        ),
        if (_scanning)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Row(
              key: Key('food-scan-loading'),
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 8),
                Text('Reading the label...'),
              ],
            ),
          ),
        if (_scanError != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              _scanError!,
              key: const Key('food-scan-error'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    ),
  );

  String _initial(double Function(FoodEntry) pick) {
    final f = widget.food;
    return f == null ? '' : fmt(pick(f));
  }

  @override
  void dispose() {
    for (final c in [_name, _grams, _kcal, _protein, _carbs, _fat]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final store = ref.read(foodStoreProvider);
    final name = FoodStore.keyFor(_name.text);
    final grams = double.tryParse(_grams.text.trim());
    final kcal = double.tryParse(_kcal.text.trim());
    final protein = double.tryParse(_protein.text.trim());
    final carbs = double.tryParse(_carbs.text.trim());
    final fat = double.tryParse(_fat.text.trim());
    if (name.isEmpty ||
        grams == null ||
        grams <= 0 ||
        kcal == null ||
        kcal <= 0 ||
        protein == null ||
        protein < 0 ||
        carbs == null ||
        carbs < 0 ||
        fat == null ||
        fat < 0) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Enter a name and numbers; kcal and grams above 0'),
        ),
      );
      return;
    }
    final f = widget.food;
    // Adding: store.update on an unseen key inserts, and on the key of an
    // existing food replaces it, which is the duplicate-name rule.
    await store.update(
      f?.name ?? name,
      FoodEntry(
        name: name,
        unitLabel: f?.unitLabel ?? 'portion',
        gramsPerPortion: grams,
        kcal: kcal,
        proteinG: protein,
        carbsG: carbs,
        fatG: fat,
        lastUsed: f?.lastUsed ?? DateTime.now(),
      ),
    );
    navigator.pop();
  }

  Widget _number(String key, String label, TextEditingController c) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      key: Key(key),
      controller: c,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.-]'))],
      decoration: InputDecoration(labelText: label),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.food == null ? 'Add food' : 'Edit food')),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.food == null) _scanBar(),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextField(
              key: const Key('food-name'),
              controller: _name,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
          ),
          Text(
            'Values per portion (1 ${widget.food?.unitLabel ?? 'portion'})',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 8),
          _number('food-grams', 'Grams per portion', _grams),
          _number('food-kcal', 'kcal', _kcal),
          _number('food-protein', 'Protein (g)', _protein),
          _number('food-carbs', 'Carbs (g)', _carbs),
          _number('food-fat', 'Fat (g)', _fat),
          FilledButton(
            key: const Key('food-save'),
            onPressed: _save,
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
}
