import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:recipe_keeper/models/recipe.dart';
import 'package:recipe_keeper/utils/category_style.dart';

/// Grid tile for a single recipe.
class RecipeCard extends StatelessWidget {
  const RecipeCard({
    super.key,
    required this.recipe,
    required this.onTap,
    this.isQueued = false,
    this.onToggleQueue,
  });

  final Recipe recipe;
  final VoidCallback onTap;
  final bool isQueued;
  final VoidCallback? onToggleQueue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final categoryLabel = (recipe.category ?? '').trim();

    return Card(
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _Image(recipe: recipe),
                  if (categoryLabel.isNotEmpty)
                    Positioned(
                      top: 10,
                      left: 10,
                      child: _CategoryPill(category: categoryLabel),
                    ),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (onToggleQueue != null)
                          _ActionBadge(
                            tooltip: isQueued
                                ? 'Remove from This Week'
                                : 'Add to This Week',
                            onPressed: onToggleQueue!,
                            isActive: isQueued,
                            child: Icon(
                              isQueued
                                  ? Icons.event_available
                                  : Icons.calendar_today_outlined,
                              size: 14,
                              color: isQueued
                                  ? colors.onPrimary
                                  : colors.onSurfaceVariant,
                            ),
                          ),
                        if (recipe.isFavorite) ...[
                          const SizedBox(width: 6),
                          _Badge(
                            child: Icon(
                              Icons.favorite,
                              size: 14,
                              color: colors.secondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      recipe.title,
                      style: theme.textTheme.titleMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (recipe.description.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        recipe.description,
                        style: theme.textTheme.bodySmall,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    const Spacer(),
                    _MetaRow(recipe: recipe),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Image extends StatelessWidget {
  const _Image({required this.recipe});

  final Recipe recipe;

  @override
  Widget build(BuildContext context) {
    final url = recipe.displayImageUrl;
    if (url == null || url.isEmpty) {
      return _CategoryArt(recipe: recipe);
    }

    return CachedNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      placeholder: (context, _) => _CategoryArt(recipe: recipe),
      errorWidget: (context, _, __) => _CategoryArt(recipe: recipe),
    );
  }
}

class _CategoryArt extends StatelessWidget {
  const _CategoryArt({required this.recipe});

  final Recipe recipe;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final visuals = CategoryStyle.visualsFor(recipe.category, colors);
    final cuisine = (recipe.cuisine ?? '').trim();

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            visuals.background,
            Color.lerp(visuals.background, colors.surfaceContainerLowest, 0.28)!,
          ],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            right: -14,
            bottom: -14,
            child: Icon(
              visuals.icon,
              size: 104,
              color: visuals.accent.withValues(alpha: 0.12),
            ),
          ),
          Center(
            child: Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: colors.surfaceContainerLowest.withValues(alpha: 0.78),
                shape: BoxShape.circle,
                border: Border.all(
                  color: visuals.accent.withValues(alpha: 0.28),
                ),
              ),
              child: Icon(
                visuals.icon,
                size: 28,
                color: visuals.accent,
              ),
            ),
          ),
          if (cuisine.isNotEmpty)
            Positioned(
              left: 12,
              bottom: 10,
              child: Text(
                cuisine,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: visuals.foreground.withValues(alpha: 0.8),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CategoryPill extends StatelessWidget {
  const _CategoryPill({required this.category});

  final String category;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            CategoryStyle.iconFor(category),
            size: 13,
            color: colors.primary,
          ),
          const SizedBox(width: 5),
          Text(
            category,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest.withValues(alpha: 0.92),
        shape: BoxShape.circle,
        border: Border.all(color: colors.outlineVariant),
      ),
      child: child,
    );
  }
}

class _ActionBadge extends StatelessWidget {
  const _ActionBadge({
    required this.child,
    required this.tooltip,
    required this.onPressed,
    required this.isActive,
  });

  final Widget child;
  final String tooltip;
  final VoidCallback onPressed;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: isActive
            ? colors.primary
            : colors.surfaceContainerLowest.withValues(alpha: 0.92),
        shape: CircleBorder(
          side: BorderSide(
            color: isActive ? colors.primary : colors.outlineVariant,
          ),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.all(7),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.recipe});

  final Recipe recipe;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final parts = <String>[
      if (recipe.totalTimeMinutes > 0) _formatMinutes(recipe.totalTimeMinutes),
      if (recipe.servings > 0)
        '${recipe.servings} serving${recipe.servings == 1 ? '' : 's'}',
      _difficultyLabel(recipe.difficulty),
    ];

    return Row(
      children: [
        Icon(Icons.schedule, size: 14, color: colors.onSurfaceVariant),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            parts.join('  ·  '),
            style: theme.textTheme.labelMedium,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  static String _formatMinutes(int minutes) {
    if (minutes < 60) return '$minutes min';
    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    return rest == 0 ? '$hours hr' : '$hours hr $rest min';
  }

  static String _difficultyLabel(DifficultyLevel level) {
    return level.name[0].toUpperCase() + level.name.substring(1);
  }
}
