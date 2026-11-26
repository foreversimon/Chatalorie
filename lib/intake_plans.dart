import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models.dart';
import 'nutrition.dart';
import 'state.dart';
import 'language.dart';
import 'style.dart';

class IntakePlansPage extends ConsumerStatefulWidget {
  const IntakePlansPage({super.key, this.showAppBar = true});
  final bool showAppBar;

  @override
  ConsumerState<IntakePlansPage> createState() => _IntakePlansPageState();
}

class _IntakePlansPageState extends ConsumerState<IntakePlansPage> {
  bool _busy = false;

  Future<void> _update(IntakePlans Function(IntakePlans) update) async {
    await ref.read(storeProvider).updateIntakePlans(update);
    if (mounted) ref.invalidate(journalProvider);
  }

  Future<void> _activate(String id) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _update((plans) => plans.activate(id));
    } catch (_) {
      if (mounted) notify(context, '无法启用方案');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(Journal journal, [SavedIntakePlan? plan]) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => IntakePlanEditor(
            initial: plan,
            automaticCalories: journal.automaticCalories,
            defaults: journal.availableIntakePlans.active.targetOn(
              DateTime.now().weekday,
            ),
            onSave: (updated) => _update((plans) => plans.save(updated)),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(journalProvider);
    final journal = state.valueOrNull;
    final collection = journal?.availableIntakePlans;
    return Scaffold(
      appBar: widget.showAppBar ? AppBar(title: const AppText('摄入方案')) : null,
      body: journal == null || collection == null
          ? Center(
              child: state.hasError
                  ? TextButton(
                      onPressed: () => ref.invalidate(journalProvider),
                      child: const AppText('重新加载'),
                    )
                  : const CircularProgressIndicator(),
            )
          : ContentColumn(
              children: [
                FilledButton.icon(
                  onPressed: _busy ? null : () => _edit(journal),
                  icon: const Icon(Icons.add),
                  label: const AppText('新建方案'),
                ),
                for (final plan in collection.plans)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Surface(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            plan.name,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 6),
                          AppText(
                            '${context.tr(plan.isWeekly ? '自定义' : '每日相同')} · 日均 ${plan.averageCalories(journal.automaticCalories).round()} kcal',
                            style: const TextStyle(color: muted),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (plan.id == collection.activeId)
                                const AppText(
                                  '已启用',
                                  style: TextStyle(color: accent),
                                )
                              else
                                OutlinedButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _activate(plan.id),
                                  child: const AppText('启用'),
                                ),
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _edit(journal, plan),
                                child: const AppText('编辑'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class IntakePlanEditor extends StatefulWidget {
  const IntakePlanEditor({
    super.key,
    this.initial,
    required this.automaticCalories,
    required this.defaults,
    required this.onSave,
  });

  final SavedIntakePlan? initial;
  final double automaticCalories;
  final IntakeTarget defaults;
  final Future<void> Function(SavedIntakePlan) onSave;

  @override
  State<IntakePlanEditor> createState() => _IntakePlanEditorState();
}

class _IntakePlanEditorState extends State<IntakePlanEditor> {
  late final _name = TextEditingController(text: widget.initial?.name);
  late final _fixed = _TargetFields(
    widget.initial?.targets.first ?? widget.defaults,
  );
  late bool _weekly = widget.initial?.isWeekly ?? false;
  List<_TargetFields>? _days;
  bool _saving = false;
  String? _error;

  List<_TargetFields> get _week => _days ??= [
    if (widget.initial case final plan? when plan.isWeekly)
      for (final target in plan.targets) _TargetFields(target)
    else
      for (var day = 0; day < 7; day++) _TargetFields.copy(_fixed),
  ];

  @override
  void dispose() {
    _name.dispose();
    _fixed.dispose();
    for (final day in _days ?? const <_TargetFields>[]) {
      day.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    try {
      final name = requiredText(_name.text, '方案名称', max: 60);
      final plan = SavedIntakePlan(
        id: widget.initial?.id ?? newId(),
        name: name,
        targets: _weekly
            ? [
                for (var index = 0; index < _week.length; index++)
                  _week[index].read(_weekday(index)),
              ]
            : [_fixed.read()],
      );
      setState(() {
        _saving = true;
        _error = null;
      });
      await widget.onSave(plan);
      if (mounted) Navigator.of(context).pop();
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = '无法保存方案');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(
    TextEditingController controller,
    String label,
    String unit, {
    String? hint,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: FloatingField(
      child: TextField(
        controller: controller,
        enabled: !_saving,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          label: AppText(label),
          hintText: hint,
          suffixText: unit,
        ),
        onChanged: (_) => setState(() => _error = null),
      ),
    ),
  );

  Widget _targets(_TargetFields fields) {
    DailyNutrition? preview;
    String? feedback;
    try {
      preview = fields.read().resolve(widget.automaticCalories);
    } on FormatException catch (error) {
      feedback = error.message;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _field(
          fields.calories,
          '热量',
          'kcal',
          hint: '自动 · ${widget.automaticCalories.round()}',
        ),
        _field(fields.carbs, '碳水比例', '%'),
        _field(fields.protein, '蛋白质比例', '%'),
        _field(fields.fat, '脂肪比例', '%'),
        if (preview case final target?)
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              AppText('碳水 ${target.carbs.round()} g'),
              AppText('蛋白质 ${target.protein.round()} g'),
              AppText('脂肪 ${target.fat.round()} g'),
            ],
          )
        else if (feedback case final message?)
          AppText(message, style: const TextStyle(color: muted)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: AppText(widget.initial == null ? '新建方案' : '编辑方案')),
    body: ContentColumn(
      children: [
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FloatingField(
                child: TextField(
                  decoration: const InputDecoration(label: AppText('方案名称')),
                  controller: _name,
                  enabled: !_saving,
                ),
              ),
              const SizedBox(height: 14),
              FloatingField(
                child: DropdownButtonFormField<bool>(
                  decoration: const InputDecoration(label: AppText('方案类型')),
                  initialValue: _weekly,
                  isExpanded: true,
                  items: const [
                    DropdownMenuItem(value: false, child: AppText('每日相同')),
                    DropdownMenuItem(value: true, child: AppText('自定义')),
                  ],
                  onChanged: _saving
                      ? null
                      : (weekly) {
                          if (weekly != null)
                            setState(() {
                              _weekly = weekly;
                              _error = null;
                            });
                        },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Surface(
          child: _weekly
              ? Column(
                  children: [
                    for (var index = 0; index < _week.length; index++)
                      ExpansionTile(
                        key: ValueKey('intake-day-${index + 1}'),
                        title: AppText(_weekday(index)),
                        tilePadding: EdgeInsets.zero,
                        children: [_targets(_week[index])],
                      ),
                  ],
                )
              : _targets(_fixed),
        ),
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: AppText(error, style: const TextStyle(color: amber)),
          ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: const AppText('保存方案'),
        ),
      ],
    ),
  );
}

String _weekday(int index) => '周${'一二三四五六日'[index]}';

class _TargetFields {
  _TargetFields(IntakeTarget target)
    : calories = TextEditingController(
        text: target.calories == null ? '' : amount(target.calories!),
      ),
      carbs = TextEditingController(text: _percent(target.carbs)),
      protein = TextEditingController(text: _percent(target.protein)),
      fat = TextEditingController(text: _percent(target.fat));

  _TargetFields.copy(_TargetFields source)
    : calories = TextEditingController(text: source.calories.text),
      carbs = TextEditingController(text: source.carbs.text),
      protein = TextEditingController(text: source.protein.text),
      fat = TextEditingController(text: source.fat.text);

  final TextEditingController calories;
  final TextEditingController carbs;
  final TextEditingController protein;
  final TextEditingController fat;

  IntakeTarget read([String? day]) {
    try {
      return IntakeTarget(
        calories: calories.text.trim().isEmpty
            ? null
            : number(calories.text, '热量', min: 1200),
        carbs: number(carbs.text, '碳水比例', max: 100),
        protein: number(protein.text, '蛋白质比例', max: 100),
        fat: number(fat.text, '脂肪比例', max: 100),
      );
    } on FormatException catch (error) {
      throw FormatException(
        day == null ? error.message : '$day · ${error.message}',
      );
    }
  }

  void dispose() {
    for (final controller in [calories, carbs, protein, fat]) {
      controller.dispose();
    }
  }

  static String _percent(double n) =>
      n.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
}
