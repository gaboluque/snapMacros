import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../models/meal.dart';
import '../services/food_store.dart';
import '../theme.dart';

/// One portion of a remembered food, ready to put in a meal.
MealItem mealItemFromFood(FoodEntry f) => MealItem(
  food: f.name,
  quantity: 1,
  unitLabel: f.unitLabel,
  grams: f.gramsPerPortion,
  kcal: f.kcal,
  proteinG: f.proteinG,
  carbsG: f.carbsG,
  fatG: f.fatG,
);

/// Bottom sheet over [foods] (remembered foods): search by name, tap to pick.
/// Resolves to the chosen food, or null when dismissed.
Future<FoodEntry?> showFoodPicker(BuildContext context, List<FoodEntry> foods) {
  // Most recently used first, whatever order the store returned.
  final sorted = [...foods]..sort((a, b) => b.lastUsed.compareTo(a.lastUsed));
  return showModalBottomSheet<FoodEntry>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _FoodPicker(sorted),
  );
}

class _FoodPicker extends StatefulWidget {
  const _FoodPicker(this.foods);
  final List<FoodEntry> foods;

  @override
  State<_FoodPicker> createState() => _FoodPickerState();
}

class _FoodPickerState extends State<_FoodPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final f in widget.foods)
        if (q.isEmpty || f.name.toLowerCase().contains(q)) f,
    ];
    // The sheet does not pad its bottom: clear the nav bar or the keyboard.
    final bottom =
        Space.lg +
        [
          MediaQuery.viewPaddingOf(context).bottom,
          MediaQuery.viewInsetsOf(context).bottom,
        ].reduce((a, b) => a > b ? a : b);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.8,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.page),
            child: Text('Add from my foods', style: theme.textTheme.titleLarge),
          ),
          if (widget.foods.isEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(
                Space.page,
                Space.xl,
                Space.page,
                bottom,
              ),
              child: Text(
                'No foods yet. Foods you log are remembered here.',
                key: const Key('food-picker-empty'),
                style: theme.textTheme.bodyMedium,
              ),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.page,
                Space.md,
                Space.page,
                Space.sm,
              ),
              child: TextField(
                key: const Key('food-picker-search'),
                onChanged: (v) => setState(() => _query = v),
                decoration: const InputDecoration(
                  hintText: 'Search foods',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
            ),
            Flexible(
              child: shown.isEmpty
                  ? Padding(
                      padding: EdgeInsets.fromLTRB(
                        Space.page,
                        Space.lg,
                        Space.page,
                        bottom,
                      ),
                      child: Text(
                        'No food matches that.',
                        key: const Key('food-picker-no-match'),
                        style: theme.textTheme.bodyMedium,
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      padding: EdgeInsets.fromLTRB(
                        Space.sm,
                        0,
                        Space.sm,
                        bottom,
                      ),
                      itemCount: shown.length,
                      itemBuilder: (_, i) {
                        final f = shown[i];
                        return ListTile(
                          key: Key('food-pick-${f.name}'),
                          title: Text(
                            f.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '1 ${f.unitLabel} · ${fmtGrams(f.gramsPerPortion)} g',
                          ),
                          trailing: Text(
                            '${fmtKcal(f.kcal)} kcal',
                            style: theme.textTheme.titleSmall,
                          ),
                          onTap: () => Navigator.of(context).pop(f),
                        );
                      },
                    ),
            ),
          ],
        ],
      ),
    );
  }
}
