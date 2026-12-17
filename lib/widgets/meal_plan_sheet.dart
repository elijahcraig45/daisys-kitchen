import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:recipe_keeper/models/recipe.dart';
import 'package:recipe_keeper/providers/firebase_providers.dart';
import 'package:recipe_keeper/providers/meal_plan_provider.dart';
import 'package:recipe_keeper/utils/category_style.dart';
import 'package:recipe_keeper/utils/grocery_action_helper.dart';
import 'package:recipe_keeper/utils/recipe_scaling.dart';

class MealPlanSheet extends ConsumerStatefulWidget {
  const MealPlanSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const MealPlanSheet(),
    );
  }

  @override
  ConsumerState<MealPlanSheet> createState() => _MealPlanSheetState();
}

class _MealPlanSheetState extends ConsumerState<MealPlanSheet> {
  bool _sending = false;

  Future<void> _sendWeekToGroceries(List<QueuedMeal> queue) async {
    if (_sending || queue.isEmpty) return;
    setState(() => _sending = true);

    try {
      final loaded = ref.read(recipesStreamProvider).valueOrNull ?? const [];
      final byId = <String, Recipe>{
        for (final r in loaded)
          if (r.firestoreId != null) r.firestoreId!: r,
      };
      final firestore = ref.read(firestoreServiceProvider);
      final scaledRecipes = <Recipe>[];

      for (final meal in queue) {
        final recipe =
            byId[meal.recipeId] ?? await firestore.getRecipeById(meal.recipeId);
        if (recipe != null) {
          scaledRecipes.add(RecipeScaler.scaleRecipe(recipe, meal.servings));
        }
      }

      if (!mounted) return;
      await GroceryActionHelper.addRecipes(context, ref, scaledRecipes);
      if (mounted) {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final queue = ref.watch(mealQueueProvider);
    final recipes = ref.watch(recipesStreamProvider).valueOrNull ?? const [];
    final byId = <String, Recipe>{
      for (final r in recipes)
        if (r.firestoreId != null) r.firestoreId!: r,
    };

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.8,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Icon(Icons.event_available, color: colors.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'This Week',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  if (queue.isNotEmpty)
                    TextButton(
                      onPressed: () =>
                          ref.read(mealQueueProvider.notifier).clear(),
                      child: const Text('Clear all'),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                queue.isEmpty
                    ? 'Pin recipes for the week and send all ingredients to your grocery list at once.'
                    : '${queue.length} meal${queue.length == 1 ? '' : 's'} planned. Adjust servings before sending to groceries.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              if (queue.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 32),
                  child: Column(
                    children: [
                      Icon(
                        Icons.calendar_today_outlined,
                        size: 40,
                        color: colors.outline,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'No meals queued yet',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Tap the calendar icon on any recipe card or detail page to add it here.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                )
              else ...[
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: queue.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final meal = queue[index];
                      final recipe = byId[meal.recipeId];
                      final category = recipe?.category;
                      return ListTile(
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 4),
                        leading: CircleAvatar(
                          backgroundColor: colors.primaryContainer,
                          child: Icon(
                            CategoryStyle.iconFor(category),
                            size: 18,
                            color: colors.onPrimaryContainer,
                          ),
                        ),
                        title: Text(
                          recipe?.title ?? meal.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${meal.servings} serving${meal.servings == 1 ? '' : 's'}',
                        ),
                        onTap: () {
                          Navigator.of(context).pop();
                          context.push(
                            '/recipe/${meal.recipeId}',
                            extra: recipe,
                          );
                        },
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Fewer servings',
                              icon: const Icon(Icons.remove_circle_outline,
                                  size: 20),
                              onPressed: meal.servings > 1
                                  ? () => ref
                                      .read(mealQueueProvider.notifier)
                                      .setServings(
                                          meal.recipeId, meal.servings - 1)
                                  : null,
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'More servings',
                              icon: const Icon(Icons.add_circle_outline,
                                  size: 20),
                              onPressed: () => ref
                                  .read(mealQueueProvider.notifier)
                                  .setServings(
                                      meal.recipeId, meal.servings + 1),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Remove from This Week',
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () => ref
                                  .read(mealQueueProvider.notifier)
                                  .remove(meal.recipeId),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          ref.read(showMealQueueOnlyProvider.notifier).state =
                              true;
                          Navigator.of(context).pop();
                        },
                        icon: const Icon(Icons.filter_list, size: 18),
                        label: const Text('Filter grid'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        onPressed:
                            _sending ? null : () => _sendWeekToGroceries(queue),
                        icon: _sending
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.add_shopping_cart_outlined,
                                size: 18),
                        label: const Text('Add week to groceries'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
