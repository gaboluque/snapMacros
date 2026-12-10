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
    this.photo,
    this.thumbnail,
    this.foodItems = 0,
  });
  final Meal draft;

  /// The prepared (downscaled) JPEG, kept for "Re-analyze with a note".
  /// Null for a text-only meal.
  final Uint8List? photo;
  final Uint8List? thumbnail;

  /// How many leading items of [draft] came from My foods, not Claude.
  final int foodItems;
}

/// Prepares the photo (if any) and asks Claude, showing "Estimating…". Pops
/// with an [AnalysisResult], or null when the user backs out. A failure keeps
/// the photo and offers a retry. At least one of [photo] and [note] is needed.
class AnalyzeScreen extends ConsumerStatefulWidget {
  const AnalyzeScreen({super.key, this.photo, this.note})
    : assert(
        photo != null || note != null,
        'AnalyzeScreen needs a photo or a note',
      );
  final Uint8List? photo;

  /// Optional user description forwarded to the estimator.
  final String? note;

  @override
  ConsumerState<AnalyzeScreen> createState() => _AnalyzeScreenState();
}

class _AnalyzeScreenState extends ConsumerState<AnalyzeScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  String? _error;
  Uint8List? _prepared;

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    setState(() => _error = null);
    _pulse.repeat(reverse: true);
    final prep = ref.read(imagePrepProvider);
    final estimator = ref.read(macroEstimatorProvider);
    try {
      final source = widget.photo;
      try {
        if (source != null) _prepared ??= await prep.forUpload(source);
      } on Exception catch (e) {
        developer.log('Photo preparation failed: ${e.runtimeType}');
        throw const EstimatorException(
          EstimatorError.badResponse,
          "Couldn't read that photo, try another",
        );
      }
      final jpeg = _prepared;
      final draft = await estimator.estimate(jpeg, note: widget.note);
      final thumbnail = jpeg == null ? null : await prep.thumbnail(jpeg);
      if (!mounted) return;
      Navigator.of(
        context,
      ).pop(AnalysisResult(draft: draft, photo: jpeg, thumbnail: thumbnail));
    } on EstimatorException catch (e) {
      _pulse.stop(); // a looping animation would keep the tree from settling
      if (mounted) setState(() => _error = e.message);
    } on Exception catch (e) {
      // Anything else (unreadable food memory, thumbnail failure) must not
      // leave the spinner running forever.
      developer.log('Analyze failed: ${e.runtimeType}');
      _pulse.stop();
      if (mounted) setState(() => _error = 'Something went wrong, try again');
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    final theme = Theme.of(context);
    const onPhoto = Colors.white;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (widget.photo != null) ...[
            Image.memory(
              widget.photo!,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => const ColoredBox(color: Colors.black),
            ),
            // Scrim keeps the text readable on any photo.
            const ColoredBox(color: Color(0x99000000)),
          ],
          SafeArea(
            // Scrolls when the error card outgrows a small, large-text screen.
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: error == null
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator(color: onPhoto),
                          const SizedBox(height: 24),
                          FadeTransition(
                            opacity: Tween(
                              begin: 0.45,
                              end: 1.0,
                            ).animate(_pulse),
                            child: Text(
                              'Reading your meal…',
                              key: const Key('estimating'),
                              style: theme.textTheme.titleLarge?.copyWith(
                                color: onPhoto,
                              ),
                            ),
                          ),
                          const SizedBox(height: 24),
                          TextButton(
                            key: const Key('analyze-cancel'),
                            style: TextButton.styleFrom(
                              foregroundColor: onPhoto,
                            ),
                            onPressed: () => Navigator.of(context).pop(),
                            child: const Text('Cancel'),
                          ),
                        ],
                      )
                    : Card(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.error_outline,
                                color: theme.colorScheme.error,
                                size: 32,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                error,
                                key: const Key('analyze-error'),
                                textAlign: TextAlign.center,
                              ),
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
              ),
            ),
          ),
        ],
      ),
    );
  }
}
