import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:recipe_keeper/models/ingredient.dart';
import 'package:recipe_keeper/models/recipe.dart';
import 'package:recipe_keeper/models/recipe_step.dart';
import 'package:recipe_keeper/theme/app_theme.dart';
import 'package:recipe_keeper/utils/recipe_scaling.dart';
import 'package:recipe_keeper/utils/web_helpers.dart';

class _StepTimerSpec {
  const _StepTimerSpec({
    required this.key,
    required this.stepIndex,
    required this.stepNumber,
    required this.initialSeconds,
    required this.label,
    required this.isAutoDetected,
  });

  final String key;
  final int stepIndex;
  final int stepNumber;
  final int initialSeconds;
  final String label;
  final bool isAutoDetected;
}

class CookingModeScreen extends StatefulWidget {
  final Recipe recipe;

  const CookingModeScreen({
    super.key,
    required this.recipe,
  });

  @override
  State<CookingModeScreen> createState() => _CookingModeScreenState();
}

class _CookingModeScreenState extends State<CookingModeScreen> {
  late final PageController _pageController;
  int _currentStep = 0;

  final Map<int, List<_StepTimerSpec>> _timersByStepIndex = {};
  final Map<String, _StepTimerSpec> _timerSpecs = {};
  final Map<String, Timer?> _activeTimers = {};
  final Map<String, int> _remainingSeconds = {};
  final Map<String, bool> _timerRunning = {};
  final Set<int> _checkedIngredients = <int>{};

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    WebHelpers.acquireWakeLock();
    _initTimers();
  }

  void _initTimers() {
    for (var i = 0; i < widget.recipe.steps.length; i++) {
      final step = widget.recipe.steps[i];
      final stepNumber = step.stepNumber > 0 ? step.stepNumber : i + 1;
      final specs = <_StepTimerSpec>[];

      if (step.timerSeconds != null && step.timerSeconds! > 0) {
        final key = '$i:0';
        specs.add(_StepTimerSpec(
          key: key,
          stepIndex: i,
          stepNumber: stepNumber,
          initialSeconds: step.timerSeconds!,
          label: (step.timerLabel != null && step.timerLabel!.trim().isNotEmpty)
              ? step.timerLabel!.trim()
              : 'Step $stepNumber timer',
          isAutoDetected: false,
        ));
      } else {
        final detected = StepTimerDetector.detect(step.description);
        for (var j = 0; j < detected.length; j++) {
          final key = '$i:$j';
          specs.add(_StepTimerSpec(
            key: key,
            stepIndex: i,
            stepNumber: stepNumber,
            initialSeconds: detected[j].seconds,
            label: detected[j].label,
            isAutoDetected: true,
          ));
        }
      }

      _timersByStepIndex[i] = specs;
      for (final spec in specs) {
        _timerSpecs[spec.key] = spec;
        _remainingSeconds[spec.key] = spec.initialSeconds;
        _timerRunning[spec.key] = false;
      }
    }
  }

  @override
  void dispose() {
    WebHelpers.releaseWakeLock();
    _pageController.dispose();
    for (final timer in _activeTimers.values) {
      timer?.cancel();
    }
    super.dispose();
  }

  void _startTimer(String key) {
    if (_timerRunning[key] == true) return;
    if ((_remainingSeconds[key] ?? 0) <= 0) {
      final spec = _timerSpecs[key];
      if (spec != null) {
        _remainingSeconds[key] = spec.initialSeconds;
      }
    }

    setState(() {
      _timerRunning[key] = true;
    });

    _activeTimers[key] = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final current = _remainingSeconds[key] ?? 0;
      if (current > 1) {
        setState(() {
          _remainingSeconds[key] = current - 1;
        });
      } else {
        timer.cancel();
        setState(() {
          _remainingSeconds[key] = 0;
          _timerRunning[key] = false;
        });
        WebHelpers.playTimerChime();
        HapticFeedback.mediumImpact();
        _showTimerCompleteDialog(key);
      }
    });
  }

  void _pauseTimer(String key) {
    _activeTimers[key]?.cancel();
    setState(() {
      _timerRunning[key] = false;
    });
  }

  void _resetTimer(String key) {
    _activeTimers[key]?.cancel();
    final spec = _timerSpecs[key];
    if (spec == null) return;
    setState(() {
      _remainingSeconds[key] = spec.initialSeconds;
      _timerRunning[key] = false;
    });
  }

  void _addMinute(String key) {
    setState(() {
      _remainingSeconds[key] = (_remainingSeconds[key] ?? 0) + 60;
    });
  }

  void _showTimerCompleteDialog(String key) {
    final spec = _timerSpecs[key];
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Timer complete'),
        content: Text(
          spec == null
              ? 'Your timer has finished.'
              : 'Step ${spec.stepNumber} (${spec.label}) has finished.',
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              _addMinute(key);
              _startTimer(key);
            },
            child: const Text('Add 1 min'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  void _goPrevious() {
    if (_currentStep <= 0) return;
    _pageController.previousPage(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeInOut,
    );
  }

  void _goNext() {
    if (_currentStep >= widget.recipe.steps.length - 1) return;
    _pageController.nextPage(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeInOut,
    );
  }

  void _showIngredientsSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final theme = Theme.of(context);
          final colors = theme.colorScheme;
          final notes = (widget.recipe.notes ?? '').trim();

          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.78,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: colors.outlineVariant,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Icon(Icons.shopping_basket_outlined,
                            color: colors.primary),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Ingredients (${widget.recipe.servings} serving${widget.recipe.servings == 1 ? '' : 's'})',
                            style: theme.textTheme.titleLarge,
                          ),
                        ),
                        if (_checkedIngredients.isNotEmpty)
                          TextButton(
                            onPressed: () {
                              setState(_checkedIngredients.clear);
                              setSheetState(() {});
                            },
                            child: const Text('Clear'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          ...widget.recipe.ingredients
                              .asMap()
                              .entries
                              .map((entry) {
                            final idx = entry.key;
                            final ing = entry.value;
                            final checked = _checkedIngredients.contains(idx);
                            final note = (ing.notes ?? '').trim();
                            return CheckboxListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              controlAffinity: ListTileControlAffinity.leading,
                              value: checked,
                              onChanged: (_) {
                                setState(() {
                                  if (checked) {
                                    _checkedIngredients.remove(idx);
                                  } else {
                                    _checkedIngredients.add(idx);
                                  }
                                });
                                setSheetState(() {});
                              },
                              title: Text(
                                _formatIngredientDisplay(ing),
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  decoration: checked
                                      ? TextDecoration.lineThrough
                                      : null,
                                  color: checked
                                      ? colors.onSurfaceVariant
                                      : colors.onSurface,
                                ),
                              ),
                              subtitle: note.isNotEmpty ? Text(note) : null,
                            );
                          }),
                          if (notes.isNotEmpty) ...[
                            const Divider(height: 24),
                            Text(
                              "Chef's Notes",
                              style: theme.textTheme.titleSmall,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              notes,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final steps = widget.recipe.steps;
    final runningKeys = _timerRunning.entries
        .where((e) => e.value)
        .map((e) => e.key)
        .toList();

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): _goPrevious,
        const SingleActivator(LogicalKeyboardKey.arrowRight): _goNext,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: Text(
              widget.recipe.title.isNotEmpty
                  ? widget.recipe.title
                  : 'Cooking Mode',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.shopping_basket_outlined),
                tooltip: 'Ingredients and notes',
                onPressed: _showIngredientsSheet,
              ),
              if (steps.isNotEmpty)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 4, right: 16),
                    child: Text(
                      'Step ${_currentStep + 1}/${steps.length}',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                ),
            ],
          ),
          body: steps.isEmpty
              ? Center(
                  child: Text(
                    'This recipe has no recorded steps yet.',
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                )
              : Column(
                  children: [
                    LinearProgressIndicator(
                      value: (_currentStep + 1) / steps.length,
                      minHeight: 6,
                    ),
                    if (runningKeys.isNotEmpty)
                      _buildRunningTimersStrip(runningKeys),
                    Expanded(
                      child: PageView.builder(
                        controller: _pageController,
                        onPageChanged: (index) {
                          setState(() {
                            _currentStep = index;
                          });
                        },
                        itemCount: steps.length,
                        itemBuilder: (context, index) {
                          return _buildStepPage(index, steps[index]);
                        },
                      ),
                    ),
                    _buildNavigationControls(),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildRunningTimersStrip(List<String> runningKeys) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: colors.secondaryContainer.withValues(alpha: 0.5),
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: runningKeys.map((key) {
            final spec = _timerSpecs[key]!;
            final rem = _remainingSeconds[key] ?? 0;
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ActionChip(
                avatar: const Icon(Icons.timer, size: 16),
                label: Text(
                  'Step ${spec.stepNumber}: ${_formatClock(rem)}',
                ),
                onPressed: () {
                  _pageController.animateToPage(
                    spec.stepIndex,
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeInOut,
                  );
                },
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildStepPage(int stepIndex, RecipeStep step) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final stepNumber = step.stepNumber > 0 ? step.stepNumber : stepIndex + 1;
    final timers = _timersByStepIndex[stepIndex] ?? const [];

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: colors.primaryContainer,
                    child: Text(
                      '$stepNumber',
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      step.title.isNotEmpty ? step.title : 'Step $stepNumber',
                      style: theme.textTheme.headlineSmall,
                    ),
                  ),
                ],
              ),
              if (step.description != null &&
                  step.description!.trim().isNotEmpty) ...[
                const SizedBox(height: 20),
                Text(
                  step.description!,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontSize: 19,
                    height: 1.6,
                  ),
                ),
              ],
              const SizedBox(height: 24),
              if (step.ingredientsForStep != null &&
                  step.ingredientsForStep!.isNotEmpty) ...[
                Text(
                  'Ingredients for this step',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                ...step.ingredientsForStep!.map((ingredient) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Icon(Icons.circle, size: 8, color: colors.primary),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            _formatIngredientDisplay(ingredient),
                            style: theme.textTheme.bodyLarge,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
                const SizedBox(height: 24),
              ],
              for (final spec in timers) ...[
                _buildTimerCard(spec),
                const SizedBox(height: 14),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _formatIngredientDisplay(Ingredient ingredient) {
    final primary = _formatAmountUnit(ingredient.amount, ingredient.unit);
    final secondary = ingredient.secondaryAmount != null &&
            ingredient.secondaryAmount!.trim().isNotEmpty
        ? _formatAmountUnit(
            ingredient.secondaryAmount!, ingredient.secondaryUnit)
        : '';
    final buffer = StringBuffer();
    if (primary.isNotEmpty) {
      buffer.write(primary);
    }
    if (secondary.isNotEmpty) {
      if (buffer.isNotEmpty) buffer.write(' ');
      buffer.write('($secondary)');
    }
    if (buffer.isNotEmpty) buffer.write(' ');
    buffer.write(ingredient.name);
    return buffer.toString().trim();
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

  static String _formatClock(int totalSeconds) {
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    if (hours > 0) {
      return '${hours.toString()}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  Widget _buildTimerCard(_StepTimerSpec spec) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final remaining = _remainingSeconds[spec.key] ?? spec.initialSeconds;
    final isRunning = _timerRunning[spec.key] ?? false;

    return Card(
      color: colors.secondaryContainer.withValues(alpha: 0.65),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.timer_outlined,
                    size: 24, color: colors.onSecondaryContainer),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    spec.isAutoDetected
                        ? 'Suggested timer · ${spec.label}'
                        : spec.label,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: colors.onSecondaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              _formatClock(remaining),
              style: TextStyle(
                fontSize: 48,
                fontWeight: FontWeight.bold,
                fontFamily: 'monospace',
                color: colors.onSecondaryContainer,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: isRunning
                      ? () => _pauseTimer(spec.key)
                      : () => _startTimer(spec.key),
                  icon: Icon(isRunning ? Icons.pause : Icons.play_arrow),
                  label: Text(isRunning ? 'Pause' : 'Start'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _addMinute(spec.key),
                  icon: const Icon(Icons.add),
                  label: const Text('1 min'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _resetTimer(spec.key),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Reset'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNavigationControls() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        border: Border(
          top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 780),
          child: Row(
            children: [
              if (_currentStep > 0)
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _goPrevious,
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('Previous'),
                  ),
                ),
              if (_currentStep > 0) const SizedBox(width: 16),
              if (_currentStep < widget.recipe.steps.length - 1)
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _goNext,
                    icon: const Icon(Icons.arrow_forward),
                    label: const Text('Next'),
                    iconAlignment: IconAlignment.end,
                  ),
                )
              else
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () {
                      showDialog<void>(
                        context: context,
                        builder: (dialogContext) => AlertDialog(
                          title: const Text('Recipe complete'),
                          content: const Text('Enjoy your meal.'),
                          actions: [
                            FilledButton(
                              onPressed: () {
                                Navigator.of(dialogContext).pop();
                                Navigator.of(context).pop();
                              },
                              child: const Text('Done'),
                            ),
                          ],
                        ),
                      );
                    },
                    icon: const Icon(Icons.check_circle_outline),
                    label: const Text('Complete'),
                    style: FilledButton.styleFrom(
                      backgroundColor: context.statusColors.success,
                      foregroundColor: context.statusColors.onStatus,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
