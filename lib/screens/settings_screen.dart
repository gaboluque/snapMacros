import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import '../services/app_config.dart';
import '../services/health_writer.dart';
import '../services/macro_estimator.dart';
import 'my_foods_screen.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _keyController = TextEditingController();
  final _goalController = TextEditingController();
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
    super.dispose();
  }

  Future<void> _load() async {
    final config = ref.read(appConfigProvider);
    final hasKey = await config.apiKey() != null;
    final model = await config.model();
    final status = await ref.read(healthWriterProvider).status();
    final goal = await config.dailyGoalKcal();
    if (!mounted) return;
    // Prefill once; later reloads must not overwrite what the user is typing.
    if (!_goalLoaded) {
      _goalController.text = goal?.toString() ?? '';
      _goalLoaded = true;
    }
    setState(() {
      _hasKey = hasKey;
      _model = model;
      _status = status;
    });
  }

  Future<void> _saveKey() async {
    await ref.read(appConfigProvider).setApiKey(_keyController.text);
    _keyController.clear();
    await _load();
  }

  /// Empty clears the goal; anything else must be a whole number above zero.
  Future<void> _saveGoal() async {
    final text = _goalController.text.trim();
    final messenger = ScaffoldMessenger.of(context);
    final config = ref.read(appConfigProvider);
    if (text.isEmpty) {
      await config.setDailyGoalKcal(null);
      messenger.showSnackBar(const SnackBar(content: Text('Goal removed')));
      return;
    }
    final kcal = int.tryParse(text);
    if (kcal == null || kcal <= 0) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Enter a whole number above 0')),
      );
      return;
    }
    await config.setDailyGoalKcal(kcal);
    messenger.showSnackBar(const SnackBar(content: Text('Goal saved')));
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

  Widget _section(String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8, left: 4),
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ),
        ...children,
      ],
    ),
  );

  Widget _modelTile(String model, String hint) {
    final selected = _model == model;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      key: Key('model-$model'),
      color: selected ? scheme.primaryContainer : null,
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        title: Text(model),
        subtitle: Text(hint),
        trailing: Icon(
          selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
          color: selected ? scheme.primary : scheme.outline,
        ),
        onTap: () => _setModel(model),
      ),
    );
  }

  Widget _statusRow() {
    final scheme = Theme.of(context).colorScheme;
    final ready = _status == HealthStatus.ready;
    final checking = _status == null;
    return Card(
      color: ready || checking
          ? scheme.surfaceContainerLow
          : scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(
              ready ? Icons.check_circle : Icons.info_outline,
              color: ready ? scheme.primary : scheme.onSecondaryContainer,
            ),
            const SizedBox(width: 12),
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
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _section('Account', [
              TextField(
                key: const Key('api-key-field'),
                controller: _keyController,
                obscureText: !_showKey,
                autocorrect: false,
                enableSuggestions: false,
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
              const SizedBox(height: 12),
              Row(
                children: [
                  FilledButton(
                    key: const Key('api-key-save'),
                    onPressed: _saveKey,
                    child: const Text('Save key'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    key: const Key('test-connection-button'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(64, 52),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: _test,
                    child: const Text('Test connection'),
                  ),
                ],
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
              _modelTile(defaultModel, 'Most accurate, higher cost'),
              const SizedBox(height: 8),
              _modelTile(haikuModel, 'Faster and cheaper, less precise'),
            ]),
            _section('Health Connect', [_statusRow()]),
            _section('Daily goal', [
              TextField(
                key: const Key('goal-field'),
                controller: _goalController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Calories per day',
                  hintText: 'Leave empty for no goal',
                  suffixText: 'kcal',
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('goal-save'),
                onPressed: _saveGoal,
                child: const Text('Save goal'),
              ),
            ]),
            _section('Foods', [
              Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  key: const Key('my-foods-tile'),
                  title: const Text('My foods'),
                  subtitle: const Text('Values Claude should reuse'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const MyFoodsScreen(),
                    ),
                  ),
                ),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
