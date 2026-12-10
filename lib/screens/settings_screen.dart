import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import '../services/app_config.dart';
import '../services/health_writer.dart';
import '../services/macro_estimator.dart';
import '../theme.dart';
import 'privacy_screen.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _keyController = TextEditingController();
  final _goalController = TextEditingController();
  final _proteinController = TextEditingController();
  final _carbsController = TextEditingController();
  final _fatController = TextEditingController();
  bool _showKey = false;
  bool _goalLoaded = false;
  bool _hasKey = false;
  String _model = defaultModel;
  HealthStatus? _status;
  String? _testMessage;
  bool _testOk = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _keyController.dispose();
    _goalController.dispose();
    _proteinController.dispose();
    _carbsController.dispose();
    _fatController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final config = ref.read(appConfigProvider);
    final hasKey = await config.apiKey() != null;
    final model = await config.model();
    final status = await ref.read(healthWriterProvider).status();
    final goals = await config.macroGoals();
    if (!mounted) return;
    // Prefill once; later reloads must not overwrite what the user is typing.
    if (!_goalLoaded) {
      _goalController.text = goals.kcal?.toString() ?? '';
      _proteinController.text = goals.proteinG?.toString() ?? '';
      _carbsController.text = goals.carbsG?.toString() ?? '';
      _fatController.text = goals.fatG?.toString() ?? '';
      _goalLoaded = true;
    }
    setState(() {
      _hasKey = hasKey;
      _model = model;
      _status = status;
    });
  }

  Future<void> _saveKey() async {
    // An empty field would delete the stored key (setApiKey('') clears it).
    if (_keyController.text.trim().isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Enter a key first')));
      return;
    }
    await ref.read(appConfigProvider).setApiKey(_keyController.text);
    _keyController.clear();
    await _load();
  }

  /// A blank field clears that goal; anything else must be a whole number
  /// from 1 to 99999. One bad field refuses the whole save.
  Future<void> _saveGoal() async {
    final texts = [
      _goalController,
      _proteinController,
      _carbsController,
      _fatController,
    ].map((c) => c.text).toList();
    final messenger = ScaffoldMessenger.of(context);
    if (!texts.every(MacroGoals.isValid)) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Goals are whole numbers from 1 to 99999'),
        ),
      );
      return;
    }
    final v = texts.map(MacroGoals.parse).toList();
    await ref
        .read(appConfigProvider)
        .setMacroGoals(
          MacroGoals(kcal: v[0], proteinG: v[1], carbsG: v[2], fatG: v[3]),
        );
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          v.every((g) => g == null) ? 'Goals removed' : 'Goals saved',
        ),
      ),
    );
  }

  Future<void> _setModel(String model) async {
    await ref.read(appConfigProvider).setModel(model);
    await _load();
  }

  Future<void> _fix() async {
    await ref.read(healthWriterProvider).fix();
    await _load();
  }

  Future<void> _test() async {
    setState(() {
      _testMessage = null;
      _testOk = false;
    });
    String? message;
    try {
      await ref.read(macroEstimatorProvider).testConnection();
    } on EstimatorException catch (e) {
      message = e.message;
    }
    if (!mounted) return;
    setState(() {
      _testOk = message == null;
      _testMessage = message;
    });
  }

  static String _statusLabel(HealthStatus? s) => switch (s) {
    null => 'Checking…',
    HealthStatus.ready => 'Ready',
    HealthStatus.notInstalled => 'Health Connect is not installed',
    HealthStatus.permissionDenied => 'Nutrition permission is missing',
  };

  /// A titled group: every section lives in one tonal card.
  Widget _section(String title, List<Widget> children, {bool pad = true}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: Space.sm, left: Space.xs),
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: pad ? const EdgeInsets.all(Space.lg) : EdgeInsets.zero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children,
                ),
              ),
            ),
          ],
        ),
      );

  Widget _modelTile(String model, String name) {
    final selected = _model == model;
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      key: Key('model-$model'),
      title: Text(name),
      subtitle: Text(model, style: Theme.of(context).textTheme.bodySmall),
      // Neutral row; the accent check alone marks the choice.
      trailing: selected
          ? Icon(Icons.check_circle, color: scheme.primary)
          : null,
      onTap: () => _setModel(model),
    );
  }

  /// Grams per day; the three sit in one row, so labels stay short.
  Widget _goalField(String key, String label, TextEditingController c) =>
      Expanded(
        child: TextField(
          key: Key(key),
          controller: c,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onSubmitted: (_) => _saveGoal(),
          decoration: InputDecoration(labelText: label, suffixText: 'g'),
        ),
      );

  Widget _statusRow() {
    final scheme = Theme.of(context).colorScheme;
    final ready = _status == HealthStatus.ready;
    return Row(
      children: [
        Icon(
          ready ? Icons.check_circle : Icons.info_outline,
          color: ready ? scheme.primary : scheme.onSurfaceVariant,
        ),
        const SizedBox(width: Space.md),
        Expanded(
          child: Text(_statusLabel(_status), key: const Key('hc-status')),
        ),
        if (_status != null && !ready)
          FilledButton.tonal(
            key: const Key('hc-fix-button'),
            style: FilledButton.styleFrom(minimumSize: const Size(64, 40)),
            onPressed: _fix,
            child: const Text('Fix'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(Space.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _section('Account', [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('api-key-field'),
                      controller: _keyController,
                      obscureText: !_showKey,
                      autocorrect: false,
                      enableSuggestions: false,
                      onSubmitted: (_) => _saveKey(),
                      decoration: InputDecoration(
                        labelText: 'Anthropic API key',
                        hintText: _hasKey ? '•••••••• (saved)' : 'sk-ant-…',
                        suffixIcon: IconButton(
                          key: const Key('api-key-toggle'),
                          tooltip: _showKey ? 'Hide key' : 'Show key',
                          icon: Icon(
                            _showKey ? Icons.visibility_off : Icons.visibility,
                          ),
                          onPressed: () => setState(() => _showKey = !_showKey),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                  FilledButton(
                    key: const Key('api-key-save'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(64, 56),
                    ),
                    onPressed: _saveKey,
                    child: const Text('Save'),
                  ),
                ],
              ),
              const SizedBox(height: Space.sm),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  key: const Key('test-connection-button'),
                  onPressed: _test,
                  child: const Text('Test connection'),
                ),
              ),
              if (_testOk)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    children: [
                      Icon(Icons.check_circle, size: 18, color: scheme.primary),
                      const SizedBox(width: 6),
                      const Text(
                        'Connection OK',
                        key: Key('test-connection-ok'),
                      ),
                    ],
                  ),
                ),
              if (_testMessage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, size: 18, color: scheme.error),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _testMessage!,
                          style: TextStyle(color: scheme.error),
                        ),
                      ),
                    ],
                  ),
                ),
            ]),
            _section('Model', [
              _modelTile(defaultModel, 'Sonnet, most accurate'),
              _modelTile(haikuModel, 'Haiku, faster and cheaper'),
            ], pad: false),
            _section('Health Connect', [_statusRow()]),
            _section('Privacy', [
              ListTile(
                key: const Key('privacy-tile'),
                contentPadding: EdgeInsets.zero,
                title: const Text('What is sent, and where'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const PrivacyScreen(),
                  ),
                ),
              ),
            ], pad: false),
            _section('Daily goals', [
              TextField(
                key: const Key('goal-field'),
                controller: _goalController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onSubmitted: (_) => _saveGoal(),
                decoration: const InputDecoration(
                  labelText: 'Calories per day',
                  hintText: 'Leave empty for no goal',
                  suffixText: 'kcal',
                ),
              ),
              const SizedBox(height: Space.md),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _goalField(
                    'goal-protein-field',
                    'Protein',
                    _proteinController,
                  ),
                  const SizedBox(width: Space.sm),
                  _goalField('goal-carbs-field', 'Carbs', _carbsController),
                  const SizedBox(width: Space.sm),
                  _goalField('goal-fat-field', 'Fat', _fatController),
                ],
              ),
              const SizedBox(height: Space.md),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  key: const Key('goal-save'),
                  onPressed: _saveGoal,
                  child: const Text('Save goal'),
                ),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
