import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import '../services/photo_source.dart';
import '../widgets/note_input.dart';
import 'analyze_screen.dart';

/// One screen to describe a meal: type or dictate, and/or attach a photo.
/// Analyze is enabled when there is text or a photo. Pops with the
/// [AnalysisResult] once analysis succeeds; backing out of the analysis
/// returns here with the text and photo intact.
class ComposerScreen extends ConsumerStatefulWidget {
  const ComposerScreen({super.key});

  @override
  ConsumerState<ComposerScreen> createState() => _ComposerScreenState();
}

class _ComposerScreenState extends ConsumerState<ComposerScreen> {
  final _text = TextEditingController();
  Uint8List? _photo;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  bool get _canAnalyze => _text.text.trim().isNotEmpty || _photo != null;

  Future<void> _pick(Future<Uint8List?> Function(PhotoSource) pick) async {
    final bytes = await pick(ref.read(photoSourceProvider));
    if (bytes == null || !mounted) return;
    setState(() => _photo = bytes);
  }

  Future<void> _analyze() async {
    final text = _text.text.trim();
    final result = await Navigator.of(context).push<AnalysisResult>(
      MaterialPageRoute(
        builder: (_) =>
            AnalyzeScreen(photo: _photo, note: text.isEmpty ? null : text),
      ),
    );
    if (result == null || !mounted) return;
    Navigator.of(context).pop(result);
  }

  Widget _thumb() {
    final photo = _photo!;
    return Stack(
      key: const Key('composer-photo'),
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            width: 120,
            height: 120,
            child: Image.memory(
              photo,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) =>
                  const ColoredBox(color: Colors.black12),
            ),
          ),
        ),
        Positioned(
          top: 4,
          right: 4,
          child: IconButton.filled(
            key: const Key('composer-photo-remove'),
            visualDensity: VisualDensity.compact,
            tooltip: 'Remove photo',
            icon: const Icon(Icons.close, size: 18),
            onPressed: () => setState(() => _photo = null),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Log a meal')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        NoteInput(
          controller: _text,
          fieldKey: const Key('composer-field'),
          micKey: const Key('composer-mic'),
          hint: 'What did you eat? e.g. 200 g chicken, 1 tbsp oil',
          autofocus: true,
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          children: [
            ActionChip(
              key: const Key('composer-camera'),
              avatar: const Icon(Icons.photo_camera_outlined),
              label: const Text('Camera'),
              onPressed: () => _pick((s) => s.fromCamera()),
            ),
            ActionChip(
              key: const Key('composer-gallery'),
              avatar: const Icon(Icons.photo_library_outlined),
              label: const Text('Gallery'),
              onPressed: () => _pick((s) => s.fromGallery()),
            ),
          ],
        ),
        if (_photo != null) ...[
          const SizedBox(height: 12),
          Align(alignment: Alignment.centerLeft, child: _thumb()),
        ],
        const SizedBox(height: 24),
        FilledButton(
          key: const Key('composer-analyze'),
          onPressed: _canAnalyze ? _analyze : null,
          child: const Text('Analyze'),
        ),
      ],
    ),
  );
}
