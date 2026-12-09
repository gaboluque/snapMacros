import 'dart:developer' as developer;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/meal.dart';
import '../providers.dart';
import '../services/macro_estimator.dart';

/// What the capture flow hands to the confirm screen.
class AnalysisResult {
  const AnalysisResult({
    required this.draft,
    required this.photo,
    required this.thumbnail,
  });
  final Meal draft;

  /// The prepared (downscaled) JPEG, kept for "Re-analyze with a note".
  final Uint8List photo;
  final Uint8List thumbnail;
}

/// Prepares the photo and asks Claude, showing "Estimating…". Pops with an
/// [AnalysisResult], or null when the user backs out. A failure keeps the
/// photo and offers a retry.
class AnalyzeScreen extends ConsumerStatefulWidget {
  const AnalyzeScreen({super.key, required this.photo});
  final Uint8List photo;

  @override
  ConsumerState<AnalyzeScreen> createState() => _AnalyzeScreenState();
}

class _AnalyzeScreenState extends ConsumerState<AnalyzeScreen> {
  String? _error;
  Uint8List? _prepared;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    setState(() => _error = null);
    final prep = ref.read(imagePrepProvider);
    final estimator = ref.read(macroEstimatorProvider);
    try {
      try {
        _prepared ??= await prep.forUpload(widget.photo);
      } on Exception catch (e) {
        developer.log('Photo preparation failed: ${e.runtimeType}');
        throw const EstimatorException(
          EstimatorError.badResponse,
          "Couldn't read that photo, try another",
        );
      }
      final jpeg = _prepared!;
      final draft = await estimator.estimate(jpeg);
      final thumbnail = await prep.thumbnail(jpeg);
      if (!mounted) return;
      Navigator.of(
        context,
      ).pop(AnalysisResult(draft: draft, photo: jpeg, thumbnail: thumbnail));
    } on EstimatorException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return Scaffold(
      appBar: AppBar(title: const Text('Analyzing')),
      body: Center(
        child: error == null
            ? const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('Estimating…', key: Key('estimating')),
                ],
              )
            : Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(error, key: const Key('analyze-error')),
                    const SizedBox(height: 16),
                    FilledButton(
                      key: const Key('analyze-retry'),
                      onPressed: _run,
                      child: const Text('Retry'),
                    ),
                    TextButton(
                      key: const Key('analyze-cancel'),
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
