import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ai.dart';
import 'config_form.dart';
import 'language.dart';
import 'models.dart';
import 'motion.dart';
import 'nutrition.dart';
import 'packs.dart';
import 'state.dart';
import 'style.dart';

Future<void> openOnboarding(BuildContext context) => Navigator.of(
  context,
).push<void>(MaterialPageRoute(builder: (_) => const _Onboarding()));

class BodyProfilePage extends ConsumerWidget {
  const BodyProfilePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final journal = ref.watch(journalProvider);
    final data = journal.valueOrNull;
    if (data == null) {
      return Center(
        child: journal.hasError
            ? TextButton(
                onPressed: () => ref.invalidate(journalProvider),
                child: const AppText('重新加载'),
              )
            : const CircularProgressIndicator(),
      );
    }
    final profile = data.nutrition;
    return ContentColumn(
      children: [
        if (profile != null) ...[
          Surface(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0.0, 0.55],
              colors: [
                Color.alphaBlend(accent.withValues(alpha: 0.06), panel),
                panel,
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.local_fire_department_rounded,
                      size: 16,
                      color: muted.withValues(alpha: 0.85),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: AppText(
                        '代谢估算',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 15),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.22),
                        ),
                      ),
                      child: AppText(
                        profile.goal.label,
                        style: const TextStyle(
                          color: accent,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _metric(
                      context,
                      '基础代谢',
                      profile.restingCalories,
                      ink.withValues(alpha: 0.85),
                    ),
                    const SizedBox(width: 8),
                    _metric(
                      context,
                      '日常消耗',
                      profile.maintenanceCalories,
                      ink,
                    ),
                    const SizedBox(width: 8),
                    _metric(
                      context,
                      '建议摄入',
                      profile.baseCalories,
                      accent,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
        Surface(
          child: NutritionForm(
            key: ValueKey(jsonEncode(data.nutrition?.toJson())),
            initial: data.nutrition,
          ),
        ),
      ],
    );
  }

  Widget _metric(
    BuildContext context,
    String label,
    double kcal,
    Color color,
  ) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 10),
      decoration: BoxDecoration(
        color: raised,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.04)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppText(label, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 5),
          CountUp(kcal, style: numStyle(17, color: color)),
          Text(
            'kcal',
            style: numStyle(10.5, color: muted, weight: FontWeight.w500),
          ),
        ],
      ),
    ),
  );
}

class _Onboarding extends ConsumerStatefulWidget {
  const _Onboarding();

  @override
  ConsumerState<_Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends ConsumerState<_Onboarding> {
  static const _steps = ['连接模型', '选择数据包', '身体资料'];
  final _selectedPacks = {
    for (final category in PackCategory.values)
      category: dataPacks.firstWhere((pack) => pack.category == category).id,
  };
  int _step = 0;
  int _direction = 1;
  String? _installing;
  String? _error;

  void _goTo(int next) => setState(() {
    _direction = next >= _step ? 1 : -1;
    _step = next;
    _error = null;
  });

  Future<void> _finish() async {
    try {
      await ref.read(storeProvider).setSetting('onboardingComplete', '1');
      if (!mounted) return;
      ref.invalidate(onboardingProvider);
      Navigator.of(context).pop();
    } catch (_) {
      if (mounted) setState(() => _error = '无法保存引导进度');
    }
  }

  Future<void> _installPacks() async {
    final store = ref.read(storeProvider);
    final dio = ref.read(dioProvider);
    setState(() {
      _installing = '检查已安装的数据包…';
      _error = null;
    });
    try {
      final installed = await store.installedPacks();
      for (final pack in dataPacks.where(
        (pack) =>
            _selectedPacks[pack.category] == pack.id &&
            !installed.contains(pack.id),
      )) {
        if (!mounted) return;
        setState(() => _installing = '正在下载 ${pack.name}…');
        await store.replacePack(pack.id, await downloadPack(dio, pack));
        if (mounted) ref.invalidate(packsProvider);
      }
      if (mounted) _goTo(2);
    } catch (error) {
      if (mounted) setState(() => _error = apiError(error));
    } finally {
      if (mounted) setState(() => _installing = null);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _installing == null,
    child: Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 16, 6),
                child: Row(
                  children: [
                    if (_step > 0) ...[
                      CircleButton(
                        icon: Icons.arrow_back_rounded,
                        tooltip: '上一步',
                        onPressed: _installing == null
                            ? () => _goTo(_step - 1)
                            : null,
                      ),
                      const SizedBox(width: 12),
                    ] else
                      const SizedBox(width: 4),
                    Expanded(
                      child: AppText(
                        '开始使用 Chatalorie',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    Text(
                      '${_step + 1}/${_steps.length}',
                      style: numStyle(13, color: accent),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: MacroBar(
                  value: (_step + 1) / _steps.length,
                  color: accent,
                  height: 6,
                ),
              ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 340),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween(
                        begin: Offset(0.08 * _direction, 0),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                  child: ContentColumn(
                    key: ValueKey(_step),
                    children: [
                      AppText(
                        _steps[_step],
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 14),
                      if (_step == 0) ...[
                        Surface(
                          child: ConfigForm(
                            existing: ref.watch(configProvider).valueOrNull,
                            onConnect: () => _goTo(1),
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextButton(
                          onPressed: () => _goTo(1),
                          child: const AppText('稍后连接'),
                        ),
                      ],
                      if (_step == 1) ...[
                        for (final category in PackCategory.values)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Surface(
                              child: FloatingField(
                                child: DropdownButtonFormField<String>(
                                  decoration: InputDecoration(
                                    label: AppText(category.label),
                                  ),
                                  initialValue: _selectedPacks[category],
                                  isExpanded: true,
                                  items: [
                                    for (final pack in dataPacks.where(
                                      (pack) => pack.category == category,
                                    ))
                                      DropdownMenuItem(
                                        value: pack.id,
                                        child: Text(
                                          pack.name,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    const DropdownMenuItem(
                                      value: '',
                                      child: AppText('暂不安装'),
                                    ),
                                  ],
                                  onChanged: _installing == null
                                      ? (id) => setState(
                                          () =>
                                              _selectedPacks[category] = id ?? '',
                                        )
                                      : null,
                                ),
                              ),
                            ),
                          ),
                        if (_installing != null) ...[
                          LinearProgressIndicator(semanticsLabel: _installing),
                          const SizedBox(height: 6),
                          Text(_installing!),
                        ],
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: AppText(
                              _error!,
                              style: const TextStyle(color: amber),
                            ),
                          ),
                        const SizedBox(height: 10),
                        FilledButton(
                          onPressed: _installing == null ? _installPacks : null,
                          child: const AppText('继续'),
                        ),
                        const SizedBox(height: 4),
                        TextButton(
                          onPressed: _installing == null ? () => _goTo(2) : null,
                          child: const AppText('暂不下载'),
                        ),
                      ],
                      if (_step == 2) ...[
                        if (_error case final error?) InlineActionError(error),
                        Surface(
                          child: NutritionForm(
                            initial: ref
                                .watch(journalProvider)
                                .valueOrNull
                                ?.nutrition,
                            onSaved: _finish,
                          ),
                        ),
                        const SizedBox(height: 4),
                        TextButton(
                          onPressed: _finish,
                          child: const AppText('稍后设定'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
}

class NutritionForm extends ConsumerStatefulWidget {
  const NutritionForm({super.key, this.initial, this.onSaved});
  final NutritionProfile? initial;
  final VoidCallback? onSaved;

  @override
  ConsumerState<NutritionForm> createState() => _NutritionFormState();
}

class _NutritionFormState extends ConsumerState<NutritionForm> {
  late bool? _male = widget.initial?.male;
  late Activity _activity = widget.initial?.activity ?? Activity.lightlyActive;
  late FitnessGoal _goal = widget.initial?.goal ?? FitnessGoal.maintain;
  late final _age = TextEditingController(text: widget.initial?.age.toString());
  late final _kg = TextEditingController(text: widget.initial?.kg.toString());
  late final _cm = TextEditingController(text: widget.initial?.cm.toString());
  late final _bodyFat = TextEditingController(
    text: widget.initial?.bodyFat?.toString(),
  );
  late final _targetBodyFat = TextEditingController(
    text: widget.initial?.targetBodyFat?.toString(),
  );
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final controller in [_age, _kg, _cm, _bodyFat, _targetBodyFat]) {
      controller.dispose();
    }
    super.dispose();
  }

  double? _optional(TextEditingController field, String label) =>
      field.text.trim().isEmpty ? null : number(field.text, label);

  NutritionProfile _profile() {
    if (_male == null) throw const FormatException('请选择估算使用的性别');
    final age = int.tryParse(_age.text.trim());
    if (age == null) throw const FormatException('请填写整数年龄');
    return NutritionProfile(
      male: _male!,
      age: age,
      kg: number(_kg.text, '体重'),
      cm: number(_cm.text, '身高'),
      activity: _activity,
      goal: _goal,
      bodyFat: _optional(_bodyFat, '体脂'),
      targetBodyFat: _optional(_targetBodyFat, '目标体脂'),
    );
  }

  Future<void> _save() async {
    if (_busy) return;
    try {
      final profile = _profile();
      setState(() {
        _busy = true;
        _error = null;
      });
      await ref.read(storeProvider).saveNutrition(profile);
      if (!mounted) return;
      ref.invalidate(journalProvider);
      widget.onSaved?.call();
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = '无法保存摄入目标');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    String? unit,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: FloatingField(
      child: TextField(
        controller: controller,
        enabled: !_busy,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(label: AppText(label), suffixText: unit),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FloatingField(
        child: DropdownButtonFormField<bool>(
          decoration: const InputDecoration(label: AppText('性别')),
          initialValue: _male,
          items: const [
            DropdownMenuItem(value: true, child: AppText('男性')),
            DropdownMenuItem(value: false, child: AppText('女性')),
          ],
          onChanged: (value) => setState(() => _male = value),
        ),
      ),
      const SizedBox(height: 10),
      _field(_age, '年龄', unit: '岁'),
      _field(_kg, '当前体重', unit: 'kg'),
      _field(_cm, '身高', unit: 'cm'),
      FloatingField(
        child: DropdownButtonFormField<Activity>(
          decoration: const InputDecoration(label: AppText('日常活动')),
          initialValue: _activity,
          isExpanded: true,
          items: [
            for (final value in Activity.values)
              DropdownMenuItem(
                value: value,
                child: AppText(value.label, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _activity = value);
          },
        ),
      ),
      const SizedBox(height: 16),
      AppText('目标', style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final value in FitnessGoal.values)
            ChoiceChip(
              label: AppText(
                value.label,
                style: TextStyle(
                  color: _goal == value ? accent : ink,
                  fontWeight: _goal == value ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
              selected: _goal == value,
              side: BorderSide(
                color: _goal == value
                    ? accent.withValues(alpha: 0.5)
                    : Colors.transparent,
              ),
              onSelected: (_) => setState(() => _goal = value),
            ),
        ],
      ),
      const SizedBox(height: 6),
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: const AppText('体脂（选填）'),
        children: [
          _field(_bodyFat, '当前体脂', unit: '%'),
          _field(_targetBodyFat, '目标体脂', unit: '%'),
        ],
      ),
      const SizedBox(height: 12),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: AppText(_error!, style: const TextStyle(color: amber)),
        ),
      FilledButton(
        onPressed: _busy ? null : _save,
        style: FilledButton.styleFrom(
          minimumSize: const Size(double.infinity, 50),
        ),
        child: const AppText('保存资料'),
      ),
    ],
  );
}
