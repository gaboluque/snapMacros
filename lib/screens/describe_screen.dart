import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/note_input.dart';
import 'analyze_screen.dart';

/// "Describe it": the chosen photo plus an optional note (typed or dictated)
/// before anything is sent. Pops with the [AnalysisResult] once analysis
/// succeeds; backing out of the analysis returns here with the note intact.
class DescribeScreen extends ConsumerStatefulWidget {
  const DescribeScreen({super.key, required this.photo});
  final Uint8List photo;

  @override
  ConsumerState<DescribeScreen> createState() => _DescribeScreenState();
}

class _DescribeScreenState extends ConsumerState<DescribeScreen> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _analyze() async {
    final note = _note.text.trim();
    final result = await Navigator.of(context).push<AnalysisResult>(
      MaterialPageRoute(
        builder: (_) => AnalyzeScreen(
          photo: widget.photo,
          note: note.isEmpty ? null : note,
        ),
      ),
    );
    if (result == null || !mounted) return;
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Describe it')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            height: 200,
            child: Image.memory(
              widget.photo,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) =>
                  const ColoredBox(color: Colors.black12),
            ),
          ),
        ),
        const SizedBox(height: 16),
        NoteInput(
          controller: _note,
          fieldKey: const Key('pre-note-field'),
          micKey: const Key('pre-note-mic'),
          hint: 'Optional: 200 g chicken, 1 tbsp oil',
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('pre-analyze'),
          onPressed: _analyze,
          child: const Text('Analyze'),
        ),
      ],
    ),
  );
}
