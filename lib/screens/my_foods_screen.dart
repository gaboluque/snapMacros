import 'dart:developer' as developer;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../providers.dart';
import '../services/food_store.dart';
import '../services/macro_estimator.dart';
import '../services/photo_source.dart';
import '../theme.dart';
import '../widgets/claude_gate.dart';
import '../widgets/macro_widgets.dart';
import 'settings_screen.dart';

/// Remembered foods; edits here mark an entry corrected so it is always sent
/// to Claude as user-verified. Body of the Home "My foods" tab: the Scaffold
/// and app bar belong to Home.
class MyFoodsScreen extends ConsumerStatefulWidget {
  const MyFoodsScreen({super.key, this.refreshToken = 0});

  /// Home bumps it when the list may have changed (tab shown, meal saved).
  final int refreshToken;

  @override
  ConsumerState<MyFoodsScreen> createState() => _MyFoodsScreenState();
}

class _MyFoodsScreenState extends ConsumerState<MyFoodsScreen> {
  /// The search field appears once the list is long enough to need it.
  static const _searchAfter = 8;

  List<FoodEntry>? _foods;
  final _query = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(MyFoodsScreen old) {
    super.didUpdateWidget(old);
    if (old.refreshToken != widget.refreshToken) _load();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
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

  Widget _dot(Color c, String text, String spoken) => Padding(
    padding: const EdgeInsets.only(right: Space.md),
    child: Semantics(
      label: spoken,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          MacroDot(c),
          const SizedBox(width: Space.xs),
          Text(text, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    ),
  );

  Widget _row(FoodEntry f) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('food-${f.name}'),
        onTap: () => _edit(f),
        child: Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      f.name,
                      key: Key('food-title-${f.name}'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  if (f.corrected)
                    Icon(
                      Icons.verified_outlined,
                      size: 18,
                      color: theme.colorScheme.primary,
                    ),
                ],
              ),
              const SizedBox(height: Space.xs),
              Text(
                '1 ${f.unitLabel} · ${fmtGrams(f.gramsPerPortion)} g · '
                '${fmtKcal(f.kcal)} kcal',
                key: Key('food-meta-${f.name}'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: Space.sm),
              Wrap(
                children: [
                  _dot(
                    MacroColors.protein,
                    '${fmtGrams(f.proteinG)}P',
                    'Protein ${fmtGrams(f.proteinG)} g',
                  ),
                  _dot(
                    MacroColors.carbs,
                    '${fmtGrams(f.carbsG)}C',
                    'Carbs ${fmtGrams(f.carbsG)} g',
                  ),
                  _dot(
                    MacroColors.fat,
                    '${fmtGrams(f.fatG)}F',
                    'Fat ${fmtGrams(f.fatG)} g',
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final foods = _foods;
    final query = _query.text.trim().toLowerCase();
    final shown = foods == null
        ? const <FoodEntry>[]
        : [
            for (final f in foods)
              if (query.isEmpty || f.name.toLowerCase().contains(query)) f,
          ];
    final list = foods == null
        ? const SizedBox.shrink()
        : foods.isEmpty
        ? const Center(
            child: Padding(
              padding: EdgeInsets.all(Space.xl),
              child: Text(
                'No foods yet. Foods you log are remembered here.',
                key: Key('my-foods-empty'),
                textAlign: TextAlign.center,
              ),
            ),
          )
        : ListView(
            // Bottom room so the last card clears the FAB.
            padding: const EdgeInsets.fromLTRB(
              Space.page,
              Space.sm,
              Space.page,
              96,
            ),
            children: [
              if (foods.length > _searchAfter) ...[
                TextField(
                  key: const Key('food-search'),
                  controller: _query,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    hintText: 'Search foods',
                    prefixIcon: Icon(Icons.search),
                  ),
                ),
                const SizedBox(height: Space.md),
              ],
              if (shown.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(Space.xl),
                  child: Text(
                    'No food matches that.',
                    key: Key('food-search-empty'),
                    textAlign: TextAlign.center,
                  ),
                ),
              for (final f in shown) ...[
                _row(f),
                const SizedBox(height: Space.md),
              ],
            ],
          );
    // The FAB lives here, not in Home's Scaffold, so the tab body is complete.
    return Stack(
      children: [
        list,
        Positioned(
          right: Space.page,
          bottom: Space.lg,
          child: FloatingActionButton.extended(
            key: const Key('food-add'),
            // Home's FAB shares the route while this tab is kept alive.
            heroTag: null,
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
  String _loadingText = 'Reading the label...';
  String _unitLabel = 'portion';
  bool _estimated = false;

  /// Picks a photo, makes sure Claude may be called, prepares the image and
  /// hands it to [read]. The result only prefills the form.
  Future<void> _fromPhoto<T>(
    Future<Uint8List?> Function(PhotoSource) pick,
    Future<T> Function(Uint8List jpeg) read,
    void Function(T) fill, {
    required String loading,
  }) async {
    final bytes = await pick(ref.read(photoSourceProvider));
    if (bytes == null || !mounted) return;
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
    setState(() {
      _scanning = true;
      _scanError = null;
      _loadingText = loading;
    });
    String? error;
    T? result;
    try {
      final Uint8List jpeg;
      try {
        jpeg = await ref.read(imagePrepProvider).forUpload(bytes);
      } on Exception catch (e) {
        developer.log('Food photo preparation failed: ${e.runtimeType}');
        throw const EstimatorException(
          EstimatorError.badResponse,
          "Couldn't read that photo, try another",
        );
      }
      result = await read(jpeg);
    } on EstimatorException catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    setState(() {
      _scanning = false;
      _scanError = error;
      if (result != null) fill(result);
    });
  }

  void _fillFields(
    String name,
    double grams,
    double kcal,
    double protein,
    double carbs,
    double fat,
  ) {
    _name.text = name;
    _grams.text = fmt(grams);
    _kcal.text = fmt(kcal);
    _protein.text = fmt(protein);
    _carbs.text = fmt(carbs);
    _fat.text = fmt(fat);
  }

  Future<void> _scan(Future<Uint8List?> Function(PhotoSource) pick) =>
      _fromPhoto<LabelFood>(
        pick,
        ref.read(macroEstimatorProvider).extractLabel,
        (l) {
          _fillFields(
            l.name,
            l.servingGrams,
            l.kcal,
            l.proteinG,
            l.carbsG,
            l.fatG,
          );
          _unitLabel = 'portion';
          _estimated = false;
        },
        loading: 'Reading the label...',
      );

  Future<void> _estimate(Future<Uint8List?> Function(PhotoSource) pick) =>
      _fromPhoto<FoodEstimate>(
        pick,
        ref.read(macroEstimatorProvider).estimateFood,
        (f) {
          _fillFields(
            f.name,
            f.servingGrams,
            f.kcal,
            f.proteinG,
            f.carbsG,
            f.fatG,
          );
          _unitLabel = f.unitLabel;
          _estimated = true;
        },
        loading: 'Looking at the food...',
      );

  Widget _photoButtons(
    String keyPrefix,
    String heading,
    String cameraText,
    String galleryText,
    Future<void> Function(Future<Uint8List?> Function(PhotoSource)) run,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(heading, style: Theme.of(context).textTheme.labelMedium),
      const SizedBox(height: Space.xs),
      Row(
        children: [
          Expanded(
            child: FilledButton.tonalIcon(
              key: Key('$keyPrefix-camera'),
              icon: const Icon(Icons.photo_camera_outlined),
              label: Text(cameraText),
              onPressed: _scanning ? null : () => run((p) => p.fromCamera()),
            ),
          ),
          const SizedBox(width: Space.sm),
          Expanded(
            child: FilledButton.tonalIcon(
              key: Key('$keyPrefix-gallery'),
              icon: const Icon(Icons.photo_library_outlined),
              label: Text(galleryText),
              onPressed: _scanning ? null : () => run((p) => p.fromGallery()),
            ),
          ),
        ],
      ),
    ],
  );

  Widget _scanBar() => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _photoButtons(
          'food-scan',
          'From a nutrition label',
          'Scan label',
          'From photo',
          _scan,
        ),
        const SizedBox(height: Space.md),
        _photoButtons(
          'food-estimate',
          'Or estimate from the food itself',
          'Photo of food',
          'Choose photo',
          _estimate,
        ),
        if (_scanning)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              key: Key(
                _loadingText.startsWith('Reading')
                    ? 'food-scan-loading'
                    : 'food-estimate-loading',
              ),
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 8),
                Flexible(child: Text(_loadingText)),
              ],
            ),
          ),
        if (_scanError != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              _scanError!,
              key: Key(
                _loadingText.startsWith('Reading')
                    ? 'food-scan-error'
                    : 'food-estimate-error',
              ),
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
    // Renaming onto another existing food would silently replace it (it may
    // be a corrected entry), so ask first. Adding replaces by design.
    if (f != null && name != f.name) {
      final clash = (await store.list()).any((e) => e.name == name);
      if (clash) {
        if (!mounted) return;
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Replace existing food?'),
            content: Text('"$name" already exists. Saving replaces it.'),
            actions: [
              TextButton(
                key: const Key('overwrite-cancel'),
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                key: const Key('overwrite-confirm'),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Replace'),
              ),
            ],
          ),
        );
        if (ok != true || !mounted) return;
      }
    }
    // Adding: store.update on an unseen key inserts, and on the key of an
    // existing food replaces it, which is the duplicate-name rule.
    await store.update(
      f?.name ?? name,
      FoodEntry(
        name: name,
        unitLabel: f?.unitLabel ?? _unitLabel,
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

  Future<void> _delete(FoodEntry food) async {
    final navigator = Navigator.of(context);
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
    navigator.pop();
  }

  Widget _number(String key, String label, TextEditingController c) =>
      TextField(
        key: Key(key),
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[0-9.-]')),
        ],
        decoration: InputDecoration(labelText: label),
      );

  /// Equal-width fields side by side; labels stay short so they fit 320 dp.
  Widget _row(List<Widget> fields) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var i = 0; i < fields.length; i++) ...[
        if (i > 0) const SizedBox(width: Space.sm),
        Expanded(child: fields[i]),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.food == null ? 'Add food' : 'Edit food'),
      actions: [
        // Delete lives here, behind a confirm, not on the list rows.
        if (widget.food != null)
          IconButton(
            key: const Key('food-editor-delete'),
            tooltip: 'Delete',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _delete(widget.food!),
          ),
      ],
    ),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(Space.page),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.food == null) _scanBar(),
          if (_estimated)
            Padding(
              key: const Key('food-estimated-note'),
              padding: const EdgeInsets.only(bottom: Space.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.auto_awesome,
                    size: 18,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: Space.sm),
                  const Expanded(
                    child: Text(
                      'Estimated from the photo, not from a label. '
                      'Check the values before saving.',
                    ),
                  ),
                ],
              ),
            ),
          TextField(
            key: const Key('food-name'),
            controller: _name,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          const SizedBox(height: Space.xl),
          Text(
            'Values per portion (1 ${widget.food?.unitLabel ?? _unitLabel})',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: Space.sm),
          _row([
            _number('food-grams', 'Grams', _grams),
            _number('food-kcal', 'kcal', _kcal),
          ]),
          const SizedBox(height: Space.md),
          _row([
            _number('food-protein', 'Protein', _protein),
            _number('food-carbs', 'Carbs', _carbs),
            _number('food-fat', 'Fat', _fat),
          ]),
        ],
      ),
    ),
    // Pinned so Save is always in reach, above the keyboard too.
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Space.page,
          Space.sm,
          Space.page,
          Space.md,
        ),
        child: FilledButton(
          key: const Key('food-save'),
          onPressed: _save,
          child: const Text('Save'),
        ),
      ),
    ),
  );
}
