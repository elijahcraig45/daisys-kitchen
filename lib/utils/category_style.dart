import 'package:flutter/material.dart';

/// Theme-derived visual tokens per recipe category so cards without photos
/// have distinct, readable character in both light and dark modes.
class CategoryVisuals {
  const CategoryVisuals({
    required this.icon,
    required this.background,
    required this.foreground,
    required this.accent,
  });

  final IconData icon;
  final Color background;
  final Color foreground;
  final Color accent;
}

class CategoryStyle {
  const CategoryStyle._();

  static IconData iconFor(String? category) {
    final key = (category ?? '').trim().toLowerCase();
    if (key.contains('breakfast') || key.contains('brunch')) {
      return Icons.free_breakfast_outlined;
    }
    if (key.contains('bread') || key.contains('baking')) {
      return Icons.bakery_dining_outlined;
    }
    if (key.contains('dessert') || key.contains('sweet')) {
      return Icons.cake_outlined;
    }
    if (key.contains('drink') || key.contains('cocktail') || key.contains('beverage')) {
      return Icons.local_bar_outlined;
    }
    if (key.contains('lunch') || key.contains('salad') || key.contains('sandwich')) {
      return Icons.lunch_dining_outlined;
    }
    if (key.contains('sauce') || key.contains('seasoning') || key.contains('condiment')) {
      return Icons.soup_kitchen_outlined;
    }
    if (key.contains('appetizer') || key.contains('snack') || key.contains('side')) {
      return Icons.tapas_outlined;
    }
    return Icons.dinner_dining_outlined;
  }

  static CategoryVisuals visualsFor(String? category, ColorScheme colors) {
    final key = (category ?? '').trim().toLowerCase();
    final icon = iconFor(category);

    // Three theme containers plus balanced lerps between them give six warm,
    // theme-native palettes without introducing hardcoded colour literals.
    if (key.contains('breakfast') ||
        key.contains('bread') ||
        key.contains('baking')) {
      return CategoryVisuals(
        icon: icon,
        background: colors.secondaryContainer,
        foreground: colors.onSecondaryContainer,
        accent: colors.secondary,
      );
    }

    if (key.contains('dessert')) {
      return CategoryVisuals(
        icon: icon,
        background: Color.lerp(
          colors.secondaryContainer,
          colors.surfaceContainerHigh,
          0.35,
        )!,
        foreground: colors.onSecondaryContainer,
        accent: colors.secondary,
      );
    }

    if (key.contains('drink') || key.contains('cocktail')) {
      return CategoryVisuals(
        icon: icon,
        background: colors.tertiaryContainer,
        foreground: colors.onTertiaryContainer,
        accent: colors.tertiary,
      );
    }

    if (key.contains('sauce') ||
        key.contains('seasoning') ||
        key.contains('appetizer') ||
        key.contains('snack')) {
      return CategoryVisuals(
        icon: icon,
        background: Color.lerp(
          colors.primaryContainer,
          colors.secondaryContainer,
          0.5,
        )!,
        foreground: colors.onSurface,
        accent: colors.primary,
      );
    }

    if (key.contains('lunch')) {
      return CategoryVisuals(
        icon: icon,
        background: Color.lerp(
          colors.tertiaryContainer,
          colors.surfaceContainerHigh,
          0.35,
        )!,
        foreground: colors.onTertiaryContainer,
        accent: colors.tertiary,
      );
    }

    return CategoryVisuals(
      icon: icon,
      background: colors.primaryContainer,
      foreground: colors.onPrimaryContainer,
      accent: colors.primary,
    );
  }
}
