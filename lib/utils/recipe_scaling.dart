import 'dart:convert';

import 'package:recipe_keeper/models/ingredient.dart';
import 'package:recipe_keeper/models/recipe.dart';

class DetectedTimer {
  const DetectedTimer({
    required this.seconds,
    required this.label,
  });

  final int seconds;
  final String label;
}

/// Scales ingredient quantities for non-default serving counts without mutating
/// the underlying recipe, and formats clean printable recipe sheets.
class RecipeScaler {
  const RecipeScaler._();

  static const Map<String, double> _unicodeFractions = {
    '½': 0.5,
    '⅓': 1 / 3,
    '⅔': 2 / 3,
    '¼': 0.25,
    '¾': 0.75,
    '⅕': 0.2,
    '⅖': 0.4,
    '⅗': 0.6,
    '⅘': 0.8,
    '⅙': 1 / 6,
    '⅛': 0.125,
    '⅜': 0.375,
    '⅝': 0.625,
    '⅞': 0.875,
  };

  static const List<(int, int)> _kitchenFractions = [
    (1, 8),
    (1, 6),
    (1, 4),
    (1, 3),
    (3, 8),
    (1, 2),
    (5, 8),
    (2, 3),
    (3, 4),
    (5, 6),
    (7, 8),
  ];

  // Order matters: mixed numbers and fractions must match before bare integers.
  static final RegExp _numberToken = RegExp(
    r'(\d+\s+\d+\s*/\s*\d+)'
    r'|(\d+\s*[½⅓⅔¼¾⅕⅖⅗⅘⅙⅛⅜⅝⅞])'
    r'|(\d+\s*/\s*\d+)'
    r'|([½⅓⅔¼¾⅕⅖⅗⅘⅙⅛⅜⅝⅞])'
    r'|(\d+(?:\.\d+)?)',
  );

  /// Scales numeric tokens in [amount] by [factor], leaving non-quantities such
  /// as `to taste` and temperature tokens such as `105F` untouched.
  static String scaleAmount(String amount, double factor) {
    if (amount.trim().isEmpty || factor <= 0 || (factor - 1.0).abs() < 1e-6) {
      return amount;
    }
    return _scaleTokens(amount, factor);
  }

  /// Scales parenthetical restatements in [unit] — e.g. `cups (approx. 300g)`
  /// becomes `cups (approx. 600g)` at 2x — while skipping per-item notes (`each`)
  /// and temperatures (`100F-110F`).
  static String? scaleUnit(String? unit, double factor) {
    if (unit == null ||
        unit.trim().isEmpty ||
        factor <= 0 ||
        (factor - 1.0).abs() < 1e-6) {
      return unit;
    }
    return unit.replaceAllMapped(RegExp(r'\(([^)]*)\)'), (match) {
      final inner = match.group(1)!;
      final lower = inner.toLowerCase();
      if (lower.contains('each') ||
          RegExp(r'\d+\s*°?\s*[fc]\b', caseSensitive: false).hasMatch(inner) ||
          inner.contains('%')) {
        return match.group(0)!;
      }
      return '(${_scaleTokens(inner, factor)})';
    });
  }

  static Ingredient scaleIngredient(Ingredient ingredient, double factor) {
    if ((factor - 1.0).abs() < 1e-6) return ingredient;
    return ingredient.copyWith(
      amount: scaleAmount(ingredient.amount, factor),
      unit: scaleUnit(ingredient.unit, factor),
      secondaryAmount: ingredient.secondaryAmount == null
          ? null
          : scaleAmount(ingredient.secondaryAmount!, factor),
      secondaryUnit: scaleUnit(ingredient.secondaryUnit, factor),
    );
  }

  /// Returns a copy of [recipe] scaled to [targetServings] so Cooking Mode and
  /// grocery exports see the exact quantities on screen.
  static Recipe scaleRecipe(Recipe recipe, int targetServings) {
    final base = recipe.servings > 0 ? recipe.servings : 1;
    if (targetServings <= 0 || targetServings == base) return recipe;
    return scaleRecipeByFactor(
      recipe,
      targetServings / base,
      servingsOverride: targetServings,
    );
  }

  static Recipe scaleRecipeByFactor(
    Recipe recipe,
    double factor, {
    int? servingsOverride,
  }) {
    if (factor <= 0 || (factor - 1.0).abs() < 1e-6) return recipe;
    final base = recipe.servings > 0 ? recipe.servings : 1;
    final nextServings =
        servingsOverride ?? (base * factor).round().clamp(1, 1000);

    final scaled = recipe.copyWith(servings: nextServings);
    scaled.ingredients
      ..clear()
      ..addAll(recipe.ingredients.map((i) => scaleIngredient(i, factor)));
    scaled.steps
      ..clear()
      ..addAll(recipe.steps.map((s) {
        if (s.ingredientsForStep == null || s.ingredientsForStep!.isEmpty) {
          return s;
        }
        return s.copyWith(
          ingredientsForStep: s.ingredientsForStep!
              .map((i) => scaleIngredient(i, factor))
              .toList(),
        );
      }));
    return scaled;
  }

  static String _scaleTokens(String input, double factor) {
    return input.replaceAllMapped(_numberToken, (match) {
      final token = match.group(0)!;
      final after = input.substring(match.end);
      // Do not scale temperatures (`375F`, `190C`, `350°F`) or percentages (`70%`).
      if (RegExp(r'^\s*(?:°\s*[FCfc]?|[FCfc]\b|%)').hasMatch(after)) {
        return token;
      }
      final parsed = _parseToken(token);
      if (parsed == null || !parsed.isFinite) return token;
      return formatNumber(parsed * factor);
    });
  }

  static double? _parseToken(String token) {
    final trimmed = token.trim();
    final mixed = RegExp(r'^(\d+)\s+(\d+)\s*/\s*(\d+)$').firstMatch(trimmed);
    if (mixed != null) {
      final d = double.parse(mixed.group(3)!);
      if (d == 0) return null;
      return double.parse(mixed.group(1)!) +
          double.parse(mixed.group(2)!) / d;
    }

    final mixedUni =
        RegExp(r'^(\d+)\s*([½⅓⅔¼¾⅕⅖⅗⅘⅙⅛⅜⅝⅞])$').firstMatch(trimmed);
    if (mixedUni != null) {
      return double.parse(mixedUni.group(1)!) +
          _unicodeFractions[mixedUni.group(2)!]!;
    }

    final frac = RegExp(r'^(\d+)\s*/\s*(\d+)$').firstMatch(trimmed);
    if (frac != null) {
      final d = double.parse(frac.group(2)!);
      if (d == 0) return null;
      return double.parse(frac.group(1)!) / d;
    }

    if (_unicodeFractions.containsKey(trimmed)) {
      return _unicodeFractions[trimmed];
    }

    return double.tryParse(trimmed);
  }

  /// Formats scaled values into readable kitchen quantities: fractions below 20
  /// (`1 1/2`, `3/4`), and clean decimals at or above 20 (`112.5`, `300`) where
  /// digital scale weights live.
  static String formatNumber(double value) {
    if (value <= 0) return '0';
    if (value >= 20) {
      final rounded = (value * 10).round() / 10;
      return rounded == rounded.roundToDouble()
          ? rounded.toStringAsFixed(0)
          : rounded.toStringAsFixed(1);
    }

    var whole = value.floor();
    final frac = value - whole;
    if (frac < 0.02) return '$whole';
    if (frac > 0.98) return '${whole + 1}';

    for (final (num, den) in _kitchenFractions) {
      if ((frac - num / den).abs() <= 0.02) {
        return whole == 0 ? '$num/$den' : '$whole $num/$den';
      }
    }

    final rounded = (value * 100).round() / 100;
    if (rounded == rounded.roundToDouble()) {
      return rounded.toStringAsFixed(0);
    }
    return rounded
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  /// Builds a self-contained HTML print sheet for [recipe].
  static String buildPrintableHtml(Recipe recipe) {
    const esc = HtmlEscape();
    String h(String text) => esc.convert(text);

    final metaParts = <String>[
      if (recipe.prepTimeMinutes != null) 'Prep: ${recipe.prepTimeMinutes} min',
      if (recipe.cookTimeMinutes != null) 'Cook: ${recipe.cookTimeMinutes} min',
      'Servings: ${recipe.servings}',
      if (recipe.category != null && recipe.category!.isNotEmpty)
        recipe.category!,
      if (recipe.cuisine != null && recipe.cuisine!.isNotEmpty) recipe.cuisine!,
    ];

    final ingredientsHtml = recipe.ingredients.map((i) {
      final qty = [i.amount.trim(), (i.unit ?? '').trim()]
          .where((s) => s.isNotEmpty)
          .join(' ');
      final note = (i.notes ?? '').trim();
      final line = [
        if (qty.isNotEmpty) '<strong>${h(qty)}</strong>',
        h(i.name.trim()),
        if (note.isNotEmpty) '<span class="muted">(${h(note)})</span>',
      ].join(' ');
      return '<li>$line</li>';
    }).join('\n');

    final stepsHtml = recipe.steps.map((s) {
      final title = s.title.trim();
      final body = (s.description ?? '').trim();
      final showHeading =
          title.isNotEmpty && title.toLowerCase() != 'step ${s.stepNumber}';
      final content = [
        if (showHeading) '<strong>${h(title)}.</strong>',
        if (body.isNotEmpty) h(body),
      ].join(' ');
      return '<li>$content</li>';
    }).join('\n');

    final notesSection = (recipe.notes != null && recipe.notes!.trim().isNotEmpty)
        ? '<h2>Notes</h2><div class="notes">${h(recipe.notes!.trim()).replaceAll('\n', '<br>')}</div>'
        : '';

    final sourceLine = (recipe.source != null && recipe.source!.trim().isNotEmpty)
        ? '<p class="source">Source: ${h(recipe.source!.trim())}</p>'
        : '';

    return '''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>${h(recipe.title)} — Daisy's Kitchen</title>
<style>
  body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; color: #192224; max-width: 740px; margin: 32px auto; padding: 0 24px; line-height: 1.55; }
  h1 { font-family: Georgia, "Times New Roman", serif; font-size: 28px; margin: 0 0 6px; color: #02333A; }
  h2 { font-family: Georgia, "Times New Roman", serif; font-size: 18px; margin: 24px 0 10px; border-bottom: 1px solid #D3DDDE; padding-bottom: 4px; color: #025159; }
  .meta { font-size: 13px; color: #4C6165; margin-bottom: 14px; }
  .desc { font-size: 15px; margin-bottom: 18px; }
  ul, ol { padding-left: 22px; margin: 0; }
  li { margin-bottom: 8px; }
  .muted { color: #4C6165; font-size: 0.92em; }
  .notes { background: #F6F8F8; border: 1px solid #D3DDDE; border-radius: 8px; padding: 12px 16px; font-size: 14px; }
  .source { margin-top: 20px; font-size: 12px; color: #4C6165; }
  .toolbar { display: flex; gap: 10px; margin-bottom: 20px; }
  .toolbar button { background: #025159; color: #fff; border: none; padding: 8px 16px; border-radius: 6px; cursor: pointer; font-size: 13px; }
  @media print { .toolbar { display: none; } body { margin: 0; padding: 12px; } }
</style>
</head>
<body>
  <div class="toolbar"><button onclick="window.print()">Print recipe</button></div>
  <h1>${h(recipe.title)}</h1>
  <div class="meta">${h(metaParts.join('  ·  '))}</div>
  ${recipe.description.trim().isNotEmpty ? '<div class="desc">${h(recipe.description.trim())}</div>' : ''}
  <h2>Ingredients</h2>
  <ul>$ingredientsHtml</ul>
  <h2>Instructions</h2>
  <ol>$stepsHtml</ol>
  $notesSection
  $sourceLine
  <script>window.addEventListener('load', function() { setTimeout(function() { window.print(); }, 200); });</script>
</body>
</html>''';
  }
}

/// Extracts runnable step timers out of free-text instructions when a recipe
/// does not define explicit `timerSeconds`.
class StepTimerDetector {
  const StepTimerDetector._();

  static final RegExp _compoundHourMin = RegExp(
    r'(\d+)\s*(?:hours?|hrs?|hr)\s*(?:and\s*)?(\d+)\s*(?:minutes?|mins?|min)\b',
    caseSensitive: false,
  );

  static final RegExp _singleOrRange = RegExp(
    r'(\d+(?:\.\d+)?)\s*(?:(?:-|–|to)\s*(\d+(?:\.\d+)?)\s*)?(hours?|hrs?|hr|minutes?|mins?|min|seconds?|secs?|sec)\b',
    caseSensitive: false,
  );

  static List<DetectedTimer> detect(String? instruction) {
    if (instruction == null || instruction.trim().isEmpty) return const [];

    final found = <DetectedTimer>[];
    final seenSeconds = <int>{};
    var remaining = instruction;

    remaining = remaining.replaceAllMapped(_compoundHourMin, (m) {
      final h = int.tryParse(m.group(1)!) ?? 0;
      final mins = int.tryParse(m.group(2)!) ?? 0;
      final secs = h * 3600 + mins * 60;
      if (secs > 0 && secs <= 86400 && seenSeconds.add(secs)) {
        found.add(DetectedTimer(
          seconds: secs,
          label: '${h}h ${mins}m',
        ));
      }
      return ' ';
    });

    for (final m in _singleOrRange.allMatches(remaining)) {
      final low = double.tryParse(m.group(1)!);
      if (low == null || low <= 0) continue;
      final highRaw = m.group(2);
      final unitRaw = m.group(3)!.toLowerCase();

      final int unitSeconds;
      final String shortUnit;
      if (unitRaw.startsWith('h')) {
        unitSeconds = 3600;
        shortUnit = 'hr';
      } else if (unitRaw.startsWith('m')) {
        unitSeconds = 60;
        shortUnit = 'min';
      } else {
        unitSeconds = 1;
        shortUnit = 'sec';
      }

      // Use the lower bound of a range so the cook checks before food overcooks.
      final seconds = (low * unitSeconds).round();
      if (seconds <= 0 || seconds > 86400) continue;
      if (!seenSeconds.add(seconds)) continue;

      final lowLabel = _trimDecimal(m.group(1)!);
      final label = highRaw != null
          ? '$lowLabel–${_trimDecimal(highRaw)} $shortUnit'
          : '$lowLabel $shortUnit';
      found.add(DetectedTimer(seconds: seconds, label: label));
    }

    return found;
  }

  static String _trimDecimal(String raw) =>
      raw.endsWith('.0') ? raw.substring(0, raw.length - 2) : raw;
}
