import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// What leaves the phone and where it goes. Also the target of Health
/// Connect's "privacy policy" link (see MainActivity).
const privacySummary =
    'Photos, notes and your remembered foods are sent to Anthropic (the '
    'Claude API) when you analyze a meal, ask for ideas or estimate a food, '
    'so it can estimate nutrition. Nothing is sent until you do one of those.';

class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget para(String title, String body) => Padding(
      padding: const EdgeInsets.only(bottom: Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(height: Space.xs),
          Text(body, style: theme.textTheme.bodyMedium),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy')),
      body: SingleChildScrollView(
        key: const Key('privacy-page'),
        padding: const EdgeInsets.all(Space.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            para('What is sent to Anthropic', privacySummary),
            para(
              'Voice',
              'Dictation is converted to text by your phone\'s speech '
                  'recognizer. The text is only sent if you analyze it.',
            ),
            para(
              'What stays on your phone',
              'Meals, foods, goals and settings are stored on this device and '
                  'are not backed up. Your API key is kept in Android\'s '
                  'secure storage.',
            ),
            para(
              'Health Connect',
              'Meals you save are written to Health Connect as nutrition '
                  'records. You control which apps can read them in Health '
                  'Connect, and you can delete them there.',
            ),
          ],
        ),
      ),
    );
  }
}
