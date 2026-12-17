import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:recipe_keeper/models/recipe.dart';
import 'package:recipe_keeper/providers/firebase_providers.dart';
import 'package:recipe_keeper/screens/cooking_mode_screen.dart';
import 'package:recipe_keeper/screens/grocery_screen.dart';
import 'package:recipe_keeper/screens/home_screen.dart';
import 'package:recipe_keeper/screens/household_screen.dart';
import 'package:recipe_keeper/screens/privacy_screen.dart';
import 'package:recipe_keeper/screens/recipe_detail_screen.dart';
import 'package:recipe_keeper/screens/recipe_editor_screen.dart';

final router = GoRouter(
  initialLocation: '/',
  routes: [
    GoRoute(
      path: '/',
      name: 'home',
      builder: (context, state) => const HomeScreen(),
    ),
    GoRoute(
      path: '/groceries',
      name: 'groceries',
      builder: (context, state) => const GroceryScreen(),
    ),
    GoRoute(
      path: '/privacy',
      name: 'privacy',
      builder: (context, state) => const PrivacyScreen(),
    ),
    GoRoute(
      path: '/household',
      name: 'household',
      builder: (context, state) => const HouseholdScreen(),
    ),
    GoRoute(
      path: '/recipe/new',
      name: 'recipe-new',
      builder: (context, state) => const RecipeEditorScreen(),
    ),
    GoRoute(
      path: '/recipe/:id/edit',
      name: 'recipe-edit',
      builder: (context, state) {
        final id = state.pathParameters['id']!;
        final extra = state.extra;
        return _LoadedRecipeRoute(
          recipeId: id,
          initialRecipe: extra is Recipe ? extra : null,
          builder: (recipe) => RecipeEditorScreen(recipe: recipe),
        );
      },
    ),
    GoRoute(
      path: '/recipe/:id',
      name: 'recipe-detail',
      builder: (context, state) {
        final id = state.pathParameters['id']!;
        final extra = state.extra;
        return RecipeDetailScreen(
          recipeId: id,
          recipe: extra is Recipe ? extra : null,
        );
      },
    ),
    GoRoute(
      path: '/recipe/:id/cook',
      name: 'cooking-mode',
      builder: (context, state) {
        final id = state.pathParameters['id']!;
        final extra = state.extra;
        return _LoadedRecipeRoute(
          recipeId: id,
          initialRecipe: extra is Recipe ? extra : null,
          builder: (recipe) => CookingModeScreen(recipe: recipe),
        );
      },
    ),
    GoRoute(
      path: '/category/:category',
      name: 'category',
      builder: (context, state) {
        final category = state.pathParameters['category']!;
        return HomeScreen(initialCategory: category);
      },
    ),
  ],
  errorBuilder: (context, state) => const _NotFoundPage(),
);

/// Resolves a [Recipe] by id when browser refresh or a direct link arrives
/// without GoRouter's in-memory `state.extra`.
class _LoadedRecipeRoute extends ConsumerStatefulWidget {
  const _LoadedRecipeRoute({
    required this.recipeId,
    required this.initialRecipe,
    required this.builder,
  });

  final String recipeId;
  final Recipe? initialRecipe;
  final Widget Function(Recipe recipe) builder;

  @override
  ConsumerState<_LoadedRecipeRoute> createState() => _LoadedRecipeRouteState();
}

class _LoadedRecipeRouteState extends ConsumerState<_LoadedRecipeRoute> {
  Recipe? _recipe;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _recipe = widget.initialRecipe;
    if (_recipe == null) {
      _fetch();
    }
  }

  Future<void> _fetch() async {
    setState(() => _loading = true);
    final loaded = await ref
        .read(firestoreServiceProvider)
        .getRecipeById(widget.recipeId);
    if (!mounted) return;
    setState(() {
      _recipe = loaded;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_recipe != null) {
      return widget.builder(_recipe!);
    }
    if (_loading) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    return const _NotFoundPage();
  }
}

class _NotFoundPage extends StatelessWidget {
  const _NotFoundPage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Page Not Found')),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.error_outline,
              size: 48,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(height: 16),
            Text(
              'Recipe not found',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => context.go('/'),
              child: const Text('Back to Recipes'),
            ),
          ],
        ),
      ),
    );
  }
}
