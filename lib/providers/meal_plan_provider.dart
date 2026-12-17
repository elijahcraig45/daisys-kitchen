import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:recipe_keeper/models/recipe.dart';
import 'package:recipe_keeper/services/grocery_service.dart';
import 'package:recipe_keeper/services/ingredient_parser.dart';
import 'package:recipe_keeper/utils/web_helpers.dart';

class QueuedMeal {
  const QueuedMeal({
    required this.recipeId,
    required this.title,
    required this.servings,
  });

  final String recipeId;
  final String title;
  final int servings;

  QueuedMeal copyWith({
    String? title,
    int? servings,
  }) {
    return QueuedMeal(
      recipeId: recipeId,
      title: title ?? this.title,
      servings: servings ?? this.servings,
    );
  }

  Map<String, dynamic> toJson() => {
        'recipeId': recipeId,
        'title': title,
        'servings': servings,
      };

  static QueuedMeal? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['recipeId'];
    final title = raw['title'];
    final servings = raw['servings'];
    if (id is! String || id.isEmpty) return null;
    return QueuedMeal(
      recipeId: id,
      title: title is String ? title : 'Recipe',
      servings: servings is int && servings > 0 ? servings : 4,
    );
  }
}

class MealQueueNotifier extends StateNotifier<List<QueuedMeal>> {
  MealQueueNotifier() : super(_loadInitial());

  static const String _storageKey = 'daisys_kitchen_meal_queue_v1';

  static List<QueuedMeal> _loadInitial() {
    final raw = WebHelpers.readLocal(_storageKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .map(QueuedMeal.fromJson)
          .whereType<QueuedMeal>()
          .toList();
    } catch (_) {
      return const [];
    }
  }

  void _persist() {
    if (state.isEmpty) {
      WebHelpers.writeLocal(_storageKey, null);
      return;
    }
    WebHelpers.writeLocal(
      _storageKey,
      jsonEncode(state.map((m) => m.toJson()).toList()),
    );
  }

  bool contains(String? recipeId) {
    if (recipeId == null || recipeId.isEmpty) return false;
    return state.any((m) => m.recipeId == recipeId);
  }

  /// Returns `true` if the recipe is now queued, `false` if removed.
  bool toggle(Recipe recipe, {int? servings}) {
    final id = recipe.firestoreId;
    if (id == null || id.isEmpty) return false;
    if (contains(id)) {
      remove(id);
      return false;
    }
    state = [
      ...state,
      QueuedMeal(
        recipeId: id,
        title: recipe.title,
        servings: servings ?? (recipe.servings > 0 ? recipe.servings : 1),
      ),
    ];
    _persist();
    return true;
  }

  void setServings(String recipeId, int servings) {
    if (servings < 1 || servings > 1000) return;
    state = [
      for (final meal in state)
        if (meal.recipeId == recipeId)
          meal.copyWith(servings: servings)
        else
          meal,
    ];
    _persist();
  }

  void remove(String recipeId) {
    state = state.where((m) => m.recipeId != recipeId).toList();
    _persist();
  }

  void clear() {
    state = const [];
    _persist();
  }
}

final mealQueueProvider =
    StateNotifierProvider<MealQueueNotifier, List<QueuedMeal>>(
  (ref) => MealQueueNotifier(),
);

final queuedRecipeIdsProvider = Provider<Set<String>>((ref) {
  final meals = ref.watch(mealQueueProvider);
  return {for (final m in meals) m.recipeId};
});

class _StoredLocalItem {
  const _StoredLocalItem({
    required this.item,
    required this.raw,
  });

  final GroceryItem item;
  final List<String> raw;

  Map<String, dynamic> toJson() => {
        'id': item.id,
        'display': item.display,
        'canonicalName': item.canonicalName,
        'aisle': item.aisle,
        'done': item.done,
        'quantityLabel': item.quantityLabel,
        'sourceTitles': item.sourceTitles,
        'raw': raw,
      };

  static _StoredLocalItem? fromJson(Object? value) {
    if (value is! Map) return null;
    final id = value['id'];
    final canonical = value['canonicalName'];
    if (id is! String || canonical is! String || canonical.isEmpty) return null;
    return _StoredLocalItem(
      item: GroceryItem(
        id: id,
        display: value['display'] as String? ?? canonical,
        canonicalName: canonical,
        aisle: value['aisle'] as String? ?? 'other',
        done: value['done'] as bool? ?? false,
        quantityLabel: value['quantityLabel'] as String? ?? '',
        sourceTitles:
            (value['sourceTitles'] as List?)?.whereType<String>().toList() ??
                const [],
      ),
      raw: (value['raw'] as List?)?.whereType<String>().toList() ?? const [],
    );
  }
}

/// Browser-persisted grocery list used when a visitor has not set up a shared
/// household yet, following the exact aisle-order and merge rules of [GroceryService].
class LocalGroceryNotifier extends StateNotifier<List<GroceryItem>> {
  LocalGroceryNotifier() : super(const []) {
    _entries = _loadInitial();
    state = _sortedItems();
  }

  static const String _storageKey = 'daisys_kitchen_local_groceries_v1';
  List<_StoredLocalItem> _entries = [];

  static List<_StoredLocalItem> _loadInitial() {
    final raw = WebHelpers.readLocal(_storageKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .map(_StoredLocalItem.fromJson)
          .whereType<_StoredLocalItem>()
          .toList();
    } catch (_) {
      return [];
    }
  }

  List<GroceryItem> _sortedItems() {
    final list = _entries.map((e) => e.item).toList()
      ..sort((a, b) {
        if (a.done != b.done) return a.done ? 1 : -1;
        final byAisle = IngredientParser.aisleOrder
            .indexOf(a.aisle)
            .compareTo(IngredientParser.aisleOrder.indexOf(b.aisle));
        return byAisle != 0 ? byAisle : a.display.compareTo(b.display);
      });
    return list;
  }

  void _commit() {
    state = _sortedItems();
    if (_entries.isEmpty) {
      WebHelpers.writeLocal(_storageKey, null);
    } else {
      WebHelpers.writeLocal(
        _storageKey,
        jsonEncode(_entries.map((e) => e.toJson()).toList()),
      );
    }
  }

  int addRecipe(Recipe recipe) {
    final byCanonical = {
      for (var i = 0; i < _entries.length; i++)
        _entries[i].item.canonicalName: i,
    };

    final inputs = recipe.ingredients.map((i) => IngredientInput(
          name: i.name,
          amount: [i.amount, i.unit]
              .where((p) => (p ?? '').trim().isNotEmpty)
              .join(' '),
          sourceTitle: recipe.title,
        ));

    var added = 0;
    for (final combinedItem in IngredientParser.combine(inputs)) {
      final idx = byCanonical[combinedItem.canonicalName];
      if (idx == null) {
        final newEntry = _StoredLocalItem(
          item: GroceryItem(
            id: '${DateTime.now().microsecondsSinceEpoch}_$added',
            display: combinedItem.display,
            canonicalName: combinedItem.canonicalName,
            aisle: combinedItem.aisle,
            done: false,
            quantityLabel: combinedItem.quantityLabel,
            sourceTitles: combinedItem.sourceTitles,
          ),
          raw: combinedItem.raw,
        );
        _entries.add(newEntry);
        byCanonical[combinedItem.canonicalName] = _entries.length - 1;
        added++;
        continue;
      }

      final prev = _entries[idx];
      final merged = IngredientParser.combine([
        ...prev.raw.map(
            (r) => IngredientInput(name: combinedItem.canonicalName, amount: r)),
        ...combinedItem.raw.map(
            (r) => IngredientInput(name: combinedItem.canonicalName, amount: r)),
      ]);
      final result = merged.isEmpty ? combinedItem : merged.first;
      final titles = <String>{
        ...prev.item.sourceTitles,
        ...combinedItem.sourceTitles,
      }.toList();

      _entries[idx] = _StoredLocalItem(
        item: GroceryItem(
          id: prev.item.id,
          display: prev.item.display,
          canonicalName: prev.item.canonicalName,
          aisle: prev.item.aisle,
          done: false,
          quantityLabel: result.quantityLabel,
          sourceTitles: titles,
        ),
        raw: [...prev.raw, ...combinedItem.raw],
      );
    }

    _commit();
    return added;
  }

  bool addManual(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    final parsed = IngredientParser.parseAmount(trimmed);
    final name = parsed.hasQuantity ? (parsed.leftover ?? trimmed) : trimmed;
    final canonical = IngredientParser.canonicalName(name);
    if (canonical.isEmpty) return false;

    _entries.add(_StoredLocalItem(
      item: GroceryItem(
        id: '${DateTime.now().microsecondsSinceEpoch}',
        display: name.trim(),
        canonicalName: canonical,
        aisle: IngredientParser.aisleFor(canonical),
        done: false,
        quantityLabel: parsed.hasQuantity
            ? IngredientParser.formatTerm(parsed.quantity!, parsed.unit)
            : '',
      ),
      raw: [trimmed],
    ));
    _commit();
    return true;
  }

  void setDone(String id, bool done) {
    _entries = [
      for (final e in _entries)
        if (e.item.id == id)
          _StoredLocalItem(
            item: GroceryItem(
              id: e.item.id,
              display: e.item.display,
              canonicalName: e.item.canonicalName,
              aisle: e.item.aisle,
              done: done,
              quantityLabel: e.item.quantityLabel,
              sourceTitles: e.item.sourceTitles,
            ),
            raw: e.raw,
          )
        else
          e,
    ];
    _commit();
  }

  void remove(String id) {
    _entries = _entries.where((e) => e.item.id != id).toList();
    _commit();
  }

  int clearDone() {
    final before = _entries.length;
    _entries = _entries.where((e) => !e.item.done).toList();
    final removed = before - _entries.length;
    if (removed > 0) _commit();
    return removed;
  }
}

final localGroceryProvider =
    StateNotifierProvider<LocalGroceryNotifier, List<GroceryItem>>(
  (ref) => LocalGroceryNotifier(),
);
