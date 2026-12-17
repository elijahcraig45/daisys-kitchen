import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:recipe_keeper/providers/meal_plan_provider.dart';
import 'package:recipe_keeper/services/auth_service.dart';
import 'package:recipe_keeper/services/firestore_service.dart';
import 'package:recipe_keeper/services/grocery_service.dart';
import 'package:recipe_keeper/services/household_service.dart';
import 'package:recipe_keeper/models/recipe.dart';
import '../services/image_cache_service.dart';

enum RecipeSortOrder { newest, quickest, alphabetical }

// Filter and sort state providers for Firestore
final searchQueryProvider = StateProvider<String>((ref) => '');
final selectedCategoryProvider = StateProvider<String?>((ref) => null);
final selectedDifficultyProvider =
    StateProvider<DifficultyLevel?>((ref) => null);
final selectedTagProvider = StateProvider<String?>((ref) => null);
final showFavoritesOnlyProvider = StateProvider<bool>((ref) => false);
final showMealQueueOnlyProvider = StateProvider<bool>((ref) => false);
final recipeSortOrderProvider =
    StateProvider<RecipeSortOrder>((ref) => RecipeSortOrder.newest);

/// Auth service provider
final authServiceProvider = Provider<AuthService>((ref) => AuthService());

/// Firestore service provider
final firestoreServiceProvider =
    Provider<FirestoreService>((ref) => FirestoreService());

/// Current user provider
final currentUserProvider = StreamProvider<User?>((ref) {
  final authService = ref.watch(authServiceProvider);
  return authService.authStateChanges;
});

/// Is admin provider (reactive)
///
/// Async because admin is a Firestore field rather than an email comparison — the same
/// field firestore.rules reads, so the app and the rules cannot disagree.
final isAdminProvider = FutureProvider<bool>((ref) async {
  final user = await ref.watch(currentUserProvider.future);
  if (user == null) return false;
  return ref.watch(authServiceProvider).isAdmin;
});

/// Is signed in provider (reactive)
final isSignedInProvider = Provider<bool>((ref) {
  final userAsync = ref.watch(currentUserProvider);

  return userAsync.when(
    data: (user) => user != null,
    loading: () => false,
    error: (_, __) => false,
  );
});

/// Recipes stream provider (real-time updates)
final recipesStreamProvider = StreamProvider<List<Recipe>>((ref) {
  final firestoreService = ref.watch(firestoreServiceProvider);
  return firestoreService.getRecipesStream();
});

/// Households: create, invite, join, leave.
final householdServiceProvider =
    Provider<HouseholdService>((ref) => HouseholdService());

/// The signed-in user's household, or null.
final myHouseholdProvider = StreamProvider<Household?>((ref) {
  return ref.watch(householdServiceProvider).watchMyHousehold();
});

/// Which slice of the library is on screen. Filtering happens here rather than in a
/// screen, so every surface agrees about what "mine" means.
enum RecipeScope { mine, household, community }

/// Community is the default because it is the only scope guaranteed to have something in
/// it for an arrival — signed out, or signed in with nothing written yet.
final recipeScopeProvider =
    StateProvider<RecipeScope>((ref) => RecipeScope.community);

/// The household grocery list.
final groceryServiceProvider =
    Provider<GroceryService>((ref) => GroceryService());

/// Items on a household's list. Family-scoped by household id, so the stream is torn
/// down and rebuilt if someone joins or leaves rather than watching a stale list.
final groceryItemsProvider =
    StreamProvider.family<List<GroceryItem>, String>((ref, householdId) {
  return ref.watch(groceryServiceProvider).watchItems(householdId);
});

/// Recipe ids saved from the community. A save is a reference; editing forks it.
final savedRecipeIdsProvider = StreamProvider<Set<String>>((ref) {
  return ref.watch(firestoreServiceProvider).watchSavedRecipeIds();
});

/// The signed-in user's favourite recipe ids.
///
/// Favourites moved off the recipe document — an `isFavorite` field there was shared
/// state, so one person favouriting something marked it for everyone.
final favoriteIdsProvider = StreamProvider<Set<String>>((ref) {
  return ref.watch(firestoreServiceProvider).watchFavoriteIds();
});

/// Recipes belonging to the active [RecipeScope], before search/category/tag filters.
///
/// Kept separate so sidebar category counts reflect the active shelf (`Community`,
/// `Mine`, or `Household`) rather than counting across shelves you are not viewing.
final scopedRecipesProvider = Provider<List<Recipe>>((ref) {
  final recipesAsync = ref.watch(recipesStreamProvider);
  final favoriteIds =
      ref.watch(favoriteIdsProvider).valueOrNull ?? const <String>{};
  final scope = ref.watch(recipeScopeProvider);
  final myUid = ref.watch(currentUserProvider).valueOrNull?.uid;
  final myHouseholdId = ref.watch(myHouseholdProvider).valueOrNull?.id;
  final savedIds =
      ref.watch(savedRecipeIdsProvider).valueOrNull ?? const <String>{};

  return recipesAsync.when(
    data: (recipes) {
      for (final recipe in recipes) {
        recipe.isFavorite = recipe.firestoreId != null &&
            favoriteIds.contains(recipe.firestoreId);
      }
      return recipes.where((r) {
        switch (scope) {
          case RecipeScope.mine:
            return r.createdBy == myUid ||
                (r.firestoreId != null && savedIds.contains(r.firestoreId));
          case RecipeScope.household:
            return myHouseholdId != null &&
                r.visibility == 'household' &&
                r.householdId == myHouseholdId;
          case RecipeScope.community:
            return r.visibility == 'public';
        }
      }).toList();
    },
    loading: () => const [],
    error: (_, __) => const [],
  );
});

/// Filtered and sorted recipes for the home grid.
final firestoreFilteredRecipesProvider = Provider<List<Recipe>>((ref) {
  final scoped = ref.watch(scopedRecipesProvider);
  final searchQuery = ref.watch(searchQueryProvider);
  final selectedCategory = ref.watch(selectedCategoryProvider);
  final selectedDifficulty = ref.watch(selectedDifficultyProvider);
  final selectedTag = ref.watch(selectedTagProvider);
  final showFavoritesOnly = ref.watch(showFavoritesOnlyProvider);
  final showMealQueueOnly = ref.watch(showMealQueueOnlyProvider);
  final queuedIds = ref.watch(queuedRecipeIdsProvider);
  final sortOrder = ref.watch(recipeSortOrderProvider);

  var filtered = List<Recipe>.from(scoped);

  if (searchQuery.isNotEmpty) {
    final query = searchQuery.toLowerCase();
    filtered = filtered.where((recipe) => _matches(recipe, query)).toList();
  }

  if (selectedCategory != null) {
    final category = selectedCategory.toLowerCase();
    filtered =
        filtered.where((r) => r.category?.toLowerCase() == category).toList();
  }

  if (selectedDifficulty != null) {
    filtered =
        filtered.where((r) => r.difficulty == selectedDifficulty).toList();
  }

  if (selectedTag != null && selectedTag.isNotEmpty) {
    final tag = selectedTag.toLowerCase();
    filtered = filtered
        .where((r) => r.tags?.any((t) => t.toLowerCase() == tag) ?? false)
        .toList();
  }

  if (showFavoritesOnly) {
    filtered = filtered.where((r) => r.isFavorite).toList();
  }

  if (showMealQueueOnly) {
    filtered = filtered
        .where((r) => r.firestoreId != null && queuedIds.contains(r.firestoreId))
        .toList();
  }

  switch (sortOrder) {
    case RecipeSortOrder.newest:
      filtered.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    case RecipeSortOrder.quickest:
      filtered.sort((a, b) {
        // Recipes with no recorded time sort after timed ones rather than claiming 0 min.
        final timeA = a.totalTimeMinutes > 0 ? a.totalTimeMinutes : 999999;
        final timeB = b.totalTimeMinutes > 0 ? b.totalTimeMinutes : 999999;
        final cmp = timeA.compareTo(timeB);
        return cmp != 0 ? cmp : a.title.compareTo(b.title);
      });
    case RecipeSortOrder.alphabetical:
      filtered.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  }

  return filtered;
});

bool _matches(Recipe recipe, String query) {
  bool contains(String? value) =>
      value != null && value.toLowerCase().contains(query);

  return contains(recipe.title) ||
      contains(recipe.description) ||
      contains(recipe.category) ||
      contains(recipe.cuisine) ||
      (recipe.tags?.any(contains) ?? false) ||
      recipe.ingredients.any((i) => contains(i.name));
}

/// Recipe count per category in the active [RecipeScope].
final categoryCountsProvider = Provider<Map<String, int>>((ref) {
  final scoped = ref.watch(scopedRecipesProvider);
  final counts = <String, int>{};
  for (final recipe in scoped) {
    final cat = recipe.category?.trim();
    if (cat != null && cat.isNotEmpty) {
      counts[cat] = (counts[cat] ?? 0) + 1;
    }
  }
  return counts;
});

/// Unique sorted categories in the active [RecipeScope].
final categoriesProvider = Provider<List<String>>((ref) {
  final counts = ref.watch(categoryCountsProvider);
  final categories = counts.keys.toList()..sort();
  return categories;
});

/// Re-hosting of external recipe images. A single instance, because it remembers which
/// recipes it has already tried and a new one every rebuild would keep re-asking.
final imageCacheServiceProvider =
    Provider<ImageCacheService>((ref) => ImageCacheService());
