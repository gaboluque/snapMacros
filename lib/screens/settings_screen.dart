import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import '../services/app_config.dart';
import '../services/health_writer.dart';
import '../services/macro_estimator.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _keyController = TextEditingController();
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
    super.dispose();
  }

  Future<void> _load() async {
    final config = ref.read(appConfigProvider);
    final hasKey = await config.apiKey() != null;
    final model = await config.model();
    final status = await ref.read(healthWriterProvider).status();
    if (!mounted) return;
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

  Widget _modelTile(String model) => ListTile(
    key: Key('model-$model'),
    dense: true,
    title: Text(model),
    trailing: _model == model ? const Icon(Icons.check) : null,
    onTap: () => _setModel(model),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Anthropic API key', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            TextField(
              key: const Key('api-key-field'),
              controller: _keyController,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                hintText: _hasKey ? '•••••••• (saved)' : 'sk-ant-…',
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              key: const Key('api-key-save'),
              onPressed: _saveKey,
              child: const Text('Save key'),
            ),
            const SizedBox(height: 16),
            Text('Model', style: theme.textTheme.titleMedium),
            _modelTile(defaultModel),
            _modelTile(haikuModel),
            const SizedBox(height: 16),
            Text('Health Connect', style: theme.textTheme.titleMedium),
            Text(_statusLabel(_status), key: const Key('hc-status')),
            if (_status != null && _status != HealthStatus.ready)
              OutlinedButton(
                key: const Key('hc-fix-button'),
                onPressed: _fix,
                child: const Text('Fix Health Connect'),
              ),
            const SizedBox(height: 16),
            OutlinedButton(
              key: const Key('test-connection-button'),
              onPressed: _test,
              child: const Text('Test connection'),
            ),
            if (_testOk)
              const Text('Connection OK', key: Key('test-connection-ok')),
            if (_testMessage != null) Text(_testMessage!),
          ],
        ),
      ),
    );
  }
}
