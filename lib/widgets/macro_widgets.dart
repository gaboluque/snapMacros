import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Protein, carbs and fat as one stacked bar, each segment sized by its share
/// of the macro calories (4/4/9 kcal per gram).
class MacroBar extends StatelessWidget {
  const MacroBar({
    super.key,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
  });
  final double proteinG;
  final double carbsG;
  final double fatG;

  @override
  Widget build(BuildContext context) {
    final p = proteinG * 4;
    final c = carbsG * 4;
    final f = fatG * 9;
    final total = p + c + f;
    final track = Theme.of(context).colorScheme.surfaceContainerHighest;
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        height: 12,
        child: total <= 0
            ? ColoredBox(color: track)
            : Row(
                children: [
                  for (final (share, color) in [
                    (p, MacroColors.protein),
                    (c, MacroColors.carbs),
                    (f, MacroColors.fat),
                  ])
                    if (share > 0)
                      Expanded(
                        flex: (share / total * 1000).round().clamp(1, 1000),
                        child: ColoredBox(color: color),
                      ),
                ],
              ),
      ),
    );
  }
}

class MacroDot extends StatelessWidget {
  const MacroDot(this.color, {super.key});
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 8,
    height: 8,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}
