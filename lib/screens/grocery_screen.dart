import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/firebase_providers.dart';
import '../providers/meal_plan_provider.dart';
import '../services/grocery_service.dart';
import '../services/household_service.dart';
import '../theme/app_theme.dart';
import '../utils/grocery_action_helper.dart';
import '../utils/snackbar_helper.dart';

/// The grocery list, grouped by store section.
///
/// Syncs through the user's household when they belong to one, and works locally
/// in the browser otherwise — with one-tap upgrade to a synced kitchen list.
class GroceryScreen extends ConsumerStatefulWidget {
  const GroceryScreen({super.key});

  @override
  ConsumerState<GroceryScreen> createState() => _GroceryScreenState();
}

class _GroceryScreenState extends ConsumerState<GroceryScreen> {
  final _addController = TextEditingController();
  bool _creatingKitchen = false;

  @override
  void dispose() {
    _addController.dispose();
    super.dispose();
  }

  Future<void> _createPersonalKitchen() async {
    if (_creatingKitchen) return;
    final user = ref.read(currentUserProvider).valueOrNull;
    if (user == null) return;

    setState(() => _creatingKitchen = true);
    try {
      final name =
          GroceryActionHelper.defaultKitchenName(user.displayName ?? user.email);
      final householdId = await ref.read(householdServiceProvider).create(name);
      if (!mounted) return;
      if (householdId == null) {
        SnackBarHelper.showError(context, 'Could not create your synced list.');
        return;
      }

      // Carry over anything already jotted down in this browser so nothing is lost.
      final localItems = ref.read(localGroceryProvider);
      if (localItems.isNotEmpty) {
        final service = ref.read(groceryServiceProvider);
        for (final item in localItems) {
          final line = [item.quantityLabel, item.display]
              .where((s) => s.trim().isNotEmpty)
              .join(' ');
          await service.addManual(householdId, line);
        }
        for (final item in localItems) {
          ref.read(localGroceryProvider.notifier).remove(item.id);
        }
      }

      if (!mounted) return;
      SnackBarHelper.showSuccess(
        context,
        'Created "$name" for synced groceries.',
      );
    } on HouseholdException catch (e) {
      if (!mounted) return;
      SnackBarHelper.showError(context, e.message);
    } finally {
      if (mounted) setState(() => _creatingKitchen = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final household = ref.watch(myHouseholdProvider).valueOrNull;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Groceries'),
        actions: [
          IconButton(
            icon: const Icon(Icons.cleaning_services_outlined),
            tooltip: 'Clear what is done',
            onPressed: () async {
              if (household != null) {
                final cleared = await ref
                    .read(groceryServiceProvider)
                    .clearDone(household.id);
                if (!context.mounted) return;
                SnackBarHelper.showInfo(
                  context,
                  cleared == 0
                      ? 'Nothing to clear.'
                      : 'Cleared $cleared item(s).',
                );
              } else {
                final cleared =
                    ref.read(localGroceryProvider.notifier).clearDone();
                SnackBarHelper.showInfo(
                  context,
                  cleared == 0
                      ? 'Nothing to clear.'
                      : 'Cleared $cleared item(s).',
                );
              }
            },
          ),
        ],
      ),
      body: household == null
          ? _buildLocalList()
          : _buildHouseholdList(household.id),
    );
  }

  Widget _buildHouseholdList(String householdId) {
    final itemsAsync = ref.watch(groceryItemsProvider(householdId));

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(
          children: [
            _buildAddField(onSubmit: () => _addHousehold(householdId)),
            Expanded(
              child: itemsAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, __) => const Center(
                  child:
                      Text('Could not load the list. Check your connection.'),
                ),
                data: (items) => items.isEmpty
                    ? _buildEmpty()
                    : _buildGrouped(
                        items: items,
                        onToggle: (item, done) => ref
                            .read(groceryServiceProvider)
                            .setDone(householdId, item, done),
                        onRemove: (item) async {
                          await ref
                              .read(groceryServiceProvider)
                              .remove(householdId, item);
                          if (mounted) {
                            SnackBarHelper.showInfo(
                                context, 'Removed ${item.display}.');
                          }
                        },
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLocalList() {
    final items = ref.watch(localGroceryProvider);
    final isSignedIn = ref.watch(isSignedInProvider);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Card(
                color: colors.surfaceContainerLow,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.devices_outlined,
                              size: 20, color: colors.primary),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              isSignedIn
                                  ? 'Saved in this browser. Start a synced kitchen list to access across devices or share with a household.'
                                  : 'Saved in this browser. Sign in on the home screen if you want to sync across devices or share with a household.',
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                      if (isSignedIn) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: _creatingKitchen
                                  ? null
                                  : _createPersonalKitchen,
                              icon: _creatingKitchen
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2),
                                    )
                                  : const Icon(Icons.cloud_done_outlined,
                                      size: 18),
                              label: const Text('Start synced list'),
                            ),
                            TextButton(
                              onPressed: () => context.push('/household'),
                              child: const Text('Join with invite code'),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            _buildAddField(onSubmit: _addLocal),
            Expanded(
              child: items.isEmpty
                  ? _buildEmpty()
                  : _buildGrouped(
                      items: items,
                      onToggle: (item, done) => ref
                          .read(localGroceryProvider.notifier)
                          .setDone(item.id, done),
                      onRemove: (item) {
                        ref.read(localGroceryProvider.notifier).remove(item.id);
                        SnackBarHelper.showInfo(
                            context, 'Removed ${item.display}.');
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAddField({required VoidCallback onSubmit}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: TextField(
        controller: _addController,
        decoration: InputDecoration(
          labelText: 'Add something',
          hintText: '2 lemons',
          suffixIcon: IconButton(
            icon: const Icon(Icons.add),
            onPressed: onSubmit,
          ),
        ),
        onSubmitted: (_) => onSubmit(),
      ),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          'Nothing on the list yet.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: context.colors.onSurfaceVariant,
              ),
        ),
      ),
    );
  }

  Widget _buildGrouped({
    required List<GroceryItem> items,
    required void Function(GroceryItem item, bool done) onToggle,
    required void Function(GroceryItem item) onRemove,
  }) {
    final rows = <Widget>[];
    String? currentAisle;
    var doneHeaderShown = false;

    for (final item in items) {
      if (item.done && !doneHeaderShown) {
        rows.add(_heading('In the basket'));
        doneHeaderShown = true;
        currentAisle = null;
      }
      if (!item.done && item.aisle != currentAisle) {
        currentAisle = item.aisle;
        rows.add(_heading(_aisleLabel(item.aisle)));
      }
      rows.add(_buildRow(item: item, onToggle: onToggle, onRemove: onRemove));
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: rows,
    );
  }

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(
          text.toUpperCase(),
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: context.colors.onSurfaceVariant,
                letterSpacing: 1.2,
              ),
        ),
      );

  Widget _buildRow({
    required GroceryItem item,
    required void Function(GroceryItem item, bool done) onToggle,
    required void Function(GroceryItem item) onRemove,
  }) {
    return Dismissible(
      key: ValueKey(item.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: Theme.of(context).colorScheme.errorContainer,
        child: const Icon(Icons.delete_outline),
      ),
      onDismissed: (_) => onRemove(item),
      child: CheckboxListTile(
        value: item.done,
        onChanged: (value) => onToggle(item, value ?? false),
        title: Text(
          item.display,
          style: item.done
              ? TextStyle(
                  decoration: TextDecoration.lineThrough,
                  color: context.colors.onSurfaceVariant,
                )
              : null,
        ),
        subtitle: _buildSubtitle(item),
        controlAffinity: ListTileControlAffinity.leading,
      ),
    );
  }

  Widget? _buildSubtitle(GroceryItem item) {
    final parts = [
      if (item.quantityLabel.isNotEmpty) item.quantityLabel,
      if (item.sourceTitles.isNotEmpty) 'for ${item.sourceTitles.join(', ')}',
    ];
    return parts.isEmpty ? null : Text(parts.join(' · '));
  }

  String _aisleLabel(String aisle) => switch (aisle) {
        'produce' => 'Produce',
        'bakery' => 'Bakery',
        'meat' => 'Meat',
        'seafood' => 'Seafood',
        'dairy' => 'Dairy and eggs',
        'frozen' => 'Frozen',
        'pantry' => 'Pantry',
        'spices' => 'Herbs and spices',
        'drinks' => 'Drinks',
        'household' => 'Household',
        _ => 'Anything else',
      };

  Future<void> _addHousehold(String householdId) async {
    final text = _addController.text.trim();
    if (text.isEmpty) return;
    final ok =
        await ref.read(groceryServiceProvider).addManual(householdId, text);
    if (!mounted) return;
    if (ok) {
      _addController.clear();
    } else {
      SnackBarHelper.showError(context, 'Could not add that.');
    }
  }

  void _addLocal() {
    final text = _addController.text.trim();
    if (text.isEmpty) return;
    final ok = ref.read(localGroceryProvider.notifier).addManual(text);
    if (ok) {
      _addController.clear();
    } else {
      SnackBarHelper.showError(context, 'Could not add that.');
    }
  }
}
