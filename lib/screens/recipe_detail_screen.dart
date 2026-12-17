import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:recipe_keeper/models/ingredient.dart';
import 'package:recipe_keeper/models/recipe.dart';
import 'package:recipe_keeper/providers/firebase_providers.dart';
import 'package:recipe_keeper/providers/meal_plan_provider.dart';
import 'package:recipe_keeper/theme/app_theme.dart';
import 'package:recipe_keeper/utils/category_style.dart';
import 'package:recipe_keeper/utils/grocery_action_helper.dart';
import 'package:recipe_keeper/utils/recipe_scaling.dart';
import 'package:recipe_keeper/utils/snackbar_helper.dart';
import 'package:recipe_keeper/utils/web_helpers.dart';

class RecipeDetailScreen extends ConsumerStatefulWidget {
  final String recipeId;
  final Recipe? recipe;

  const RecipeDetailScreen({super.key, required this.recipeId, this.recipe});

  @override
  ConsumerState<RecipeDetailScreen> createState() => _RecipeDetailScreenState();
}

class _RecipeDetailScreenState extends ConsumerState<RecipeDetailScreen> {
  Recipe? _currentRecipe;
  bool _isLoading = false;
  double _scaleFactor = 1.0;
  final Set<int> _checkedIngredients = <int>{};

  @override
  void initState() {
    super.initState();
    _currentRecipe = widget.recipe;
    if (_currentRecipe == null) {
      _loadRecipe();
    } else {
      _cacheImage(_currentRecipe!);
    }
  }

  void _cacheImage(Recipe recipe) {
    ref.read(imageCacheServiceProvider).cacheIfNeeded(recipe);
  }

  bool _isMine(Recipe recipe) {
    final uid = ref.read(currentUserProvider).valueOrNull?.uid;
    if (uid == null) return false;
    return recipe.createdBy == null || recipe.createdBy == uid;
  }

  int _baseServings(Recipe recipe) => recipe.servings > 0 ? recipe.servings : 1;

  String _formattedServingsCount(Recipe recipe) {
    final value = _baseServings(recipe) * _scaleFactor;
    return RecipeScaler.formatNumber(value);
  }

  int _roundedScaledServings(Recipe recipe) =>
      (_baseServings(recipe) * _scaleFactor).round().clamp(1, 1000);

  Recipe _scaledRecipe(Recipe recipe) =>
      RecipeScaler.scaleRecipeByFactor(recipe, _scaleFactor);

  Widget _buildSaveButton(Recipe recipe) {
    final saved =
        ref.watch(savedRecipeIdsProvider).valueOrNull ?? const <String>{};
    final isSaved =
        recipe.firestoreId != null && saved.contains(recipe.firestoreId);
    return IconButton(
      icon: Icon(isSaved ? Icons.bookmark : Icons.bookmark_border),
      tooltip: isSaved ? 'Remove from my recipes' : 'Save to my recipes',
      onPressed: () async {
        final ok =
            await ref.read(firestoreServiceProvider).setSaved(recipe, !isSaved);
        if (!mounted) return;
        if (ok) {
          SnackBarHelper.showSuccess(
            context,
            isSaved ? 'Removed from your recipes.' : 'Saved to your recipes.',
          );
        } else {
          SnackBarHelper.showError(
              context, 'Could not change that. Try again.');
        }
      },
    );
  }

  Future<String?> _forkForEditing(Recipe recipe) async {
    final proceed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Make your own copy'),
        content: const Text(
          'This recipe belongs to someone else. Editing it will create your own copy, '
          'kept private until you choose otherwise. The original stays as it is.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Make a copy'),
          ),
        ],
      ),
    );
    if (proceed != true) return null;

    final id = await ref.read(firestoreServiceProvider).forkForEditing(recipe);
    if (!mounted) return null;
    if (id == null) {
      SnackBarHelper.showError(context, 'Could not copy that recipe.');
    }
    return id;
  }

  Future<void> _reportRecipe(Recipe recipe) async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Report this recipe'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
                'An admin will take a look. The author is not told who reported it.'),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              maxLength: 300,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'What is wrong with it?',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, controller.text.trim()),
            child: const Text('Report'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (reason == null || reason.isEmpty || recipe.firestoreId == null) return;

    final ok = await ref
        .read(firestoreServiceProvider)
        .reportRecipe(recipe.firestoreId!, reason);
    if (!mounted) return;
    if (ok) {
      SnackBarHelper.showSuccess(context, 'Reported. Thank you.');
    } else {
      SnackBarHelper.showError(context, 'Could not send that report.');
    }
  }

  Future<void> _loadRecipe() async {
    setState(() => _isLoading = true);
    final firestoreService = ref.read(firestoreServiceProvider);
    final recipe = await firestoreService.getRecipeById(widget.recipeId);
    if (mounted) {
      setState(() {
        _currentRecipe = recipe;
        _isLoading = false;
      });
      if (recipe != null) _cacheImage(recipe);
    }
  }

  void _printRecipe(Recipe recipe) {
    final scaled = _scaledRecipe(recipe);
    final htmlDoc = RecipeScaler.buildPrintableHtml(scaled);
    WebHelpers.openPrintDocument(htmlDoc);
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (_currentRecipe == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Not Found')),
        body: Center(
          child: ElevatedButton(
            onPressed: () => context.go('/'),
            child: const Text('Back'),
          ),
        ),
      );
    }

    final recipe = _currentRecipe!;
    final resolvedId = recipe.firestoreId ?? widget.recipeId;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isSignedIn = ref.watch(isSignedInProvider);
    final isAdmin = ref.watch(isAdminProvider).valueOrNull ?? false;
    final isMine = _isMine(recipe);
    final favoriteIds =
        ref.watch(favoriteIdsProvider).valueOrNull ?? const <String>{};
    final isFavorite = favoriteIds.contains(resolvedId);
    final queuedIds = ref.watch(queuedRecipeIdsProvider);
    final isQueued = queuedIds.contains(resolvedId);

    final totalTime =
        (recipe.prepTimeMinutes ?? 0) + (recipe.cookTimeMinutes ?? 0);
    final displayImage = recipe.displayImageUrl;
    final hasImage = displayImage != null;
    final categoryVisuals = CategoryStyle.visualsFor(recipe.category, colors);
    final isScaled = (_scaleFactor - 1.0).abs() >= 1e-6;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: hasImage ? 300 : 140,
            pinned: true,
            foregroundColor: hasImage ? AppSemanticColors.onScrim : null,
            flexibleSpace: FlexibleSpaceBar(
              title: Text(
                recipe.title,
                style: hasImage
                    ? theme.textTheme.titleLarge?.copyWith(
                        color: AppSemanticColors.onScrim,
                        shadows: const [
                          Shadow(color: Color(0xCC000000), blurRadius: 8),
                        ],
                      )
                    : theme.textTheme.titleLarge,
              ),
              background: hasImage
                  ? Stack(
                      fit: StackFit.expand,
                      children: [
                        CachedNetworkImage(
                          imageUrl: displayImage,
                          fit: BoxFit.cover,
                          placeholder: (context, url) => Container(
                            color: colors.surfaceContainerHighest,
                            child: const Center(
                                child: CircularProgressIndicator()),
                          ),
                          errorWidget: (context, url, error) => Container(
                            color: categoryVisuals.background,
                            child: Icon(
                              categoryVisuals.icon,
                              size: 64,
                              color: categoryVisuals.accent,
                            ),
                          ),
                        ),
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.transparent,
                                Color(0xB3000000),
                              ],
                            ),
                          ),
                        ),
                      ],
                    )
                  : Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            categoryVisuals.background,
                            Color.lerp(
                              categoryVisuals.background,
                              colors.surface,
                              0.35,
                            )!,
                          ],
                        ),
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Positioned(
                            right: -20,
                            bottom: -24,
                            child: Icon(
                              categoryVisuals.icon,
                              size: 140,
                              color: categoryVisuals.accent
                                  .withValues(alpha: 0.14),
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
            actions: [
              IconButton(
                icon: Icon(
                  isQueued
                      ? Icons.event_available
                      : Icons.calendar_today_outlined,
                  color: isQueued ? colors.primary : null,
                ),
                tooltip:
                    isQueued ? 'Remove from This Week' : 'Add to This Week',
                onPressed: () {
                  recipe.firestoreId ??= resolvedId;
                  final added = ref.read(mealQueueProvider.notifier).toggle(
                        recipe,
                        servings: _roundedScaledServings(recipe),
                      );
                  SnackBarHelper.showInfo(
                    context,
                    added
                        ? 'Added "${recipe.title}" to This Week.'
                        : 'Removed "${recipe.title}" from This Week.',
                  );
                },
              ),
              IconButton(
                icon: Icon(
                  isFavorite ? Icons.favorite : Icons.favorite_border,
                  color: isFavorite ? colors.secondary : null,
                ),
                tooltip:
                    isFavorite ? 'Remove from favorites' : 'Add to favorites',
                onPressed: () async {
                  if (!isSignedIn) {
                    SnackBarHelper.showInfo(
                        context, 'Sign in to save favorites.');
                    return;
                  }
                  final ok = await ref
                      .read(firestoreServiceProvider)
                      .toggleFavorite(resolvedId, !isFavorite);
                  if (!mounted) return;
                  if (!ok) {
                    SnackBarHelper.showError(
                        context, 'Could not update favorite. Try again.');
                  }
                },
              ),
              if (isSignedIn && !isMine) _buildSaveButton(recipe),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert),
                itemBuilder: (c) => [
                  const PopupMenuItem(
                    value: 'groceries',
                    child: Row(
                      children: [
                        Icon(Icons.add_shopping_cart_outlined),
                        SizedBox(width: 8),
                        Text('Add to groceries'),
                      ],
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'print',
                    child: Row(
                      children: [
                        Icon(Icons.print_outlined),
                        SizedBox(width: 8),
                        Text('Print recipe'),
                      ],
                    ),
                  ),
                  if (isSignedIn)
                    PopupMenuItem(
                      value: 'edit',
                      child: Row(
                        children: [
                          const Icon(Icons.edit_outlined),
                          const SizedBox(width: 8),
                          Text(isMine ? 'Edit' : 'Make a copy and edit'),
                        ],
                      ),
                    ),
                  if (isSignedIn && !isMine)
                    const PopupMenuItem(
                      value: 'report',
                      child: Row(
                        children: [
                          Icon(Icons.flag_outlined),
                          SizedBox(width: 8),
                          Text('Report'),
                        ],
                      ),
                    ),
                  if (isSignedIn && (isMine || isAdmin))
                    PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: [
                          Icon(Icons.delete_outline, color: colors.error),
                          const SizedBox(width: 8),
                          Text('Delete',
                              style: TextStyle(color: colors.error)),
                        ],
                      ),
                    ),
                ],
                onSelected: (v) async {
                  if (v == 'groceries') {
                    await GroceryActionHelper.addRecipes(
                      context,
                      ref,
                      [_scaledRecipe(recipe)],
                    );
                  } else if (v == 'print') {
                    _printRecipe(recipe);
                  } else if (v == 'report') {
                    await _reportRecipe(recipe);
                  } else if (v == 'edit') {
                    if (!isMine) {
                      final router = GoRouter.of(context);
                      final forkedId = await _forkForEditing(recipe);
                      if (forkedId == null || !mounted) return;
                      final forked = await ref
                          .read(firestoreServiceProvider)
                          .getRecipeById(forkedId);
                      if (!mounted) return;
                      await router.push<bool>('/recipe/$forkedId/edit',
                          extra: forked);
                      if (mounted) await _loadRecipe();
                      return;
                    }
                    final result = await context.push<bool>(
                      '/recipe/${widget.recipeId}/edit',
                      extra: _currentRecipe,
                    );
                    if (result == true && mounted) {
                      await _loadRecipe();
                    }
                  } else if (v == 'delete') {
                    final conf = await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: const Text('Delete Recipe'),
                        content: Text(
                            'Are you sure you want to delete "${recipe.title}"?'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(c, false),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(c, true),
                            style: FilledButton.styleFrom(
                              backgroundColor: colors.error,
                            ),
                            child: const Text('Delete'),
                          ),
                        ],
                      ),
                    );
                    if (conf == true) {
                      if (!mounted) return;
                      // ignore: use_build_context_synchronously
                      final router = GoRouter.of(context);
                      final firestoreService =
                          ref.read(firestoreServiceProvider);
                      await firestoreService.deleteRecipe(resolvedId);
                      if (!mounted) return;
                      router.go('/');
                    }
                  }
                },
              ),
            ],
          ),

          // Content
          SliverToBoxAdapter(
            child: Center(
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(maxWidth: AppTheme.maxContentWidth),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Quick info cards
                      Row(
                        children: [
                          Expanded(
                            child: _InfoCard(
                              icon: Icons.schedule,
                              label: 'Prep',
                              value: recipe.prepTimeMinutes != null
                                  ? _formatDuration(recipe.prepTimeMinutes!)
                                  : '-',
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _InfoCard(
                              icon: Icons.timer,
                              label: 'Cook',
                              value: recipe.cookTimeMinutes != null
                                  ? _formatDuration(recipe.cookTimeMinutes!)
                                  : '-',
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _ServingsScalerCard(
                              servingsDisplay: _formattedServingsCount(recipe),
                              isScaled: isScaled,
                              onDecrement: () {
                                final base = _baseServings(recipe);
                                final current = (base * _scaleFactor).round();
                                if (current > 1) {
                                  setState(() {
                                    _scaleFactor = (current - 1) / base;
                                  });
                                } else if (_scaleFactor > 0.5) {
                                  setState(() => _scaleFactor = 0.5);
                                }
                              },
                              onIncrement: () {
                                final base = _baseServings(recipe);
                                final current = (base * _scaleFactor).round();
                                final next =
                                    _scaleFactor < 1.0 ? 1 : current + 1;
                                if (next <= 1000) {
                                  setState(() {
                                    _scaleFactor = next / base;
                                  });
                                }
                              },
                            ),
                          ),
                        ],
                      ),

                      if (totalTime > 0) ...[
                        const SizedBox(height: 8),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 8),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.access_time,
                                    size: 20, color: colors.primary),
                                const SizedBox(width: 8),
                                Text(
                                  'Total: ${_formatDuration(totalTime)}',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: colors.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],

                      const SizedBox(height: 16),

                      // Metadata chips (difficulty, category, cuisine, author, source)
                      _buildMetadataWrap(recipe, theme),

                      const SizedBox(height: 24),

                      // Description
                      if (recipe.description.isNotEmpty) ...[
                        Text(
                          recipe.description,
                          style:
                              theme.textTheme.bodyLarge?.copyWith(height: 1.6),
                        ),
                        const SizedBox(height: 24),
                      ],

                      // Clickable tags
                      if (recipe.tags != null && recipe.tags!.isNotEmpty) ...[
                        const Divider(),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Icon(Icons.local_offer_outlined,
                                size: 20, color: colors.secondary),
                            const SizedBox(width: 8),
                            Text(
                              'Tags',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: recipe.tags!
                              .map(
                                (tag) => ActionChip(
                                  label: Text(tag),
                                  tooltip: 'Filter by "$tag"',
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  onPressed: () {
                                    ref
                                        .read(selectedTagProvider.notifier)
                                        .state = tag;
                                    context.go('/');
                                  },
                                ),
                              )
                              .toList(),
                        ),
                        const SizedBox(height: 24),
                      ],

                      // Ingredients + Scale bar
                      const Divider(),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.shopping_basket_outlined,
                                  size: 24, color: colors.primary),
                              const SizedBox(width: 12),
                              Text(
                                'Ingredients',
                                style:
                                    theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                '${recipe.ingredients.length} items',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.secondary,
                                ),
                              ),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildScalePresetChip('1/2x', 0.5),
                              const SizedBox(width: 6),
                              _buildScalePresetChip('1x', 1.0),
                              const SizedBox(width: 6),
                              _buildScalePresetChip('2x', 2.0),
                              const SizedBox(width: 6),
                              _buildScalePresetChip('3x', 3.0),
                              if (_checkedIngredients.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                TextButton(
                                  onPressed: () =>
                                      setState(_checkedIngredients.clear),
                                  child: const Text('Clear checked'),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children:
                                recipe.ingredients.asMap().entries.map((entry) {
                              final idx = entry.key;
                              final scaledIng = RecipeScaler.scaleIngredient(
                                entry.value,
                                _scaleFactor,
                              );
                              final checked = _checkedIngredients.contains(idx);
                              return _buildIngredientRow(
                                index: idx,
                                ingredient: scaledIng,
                                checked: checked,
                                theme: theme,
                              );
                            }).toList(),
                          ),
                        ),
                      ),

                      const SizedBox(height: 32),

                      // Instructions
                      const Divider(),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Icon(Icons.format_list_numbered,
                              size: 24, color: colors.primary),
                          const SizedBox(width: 12),
                          Text(
                            'Instructions',
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '${recipe.steps.length} steps',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.secondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      ...recipe.steps.map((step) {
                        final displayTitle = step.title.isNotEmpty
                            ? step.title
                            : 'Step ${step.stepNumber}';
                        final hasDescription = step.description != null &&
                            step.description!.trim().isNotEmpty;
                        final timerMinutes = step.timerSeconds != null
                            ? step.timerSeconds! ~/ 60
                            : null;
                        final detectedTimers = step.timerSeconds == null
                            ? StepTimerDetector.detect(step.description)
                            : const <DetectedTimer>[];
                        final stepIngredients = (step.ingredientsForStep ?? [])
                            .map((i) =>
                                RecipeScaler.scaleIngredient(i, _scaleFactor))
                            .toList();
                        return Card(
                          margin: const EdgeInsets.only(bottom: 16),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                CircleAvatar(
                                  radius: 20,
                                  backgroundColor: colors.primaryContainer,
                                  child: Text(
                                    '${step.stepNumber}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: colors.onPrimaryContainer,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        displayTitle,
                                        style: theme.textTheme.titleMedium
                                            ?.copyWith(
                                                fontWeight: FontWeight.bold),
                                      ),
                                      if (hasDescription) ...[
                                        const SizedBox(height: 8),
                                        Text(
                                          step.description!,
                                          style: theme.textTheme.bodyLarge
                                              ?.copyWith(height: 1.5),
                                        ),
                                      ],
                                      if (stepIngredients.isNotEmpty) ...[
                                        const SizedBox(height: 12),
                                        Text(
                                          'Ingredients for this step',
                                          style: theme.textTheme.bodyMedium
                                              ?.copyWith(
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 6,
                                          children:
                                              stepIngredients.map((ingredient) {
                                            return Chip(
                                              label: Text(
                                                '${_formatIngredientAmount(ingredient)} ${ingredient.name}'
                                                    .trim(),
                                              ),
                                            );
                                          }).toList(),
                                        ),
                                      ],
                                      if (timerMinutes != null) ...[
                                        const SizedBox(height: 12),
                                        Row(
                                          children: [
                                            Icon(
                                              Icons.timer_outlined,
                                              size: 16,
                                              color: colors.secondary,
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              '$timerMinutes minutes${step.timerLabel != null ? ' · ${step.timerLabel}' : ''}',
                                              style: theme.textTheme.bodyMedium
                                                  ?.copyWith(
                                                color: colors.secondary,
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ] else if (detectedTimers.isNotEmpty) ...[
                                        const SizedBox(height: 10),
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 6,
                                          children: detectedTimers
                                              .map(
                                                (t) => Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Icon(
                                                      Icons.timer_outlined,
                                                      size: 15,
                                                      color: colors.secondary,
                                                    ),
                                                    const SizedBox(width: 4),
                                                    Text(
                                                      '${t.label} timer in Cooking Mode',
                                                      style: theme.textTheme
                                                          .labelMedium
                                                          ?.copyWith(
                                                        color: colors.secondary,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              )
                                              .toList(),
                                        ),
                                      ],
                                      if (!hasDescription &&
                                          stepIngredients.isEmpty &&
                                          timerMinutes == null)
                                        Text(
                                          'No additional details for this step.',
                                          style: theme.textTheme.bodyLarge
                                              ?.copyWith(height: 1.5),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),

                      // Notes
                      if (recipe.notes != null &&
                          recipe.notes!.trim().isNotEmpty) ...[
                        const Divider(),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Icon(Icons.notes_outlined,
                                size: 20, color: colors.secondary),
                            const SizedBox(width: 8),
                            Text(
                              "Chef's Notes",
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Card(
                          color:
                              colors.secondaryContainer.withValues(alpha: 0.3),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(
                              recipe.notes!,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                height: 1.55,
                              ),
                            ),
                          ),
                        ),
                      ],

                      const SizedBox(height: 80),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push(
          '/recipe/$resolvedId/cook',
          extra: _scaledRecipe(recipe),
        ),
        icon: const Icon(Icons.restaurant_menu),
        label: Text(
          isScaled
              ? 'Start Cooking (${_formattedServingsCount(recipe)} servings)'
              : 'Start Cooking',
        ),
        heroTag: 'cook_button',
      ),
    );
  }

  Widget _buildMetadataWrap(Recipe recipe, ThemeData theme) {
    final colors = theme.colorScheme;
    final source = (recipe.source ?? '').trim();
    final isUrlSource =
        source.startsWith('https://') || source.startsWith('http://');
    final author = (recipe.createdByName ?? '').trim();

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        Chip(
          avatar: Icon(
            Icons.bar_chart,
            size: 16,
            color: _difficultyAccent(recipe.difficulty),
          ),
          label: Text(_difficultyLabel(recipe.difficulty)),
        ),
        if (recipe.category != null && recipe.category!.trim().isNotEmpty)
          ActionChip(
            avatar: Icon(CategoryStyle.iconFor(recipe.category), size: 18),
            label: Text(recipe.category!),
            tooltip: 'Filter by ${recipe.category}',
            onPressed: () {
              ref.read(selectedCategoryProvider.notifier).state =
                  recipe.category;
              context.go('/');
            },
          ),
        if (recipe.cuisine != null && recipe.cuisine!.trim().isNotEmpty)
          Chip(
            avatar: const Icon(Icons.public, size: 18),
            label: Text(recipe.cuisine!),
          ),
        if (author.isNotEmpty)
          Chip(
            avatar: const Icon(Icons.person_outline, size: 18),
            label: Text('By $author'),
          ),
        if (source.isNotEmpty)
          isUrlSource
              ? ActionChip(
                  avatar: Icon(Icons.open_in_new,
                      size: 16, color: colors.primary),
                  label: Text(_shortenUrl(source)),
                  tooltip: source,
                  onPressed: () => WebHelpers.openExternalUrl(source),
                )
              : Chip(
                  avatar: const Icon(Icons.menu_book_outlined, size: 17),
                  label: Text(source),
                ),
      ],
    );
  }

  String _shortenUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return 'Source';
    return uri.host.replaceFirst(RegExp(r'^www\.'), '');
  }

  Widget _buildScalePresetChip(String label, double factor) {
    final selected = (_scaleFactor - factor).abs() < 1e-4;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      onSelected: (_) => setState(() => _scaleFactor = factor),
    );
  }

  Widget _buildIngredientRow({
    required int index,
    required Ingredient ingredient,
    required bool checked,
    required ThemeData theme,
  }) {
    final colors = theme.colorScheme;
    final amountText = _formatIngredientAmount(ingredient);
    final note = (ingredient.notes ?? '').trim();

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () {
        setState(() {
          if (checked) {
            _checkedIngredients.remove(index);
          } else {
            _checkedIngredients.add(index);
          }
        });
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: Checkbox(
                value: checked,
                onChanged: (_) {
                  setState(() {
                    if (checked) {
                      _checkedIngredients.remove(index);
                    } else {
                      _checkedIngredients.add(index);
                    }
                  });
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RichText(
                    text: TextSpan(
                      style: theme.textTheme.bodyLarge?.copyWith(
                        decoration:
                            checked ? TextDecoration.lineThrough : null,
                        color: checked
                            ? colors.onSurfaceVariant
                            : colors.onSurface,
                      ),
                      children: [
                        if (amountText.isNotEmpty)
                          TextSpan(
                            text: '$amountText ',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        TextSpan(text: ingredient.name),
                      ],
                    ),
                  ),
                  if (note.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        note,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _formatDuration(int minutes) {
    if (minutes < 60) return '${minutes}m';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }

  Color _difficultyAccent(DifficultyLevel difficulty) {
    final status = context.statusColors;
    switch (difficulty) {
      case DifficultyLevel.easy:
        return status.success;
      case DifficultyLevel.medium:
        return status.warning;
      case DifficultyLevel.hard:
        return Theme.of(context).colorScheme.error;
    }
  }

  String _difficultyLabel(DifficultyLevel difficulty) {
    return difficulty.name[0].toUpperCase() + difficulty.name.substring(1);
  }

  String _formatAmountUnit(String amount, String? unit) {
    final trimmedAmount = amount.trim();
    final trimmedUnit = unit?.trim() ?? '';
    if (trimmedAmount.isEmpty && trimmedUnit.isEmpty) {
      return '';
    }
    if (trimmedUnit.isEmpty) return trimmedAmount;
    if (trimmedAmount.isEmpty) return trimmedUnit;
    return '$trimmedAmount $trimmedUnit';
  }

  String _formatIngredientAmount(Ingredient ingredient) {
    final primary = _formatAmountUnit(ingredient.amount, ingredient.unit);
    final hasSecondary = ingredient.secondaryAmount != null &&
        ingredient.secondaryAmount!.trim().isNotEmpty;
    if (hasSecondary) {
      final secondary = _formatAmountUnit(
        ingredient.secondaryAmount!,
        ingredient.secondaryUnit,
      );
      if (secondary.isNotEmpty) {
        if (primary.isEmpty) return secondary;
        return '$primary ($secondary)';
      }
    }
    return primary;
  }
}

class _InfoCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _InfoCard({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        child: Column(
          children: [
            Icon(icon, size: 24, color: theme.colorScheme.primary),
            const SizedBox(height: 4),
            Text(
              value,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.secondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ServingsScalerCard extends StatelessWidget {
  const _ServingsScalerCard({
    required this.servingsDisplay,
    required this.isScaled,
    required this.onDecrement,
    required this.onIncrement,
  });

  final String servingsDisplay;
  final bool isScaled;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      color: isScaled
          ? colors.primaryContainer.withValues(alpha: 0.45)
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Column(
          children: [
            Icon(Icons.restaurant, size: 22, color: colors.primary),
            const SizedBox(height: 2),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 28,
                  height: 28,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    iconSize: 18,
                    tooltip: 'Fewer servings',
                    onPressed: onDecrement,
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    servingsDisplay,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                SizedBox(
                  width: 28,
                  height: 28,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    iconSize: 18,
                    tooltip: 'More servings',
                    onPressed: onIncrement,
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ),
              ],
            ),
            Text(
              isScaled ? 'Servings (scaled)' : 'Servings',
              style: theme.textTheme.bodySmall?.copyWith(
                color: isScaled ? colors.primary : colors.secondary,
                fontWeight: isScaled ? FontWeight.w600 : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
