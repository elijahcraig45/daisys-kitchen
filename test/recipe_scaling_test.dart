import 'package:flutter_test/flutter_test.dart';
import 'package:recipe_keeper/models/ingredient.dart';
import 'package:recipe_keeper/models/recipe.dart';
import 'package:recipe_keeper/models/recipe_step.dart';
import 'package:recipe_keeper/utils/recipe_scaling.dart';

void main() {
  group('RecipeScaler.scaleAmount', () {
    test('returns original string verbatim at 1x', () {
      expect(RecipeScaler.scaleAmount('1 1/2', 1.0), '1 1/2');
      expect(RecipeScaler.scaleAmount('to taste', 1.0), 'to taste');
    });

    test('scales mixed numbers, fractions, unicode fractions, and ranges', () {
      expect(RecipeScaler.scaleAmount('1 1/2', 2.0), '3');
      expect(RecipeScaler.scaleAmount('3/4', 0.5), '3/8');
      expect(RecipeScaler.scaleAmount('1 ½', 2.0), '3');
      expect(RecipeScaler.scaleAmount('1 1/2 to 1 3/4', 2.0), '3 to 3 1/2');
      expect(RecipeScaler.scaleAmount('1/4 cup + 2 tbsp', 2.0), '1/2 cup + 4 tbsp');
    });

    test('formats large gram weights as decimals rather than kitchen fractions', () {
      expect(RecipeScaler.scaleAmount('225', 0.5), '112.5');
      expect(RecipeScaler.scaleAmount('350', 2.0), '700');
    });

    test('leaves non-quantities and temperatures untouched', () {
      expect(RecipeScaler.scaleAmount('to taste', 2.0), 'to taste');
      expect(RecipeScaler.scaleAmount('350F', 2.0), '350F');
    });
  });

  group('RecipeScaler.scaleUnit', () {
    test('scales parenthetical total weights while ignoring temperatures and per-item notes', () {
      expect(
        RecipeScaler.scaleUnit('cups (approx. 300g)', 2.0),
        'cups (approx. 600g)',
      );
      expect(
        RecipeScaler.scaleUnit('packs (~2-2.5 lbs each)', 2.0),
        'packs (~2-2.5 lbs each)',
      );
      expect(
        RecipeScaler.scaleUnit('cup (100F-110F)', 2.0),
        'cup (100F-110F)',
      );
    });
  });

  group('RecipeScaler.scaleRecipe', () {
    test('scales servings, ingredients, and step ingredients without mutating original', () {
      final base = Recipe(
        title: 'Pancakes',
        description: 'Classic pancakes.',
        servings: 4,
      );
      base.firestoreId = 'rec-1';
      base.visibility = 'public';
      base.createdBy = 'uid-1';
      base.createdByName = 'Henry Craig';
      base.ingredients.add(
        Ingredient(name: 'Flour', amount: '1 1/2', unit: 'cups'),
      );
      base.steps.add(
        RecipeStep(
          stepNumber: 1,
          title: 'Mix',
          description: 'Whisk dry ingredients.',
          ingredientsForStep: [
            Ingredient(name: 'Flour', amount: '1 1/2', unit: 'cups'),
          ],
        ),
      );

      final doubled = RecipeScaler.scaleRecipe(base, 8);

      expect(base.servings, 4);
      expect(base.ingredients.single.amount, '1 1/2');
      expect(doubled.servings, 8);
      expect(doubled.firestoreId, 'rec-1');
      expect(doubled.visibility, 'public');
      expect(doubled.createdByName, 'Henry Craig');
      expect(doubled.ingredients.single.amount, '3');
      expect(doubled.steps.single.ingredientsForStep!.single.amount, '3');
    });

    test('buildPrintableHtml escapes HTML characters', () {
      final recipe = Recipe(
        title: 'Bread & <Butter>',
        description: 'Warm "crusty" loaf.',
        servings: 2,
      );
      final html = RecipeScaler.buildPrintableHtml(recipe);
      expect(html, contains('Bread &amp; &lt;Butter&gt;'));
      expect(html, isNot(contains('<Butter>')));
    });
  });

  group('StepTimerDetector.detect', () {
    test('detects ranges using lower bound, compound hours, and seconds', () {
      final bake = StepTimerDetector.detect(
        'Bake at 400F for 18 to 22 minutes until golden brown.',
      );
      expect(bake.length, 1);
      expect(bake.single.seconds, 18 * 60);
      expect(bake.single.label, '18–22 min');

      final rise = StepTimerDetector.detect(
        'Place in an oiled bowl, cover, and rise for 1 hr 45 mins until doubled.',
      );
      expect(rise.length, 1);
      expect(rise.single.seconds, 105 * 60);

      final multi = StepTimerDetector.detect(
        'Sauté onion 3 minutes, then stir in garlic for 30-45 seconds.',
      );
      expect(multi.map((t) => t.seconds).toList(), [180, 30]);
    });
  });
}
