import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import '../screens/privacy_screen.dart';

/// Everything that must be true before the app talks to Claude: an API key,
/// and (once) the user's agreement to what is sent. Returns false when the
/// user backed out, after offering Settings for a missing key.
Future<bool> ensureClaudeReady(
  BuildContext context,
  WidgetRef ref, {
  required Future<void> Function() openSettings,
}) async {
  final config = ref.read(appConfigProvider);
  if (await config.apiKey() == null) {
    if (!context.mounted) return false;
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
    if (open == true) await openSettings();
    return false;
  }
  if (config.privacyAccepted()) return true;
  if (!context.mounted) return false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const Key('privacy-dialog'),
      title: const Text('Before the first analysis'),
      content: const Text(privacySummary),
      actions: [
        TextButton(
          key: const Key('privacy-cancel'),
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('privacy-accept'),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Accept'),
        ),
      ],
    ),
  );
  if (ok != true) return false;
  await config.setPrivacyAccepted();
  return true;
}
