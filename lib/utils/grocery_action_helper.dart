import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:recipe_keeper/models/recipe.dart';
import 'package:recipe_keeper/providers/firebase_providers.dart';
import 'package:recipe_keeper/providers/meal_plan_provider.dart';
import 'package:recipe_keeper/services/household_service.dart';
import 'package:recipe_keeper/utils/snackbar_helper.dart';

class GroceryActionHelper {
  const GroceryActionHelper._();

  static String defaultKitchenName(String? displayNameOrEmail) {
    final raw = (displayNameOrEmail ?? '').trim();
    if (raw.isEmpty) return 'My Kitchen';
    final first = raw.split(RegExp(r'[\s@]+')).first.trim();
    if (first.isEmpty) return 'My Kitchen';
    final capitalised = first[0].toUpperCase() + first.substring(1);
    return "$capitalised's Kitchen";
  }

  /// Adds one or more recipes to the household grocery list if available,
  /// offers one-tap synced list setup for solo signed-in users, and falls back
  /// seamlessly to a browser-persisted list when signed out.
  static Future<void> addRecipes(
    BuildContext context,
    WidgetRef ref,
    List<Recipe> recipes,
  ) async {
    if (recipes.isEmpty) return;

    final household = ref.read(myHouseholdProvider).valueOrNull;
    if (household != null) {
      await _addToHousehold(context, ref, household.id, recipes);
      return;
    }

    final user = ref.read(currentUserProvider).valueOrNull;
    if (user == null) {
      _addToLocal(context, ref, recipes, signedOut: true);
      return;
    }

    final choice = await showDialog<_GroceryTargetChoice>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Start your grocery list'),
        content: const Text(
          'Create a synced kitchen list tied to your account, or keep items in '
          'this browser only. You can invite household members to a synced list '
          'at any time.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: () =>
                Navigator.pop(dialogContext, _GroceryTargetChoice.local),
            child: const Text('This browser only'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, _GroceryTargetChoice.synced),
            child: const Text('Create synced list'),
          ),
        ],
      ),
    );

    if (!context.mounted || choice == null) return;

    if (choice == _GroceryTargetChoice.local) {
      _addToLocal(context, ref, recipes, signedOut: false);
      return;
    }

    try {
      final name = defaultKitchenName(user.displayName ?? user.email);
      final householdId = await ref.read(householdServiceProvider).create(name);
      if (!context.mounted) return;
      if (householdId == null) {
        SnackBarHelper.showError(
          context,
          'Could not create your synced list. Saved in this browser instead.',
        );
        _addToLocal(context, ref, recipes, signedOut: false);
        return;
      }
      await _addToHousehold(context, ref, householdId, recipes);
    } on HouseholdException catch (e) {
      if (!context.mounted) return;
      SnackBarHelper.showError(context, e.message);
    }
  }

  static Future<void> _addToHousehold(
    BuildContext context,
    WidgetRef ref,
    String householdId,
    List<Recipe> recipes,
  ) async {
    final service = ref.read(groceryServiceProvider);
    var totalAdded = 0;
    for (final recipe in recipes) {
      totalAdded += await service.addRecipe(householdId, recipe);
    }
    if (!context.mounted) return;
    SnackBarHelper.showSuccess(
      context,
      totalAdded == 0
          ? 'Everything was already on the list. Quantities updated.'
          : 'Added $totalAdded new item(s) to groceries.',
    );
  }

  static void _addToLocal(
    BuildContext context,
    WidgetRef ref,
    List<Recipe> recipes, {
    required bool signedOut,
  }) {
    final notifier = ref.read(localGroceryProvider.notifier);
    var totalAdded = 0;
    for (final recipe in recipes) {
      totalAdded += notifier.addRecipe(recipe);
    }
    final suffix = signedOut ? ' (saved in this browser).' : '.';
    SnackBarHelper.showSuccess(
      context,
      totalAdded == 0
          ? 'Everything was already on the list. Quantities updated$suffix'
          : 'Added $totalAdded new item(s) to groceries$suffix',
    );
  }
}

enum _GroceryTargetChoice { local, synced }
