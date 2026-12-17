import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:recipe_keeper/models/recipe.dart';
import 'package:recipe_keeper/providers/firebase_providers.dart';
import 'package:recipe_keeper/providers/gemini_providers.dart';
import 'package:recipe_keeper/providers/meal_plan_provider.dart';
import 'package:recipe_keeper/services/import_export_service.dart';
import 'package:recipe_keeper/theme/app_theme.dart';
import 'package:recipe_keeper/utils/app_constants.dart';
import 'package:recipe_keeper/utils/category_style.dart';
import 'package:recipe_keeper/utils/debouncer.dart';
import 'package:recipe_keeper/utils/snackbar_helper.dart';
import 'package:recipe_keeper/widgets/meal_plan_sheet.dart';
import 'package:recipe_keeper/widgets/recipe_card.dart';

class HomeScreen extends ConsumerStatefulWidget {
  final String? initialCategory;

  const HomeScreen({super.key, this.initialCategory});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final _searchController = TextEditingController();
  final _searchDebouncer = Debouncer();
  final _importExportService = ImportExportService();

  @override
  void initState() {
    super.initState();
    final initialCategory = widget.initialCategory;
    if (initialCategory != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(selectedCategoryProvider.notifier).state = initialCategory;
        }
      });
    }
  }

  @override
  void dispose() {
    _searchDebouncer.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final recipesAsync = ref.watch(recipesStreamProvider);
    final categories = ref.watch(categoriesProvider);
    final categoryCounts = ref.watch(categoryCountsProvider);
    final scopedTotal = ref.watch(scopedRecipesProvider).length;
    final authService = ref.watch(authServiceProvider);
    final userAsync = ref.watch(currentUserProvider);
    final isAdmin = ref.watch(isAdminProvider).valueOrNull ?? false;
    final queuedMeals = ref.watch(mealQueueProvider);
    final queuedIds = ref.watch(queuedRecipeIdsProvider);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWideScreen = screenWidth > 900;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Icon(Icons.restaurant_menu, size: 28),
            const SizedBox(width: 12),
            Text(
              AppConstants.appName,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: Theme.of(context).appBarTheme.foregroundColor,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'This Week (${queuedMeals.length})',
            onPressed: () => MealPlanSheet.show(context),
            icon: Badge(
              isLabelVisible: queuedMeals.isNotEmpty,
              label: Text('${queuedMeals.length}'),
              child: const Icon(Icons.calendar_today_outlined),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.shopping_basket_outlined),
            tooltip: 'Groceries',
            onPressed: () => context.push('/groceries'),
          ),
          userAsync.when(
            data: (user) {
              if (user == null) {
                return IconButton(
                  icon: const Icon(Icons.login),
                  tooltip: 'Sign In',
                  onPressed: () => _showSignInDialog(context, ref),
                );
              }
              final displayName = user.displayName ?? user.email ?? 'User';
              final photoUrl = user.photoURL;

              return PopupMenuButton<String>(
                icon: CircleAvatar(
                  radius: 16,
                  backgroundImage:
                      photoUrl != null ? NetworkImage(photoUrl) : null,
                  child: photoUrl == null
                      ? Text(displayName[0].toUpperCase())
                      : null,
                ),
                tooltip: displayName,
                onSelected: (value) async {
                  if (value == 'household') {
                    context.push('/household');
                  } else if (value == 'signout') {
                    await authService.signOut();
                    if (mounted) {
                      SnackBarHelper.showInfo(context, 'Signed out.');
                    }
                  }
                },
                itemBuilder: (context) => [
                  PopupMenuItem(
                    enabled: false,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayName,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        if (isAdmin)
                          Text(
                            'Admin',
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(color: context.statusColors.success),
                          ),
                      ],
                    ),
                  ),
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    value: 'household',
                    child: Row(
                      children: [
                        const Icon(Icons.group_outlined),
                        const SizedBox(width: 8),
                        Text(ref.watch(myHouseholdProvider).valueOrNull == null
                            ? 'Set up a household'
                            : 'Household'),
                      ],
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'signout',
                    child: Row(
                      children: [
                        Icon(Icons.logout),
                        SizedBox(width: 8),
                        Text('Sign Out'),
                      ],
                    ),
                  ),
                ],
              );
            },
            loading: () => const SizedBox(width: 48),
            error: (_, __) => const SizedBox(width: 48),
          ),
          const SizedBox(width: 4),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'import',
                child: Row(
                  children: [
                    Icon(Icons.file_download),
                    SizedBox(width: 8),
                    Text('Import Recipes'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'export',
                child: Row(
                  children: [
                    Icon(Icons.file_upload),
                    SizedBox(width: 8),
                    Text('Export All'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'favorites',
                child: Row(
                  children: [
                    Icon(Icons.favorite),
                    SizedBox(width: 8),
                    Text('Show Favorites'),
                  ],
                ),
              ),
            ],
            onSelected: (value) async {
              if (value == 'import') {
                await _importRecipes();
              } else if (value == 'export') {
                await _exportAllRecipes();
              } else if (value == 'favorites') {
                ref.read(showFavoritesOnlyProvider.notifier).state = true;
              }
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      drawer: isWideScreen
          ? null
          : Drawer(
              child: Builder(
                builder: (drawerContext) => SafeArea(
                  child: _buildSidebar(
                    categories: categories,
                    categoryCounts: categoryCounts,
                    scopedTotal: scopedTotal,
                    queuedCount: queuedMeals.length,
                    onNavigate: () => Scaffold.of(drawerContext).closeDrawer(),
                  ),
                ),
              ),
            ),
      body: Row(
        children: [
          if (isWideScreen)
            Container(
              width: 280,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                border: Border(
                  right: BorderSide(
                    color: Theme.of(context).dividerColor,
                    width: 1,
                  ),
                ),
              ),
              child: _buildSidebar(
                categories: categories,
                categoryCounts: categoryCounts,
                scopedTotal: scopedTotal,
                queuedCount: queuedMeals.length,
              ),
            ),

          Expanded(
            child: Column(
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    border: Border(
                      bottom: BorderSide(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                    ),
                  ),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                        maxWidth: AppTheme.maxContentWidth - 48),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(child: _buildScopeBar()),
                            const SizedBox(width: 12),
                            _buildSortButton(),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _searchController,
                          decoration: InputDecoration(
                            hintText:
                                'Search recipes by name, ingredients, or tags...',
                            prefixIcon: const Icon(Icons.search),
                            suffixIcon: _searchController.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear),
                                    onPressed: () {
                                      _searchController.clear();
                                      _searchDebouncer.cancel();
                                      ref
                                          .read(searchQueryProvider.notifier)
                                          .state = '';
                                      setState(() {});
                                    },
                                  )
                                : null,
                          ),
                          onChanged: (value) {
                            setState(() {});
                            _searchDebouncer(() {
                              if (!mounted) return;
                              ref.read(searchQueryProvider.notifier).state =
                                  value;
                            });
                          },
                        ),
                        if (!isWideScreen) ...[
                          const SizedBox(height: 12),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                _buildDifficultyChip(DifficultyLevel.easy),
                                const SizedBox(width: 8),
                                _buildDifficultyChip(DifficultyLevel.medium),
                                const SizedBox(width: 8),
                                _buildDifficultyChip(DifficultyLevel.hard),
                              ],
                            ),
                          ),
                        ],
                        _buildActiveFiltersStrip(),
                      ],
                    ),
                  ),
                ),

                Expanded(
                  child: recipesAsync.when(
                    data: (_) {
                      final filteredRecipes =
                          ref.watch(firestoreFilteredRecipesProvider);

                      if (filteredRecipes.isEmpty) {
                        return _buildEmptyState();
                      }

                      return LayoutBuilder(
                        builder: (context, constraints) => _buildRecipeGrid(
                          filteredRecipes,
                          queuedIds,
                          constraints.maxWidth,
                        ),
                      );
                    },
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (error, stack) => Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.error_outline,
                              size: 40,
                              color: Theme.of(context).colorScheme.error),
                          const SizedBox(height: 16),
                          Text('Error: $error'),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: userAsync.when(
        data: (user) => user != null
            ? FloatingActionButton.extended(
                onPressed: () => _showAddRecipeOptions(context),
                icon: const Icon(Icons.add),
                label: const Text('New Recipe'),
              )
            : null,
        loading: () => null,
        error: (_, __) => null,
      ),
    );
  }

  Widget _buildSortButton() {
    final sortOrder = ref.watch(recipeSortOrderProvider);
    final label = switch (sortOrder) {
      RecipeSortOrder.newest => 'Newest',
      RecipeSortOrder.quickest => 'Quickest',
      RecipeSortOrder.alphabetical => 'A-Z',
    };

    return PopupMenuButton<RecipeSortOrder>(
      tooltip: 'Sort recipes',
      initialValue: sortOrder,
      onSelected: (next) =>
          ref.read(recipeSortOrderProvider.notifier).state = next,
      itemBuilder: (context) => const [
        PopupMenuItem(
          value: RecipeSortOrder.newest,
          child: Text('Newest first'),
        ),
        PopupMenuItem(
          value: RecipeSortOrder.quickest,
          child: Text('Quickest total time'),
        ),
        PopupMenuItem(
          value: RecipeSortOrder.alphabetical,
          child: Text('Alphabetical (A-Z)'),
        ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.swap_vert,
              size: 18,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Text(label, style: Theme.of(context).textTheme.labelLarge),
          ],
        ),
      ),
    );
  }

  Widget _buildActiveFiltersStrip() {
    final selectedCategory = ref.watch(selectedCategoryProvider);
    final selectedDifficulty = ref.watch(selectedDifficultyProvider);
    final selectedTag = ref.watch(selectedTagProvider);
    final showFavorites = ref.watch(showFavoritesOnlyProvider);
    final showQueue = ref.watch(showMealQueueOnlyProvider);

    final chips = <Widget>[
      if (selectedCategory != null)
        InputChip(
          avatar: Icon(CategoryStyle.iconFor(selectedCategory), size: 16),
          label: Text(selectedCategory),
          onDeleted: () =>
              ref.read(selectedCategoryProvider.notifier).state = null,
        ),
      if (selectedDifficulty != null)
        InputChip(
          label: Text(
            selectedDifficulty.name[0].toUpperCase() +
                selectedDifficulty.name.substring(1),
          ),
          onDeleted: () =>
              ref.read(selectedDifficultyProvider.notifier).state = null,
        ),
      if (selectedTag != null && selectedTag.isNotEmpty)
        InputChip(
          avatar: const Icon(Icons.local_offer_outlined, size: 15),
          label: Text(selectedTag),
          onDeleted: () => ref.read(selectedTagProvider.notifier).state = null,
        ),
      if (showFavorites)
        InputChip(
          avatar: Icon(
            Icons.favorite,
            size: 15,
            color: Theme.of(context).colorScheme.secondary,
          ),
          label: const Text('Favorites'),
          onDeleted: () =>
              ref.read(showFavoritesOnlyProvider.notifier).state = false,
        ),
      if (showQueue)
        InputChip(
          avatar: Icon(
            Icons.event_available,
            size: 15,
            color: Theme.of(context).colorScheme.primary,
          ),
          label: const Text('This Week'),
          onDeleted: () =>
              ref.read(showMealQueueOnlyProvider.notifier).state = false,
        ),
    ];

    if (chips.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ...chips,
          if (chips.length > 1)
            TextButton(
              onPressed: _clearAllFilters,
              child: const Text('Clear all'),
            ),
        ],
      ),
    );
  }

  void _clearAllFilters() {
    ref.read(selectedCategoryProvider.notifier).state = null;
    ref.read(selectedDifficultyProvider.notifier).state = null;
    ref.read(selectedTagProvider.notifier).state = null;
    ref.read(showFavoritesOnlyProvider.notifier).state = false;
    ref.read(showMealQueueOnlyProvider.notifier).state = false;
  }

  Widget _buildSidebar({
    required List<String> categories,
    required Map<String, int> categoryCounts,
    required int scopedTotal,
    required int queuedCount,
    VoidCallback? onNavigate,
  }) {
    final inDrawer = onNavigate != null;
    final selectedCategory = ref.watch(selectedCategoryProvider);
    final showQueue = ref.watch(showMealQueueOnlyProvider);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: Text(
            'Categories',
            style: Theme.of(context).textTheme.labelMedium,
          ),
        ),
        ListTile(
          leading: const Icon(Icons.all_inclusive),
          title: const Text('All Recipes'),
          trailing: _buildCountBadge(scopedTotal),
          selected: selectedCategory == null && !showQueue,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
          onTap: () {
            ref.read(selectedCategoryProvider.notifier).state = null;
            ref.read(showMealQueueOnlyProvider.notifier).state = false;
            onNavigate?.call();
          },
        ),
        if (queuedCount > 0)
          ListTile(
            leading: const Icon(Icons.event_available),
            title: const Text('This Week'),
            trailing: _buildCountBadge(queuedCount),
            selected: showQueue,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            onTap: () {
              ref.read(showMealQueueOnlyProvider.notifier).state = !showQueue;
              onNavigate?.call();
            },
          ),
        ...categories.map((category) {
          final count = categoryCounts[category] ?? 0;
          return ListTile(
            leading: Icon(CategoryStyle.iconFor(category)),
            title: Text(category),
            trailing: _buildCountBadge(count),
            selected: selectedCategory == category,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            onTap: () {
              ref.read(selectedCategoryProvider.notifier).state = category;
              onNavigate?.call();
            },
          );
        }),
        if (!inDrawer) ...[
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 20, 12, 12),
            child: Text(
              'Difficulty',
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ),
          _buildDifficultyListTile(DifficultyLevel.easy),
          _buildDifficultyListTile(DifficultyLevel.medium),
          _buildDifficultyListTile(DifficultyLevel.hard),
        ],
        const Divider(),
        ListTile(
          leading: const Icon(Icons.privacy_tip_outlined),
          title: const Text('Privacy and terms'),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          onTap: () {
            onNavigate?.call();
            context.push('/privacy');
          },
        ),
      ],
    );
  }

  Widget _buildCountBadge(int count) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        '$count',
        style: theme.textTheme.labelSmall,
      ),
    );
  }

  Widget _buildScopeBar() {
    final scope = ref.watch(recipeScopeProvider);
    final hasHousehold = ref.watch(myHouseholdProvider).valueOrNull != null;

    return Align(
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SegmentedButton<RecipeScope>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
                value: RecipeScope.community, label: Text('Community')),
            ButtonSegment(value: RecipeScope.mine, label: Text('Mine')),
            ButtonSegment(
                value: RecipeScope.household, label: Text('Household')),
          ],
          selected: {scope},
          onSelectionChanged: (selection) {
            final next = selection.first;
            if (next == RecipeScope.household && !hasHousehold) {
              context.push('/household');
              return;
            }
            ref.read(recipeScopeProvider.notifier).state = next;
            ref.read(showFavoritesOnlyProvider.notifier).state = false;
            ref.read(selectedCategoryProvider.notifier).state = null;
          },
        ),
      ),
    );
  }

  Widget _buildDifficultyListTile(DifficultyLevel level) {
    final icons = {
      DifficultyLevel.easy: Icons.sentiment_satisfied,
      DifficultyLevel.medium: Icons.sentiment_neutral,
      DifficultyLevel.hard: Icons.whatshot,
    };

    return ListTile(
      leading: Icon(icons[level]),
      title: Text(level.name[0].toUpperCase() + level.name.substring(1)),
      selected: ref.watch(selectedDifficultyProvider) == level,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
      ),
      onTap: () {
        final notifier = ref.read(selectedDifficultyProvider.notifier);
        notifier.state = notifier.state == level ? null : level;
      },
    );
  }

  Widget _buildDifficultyChip(DifficultyLevel level) {
    final icons = {
      DifficultyLevel.easy: Icons.sentiment_satisfied,
      DifficultyLevel.medium: Icons.sentiment_neutral,
      DifficultyLevel.hard: Icons.whatshot,
    };

    return FilterChip(
      avatar: Icon(icons[level], size: 18),
      label: Text(level.name[0].toUpperCase() + level.name.substring(1)),
      selected: ref.watch(selectedDifficultyProvider) == level,
      onSelected: (selected) {
        ref.read(selectedDifficultyProvider.notifier).state =
            selected ? level : null;
      },
    );
  }

  Widget _buildRecipeGrid(
    List<Recipe> recipes,
    Set<String> queuedIds,
    double availableWidth,
  ) {
    final contentWidth = availableWidth > AppTheme.maxContentWidth
        ? AppTheme.maxContentWidth
        : availableWidth;

    int crossAxisCount = 1;
    if (contentWidth > 1000) {
      crossAxisCount = 3;
    } else if (contentWidth > 640) {
      crossAxisCount = 2;
    }

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: AppTheme.maxContentWidth),
        child: GridView.builder(
          padding: const EdgeInsets.all(24),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            childAspectRatio: 0.82,
            crossAxisSpacing: 20,
            mainAxisSpacing: 20,
          ),
          itemCount: recipes.length,
          itemBuilder: (context, index) =>
              _buildRecipeCard(recipes[index], queuedIds),
        ),
      ),
    );
  }

  Widget _buildRecipeCard(Recipe recipe, Set<String> queuedIds) {
    final id = recipe.firestoreId;
    final isQueued = id != null && queuedIds.contains(id);

    return RecipeCard(
      recipe: recipe,
      isQueued: isQueued,
      onToggleQueue: id == null
          ? null
          : () {
              final added =
                  ref.read(mealQueueProvider.notifier).toggle(recipe);
              SnackBarHelper.showInfo(
                context,
                added
                    ? 'Added "${recipe.title}" to This Week.'
                    : 'Removed "${recipe.title}" from This Week.',
              );
            },
      onTap: () => context.push(
        '/recipe/${recipe.firestoreId}',
        extra: recipe,
      ),
    );
  }

  Widget _buildEmptyState() {
    final hint = ref.watch(recipeScopeProvider) == RecipeScope.mine &&
            ref.watch(currentUserProvider).valueOrNull == null
        ? 'Sign in to add your own.'
        : null;

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.restaurant_menu,
            size: 44,
            color: Theme.of(context).colorScheme.outline,
          ),
          const SizedBox(height: 20),
          Text(
            'Nothing here',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          if (hint != null) ...[
            const SizedBox(height: 8),
            Text(
              hint,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _importRecipes() async {
    try {
      final firestoreService = ref.read(firestoreServiceProvider);
      final recipes = await _importExportService.importRecipes();

      if (recipes.isEmpty) {
        return;
      }

      int successCount = 0;
      for (final recipe in recipes) {
        final id = await firestoreService.addRecipe(recipe);
        if (id != null) successCount++;
      }

      if (mounted) {
        SnackBarHelper.showSuccess(
            context, 'Imported $successCount of ${recipes.length} recipe(s).');
      }
    } catch (e) {
      if (mounted) {
        SnackBarHelper.showError(context, 'Import failed: $e');
      }
    }
  }

  Future<void> _exportAllRecipes() async {
    try {
      final recipesAsync = ref.read(recipesStreamProvider);
      final recipes = recipesAsync.value ?? [];

      if (recipes.isEmpty) {
        if (mounted) {
          SnackBarHelper.showInfo(context, 'There are no recipes to export.');
        }
        return;
      }

      await _importExportService.exportAllRecipes(recipes);

      if (mounted) {
        SnackBarHelper.showSuccess(
            context, 'Exported ${recipes.length} recipe(s).');
      }
    } catch (e) {
      if (mounted) {
        SnackBarHelper.showError(context, 'Export failed: $e');
      }
    }
  }

  void _showSignInDialog(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign in'),
        content:
            const Text('To add or edit recipes. Browsing needs no account.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton.icon(
            onPressed: () async {
              Navigator.pop(context);
              final authService = ref.read(authServiceProvider);

              try {
                final result = await authService.signInWithGoogle();
                if (result != null && mounted) {
                  final user = result.user;
                  SnackBarHelper.showSuccess(context,
                      'Welcome, ${user?.displayName ?? user?.email ?? 'friend'}.');
                } else if (mounted) {
                  SnackBarHelper.showWarning(context, 'Sign-in was cancelled.');
                }
              } catch (e) {
                if (mounted) {
                  SnackBarHelper.showError(context, 'Sign-in failed: $e');
                }
              }
            },
            icon: const Icon(Icons.login),
            label: const Text('Sign in with Google'),
          ),
        ],
      ),
    );
  }

  void _showAddRecipeOptions(BuildContext context) {
    final isGeminiEnabled =
        ref.read(isGeminiEnabledProvider).valueOrNull ?? false;

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.add_circle_outline, size: 28),
                  const SizedBox(width: 12),
                  Text(
                    'Add New Recipe',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.edit_note),
                ),
                title: const Text('Step-by-Step Editor'),
                subtitle:
                    const Text('Create recipe manually with full control'),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () {
                  Navigator.pop(context);
                  context.push('/recipe/new');
                },
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: isGeminiEnabled
                        ? Theme.of(context).colorScheme.tertiaryContainer
                        : Theme.of(context).colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    Icons.auto_awesome,
                    size: 20,
                    color: isGeminiEnabled
                        ? Theme.of(context).colorScheme.onTertiaryContainer
                        : Theme.of(context).colorScheme.outline,
                  ),
                ),
                title: Row(
                  children: [
                    const Text('Quick Paste Import'),
                    if (isGeminiEnabled) ...[
                      const SizedBox(width: 8),
                      Icon(Icons.verified,
                          size: 16, color: context.statusColors.success),
                    ],
                  ],
                ),
                subtitle: Text(
                  isGeminiEnabled
                      ? 'Paste a whole recipe and let AI structure it'
                      : 'Requires a Gemini API key in Remote Config',
                ),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                enabled: isGeminiEnabled,
                onTap: isGeminiEnabled
                    ? () {
                        Navigator.pop(context);
                        _showQuickPasteImport(context);
                      }
                    : null,
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showQuickPasteImport(BuildContext context) async {
    final controller = TextEditingController();
    bool isProcessing = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Row(
            children: [
              Icon(Icons.auto_awesome,
                  color: Theme.of(context).colorScheme.tertiary, size: 22),
              const SizedBox(width: 12),
              const Expanded(
                child: Text('Quick Paste Import'),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Paste your entire recipe below — ingredients, steps, servings, everything. '
                  'The AI will structure it into a proper recipe with both customary and metric units.',
                  style: TextStyle(fontSize: 14),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: controller,
                  decoration: const InputDecoration(
                    labelText: 'Paste Recipe Here',
                    hintText:
                        'Title: Chocolate Chip Cookies\n\nIngredients:\n- 2 cups flour\n- 1 cup sugar\n...',
                    border: OutlineInputBorder(),
                    alignLabelWithHint: true,
                  ),
                  maxLines: 12,
                  enabled: !isProcessing,
                  autofocus: true,
                ),
                if (isProcessing) ...[
                  const SizedBox(height: 16),
                  const LinearProgressIndicator(),
                  const SizedBox(height: 8),
                  const Text(
                    'Extracting your recipe...',
                    style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic),
                    textAlign: TextAlign.center,
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed:
                  isProcessing ? null : () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              onPressed: isProcessing || controller.text.trim().isEmpty
                  ? null
                  : () async {
                      final text = controller.text.trim();
                      setDialogState(() => isProcessing = true);

                      try {
                        final recipe = await ref.read(
                          extractRecipeFromTextProvider(text).future,
                        );

                        if (!context.mounted) return;

                        if (recipe == null) {
                          Navigator.pop(dialogContext);
                          SnackBarHelper.showWarning(context,
                              'Could not extract a recipe. Try again with more detail.');
                          return;
                        }

                        final firestoreService =
                            ref.read(firestoreServiceProvider);
                        final authService = ref.read(authServiceProvider);
                        final user = authService.currentUser;

                        if (user != null) {
                          await firestoreService.addRecipe(recipe);
                        }

                        Navigator.pop(dialogContext);

                        if (!context.mounted) return;

                        SnackBarHelper.showSuccess(context,
                            'Added "${recipe.title}" to your collection.');
                      } catch (e) {
                        if (!context.mounted) return;
                        Navigator.pop(dialogContext);
                        SnackBarHelper.showError(context, 'Import failed: $e');
                      }
                    },
              icon: const Icon(Icons.auto_awesome),
              label: const Text('Import Recipe'),
            ),
          ],
        ),
      ),
    );

    controller.dispose();
  }
}
