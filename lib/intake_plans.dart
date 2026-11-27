import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'language.dart';
import 'models.dart';
import 'motion.dart';
import 'nutrition.dart';
import 'state.dart';
import 'style.dart';

class IntakePlansPage extends ConsumerStatefulWidget {
  const IntakePlansPage({super.key, this.showAppBar = true});
  final bool showAppBar;

  @override
  ConsumerState<IntakePlansPage> createState() => _IntakePlansPageState();
}

class _IntakePlansPageState extends ConsumerState<IntakePlansPage> {
  final _name = TextEditingController();
  final _manualCalories = TextEditingController();
  bool _busy = false;
  bool _creating = false;
  String? _selectedId;
  bool _weekly = false;
  int _selectedDay = 0;
  List<_DayDraft> _days = [_DayDraft.fromTarget(IntakeTarget())];
  String? _error;
  (String, int, int)? _dragAnchor;

  @override
  void dispose() {
    _name.dispose();
    _manualCalories.dispose();
    super.dispose();
  }

  _DayDraft get _currentDay => _weekly ? _days[_selectedDay] : _days.first;

  void _syncSelection(IntakePlans collection) {
    if (_creating) return;
    final hasSelected = _selectedId != null &&
        collection.plans.any((plan) => plan.id == _selectedId);
    if (hasSelected) return;
    _loadPlan(collection.active, notifyState: false);
  }

  void _loadPlan(SavedIntakePlan plan, {bool notifyState = true}) {
    void apply() {
      _creating = false;
      _selectedId = plan.id;
      _name.text = plan.name;
      _weekly = plan.isWeekly;
      _selectedDay = 0;
      _days = [for (final target in plan.targets) _DayDraft.fromTarget(target)];
      _syncCaloriesController();
      _error = null;
    }
    if (notifyState) {
      setState(apply);
    } else {
      apply();
    }
  }

  void _startNew(Journal journal) {
    final defaults = journal.availableIntakePlans.active.targetOn(
      DateTime.now().weekday,
    );
    setState(() {
      _creating = true;
      _selectedId = null;
      _name.text = '';
      _weekly = false;
      _selectedDay = 0;
      _days = [_DayDraft.fromTarget(defaults)];
      _syncCaloriesController();
      _error = null;
    });
  }

  void _syncCaloriesController() {
    final kcal = _currentDay.calories;
    _manualCalories.text = kcal == null ? '' : amount(kcal);
  }

  void _switchCycle(bool weekly) {
    if (_weekly == weekly) return;
    setState(() {
      _weekly = weekly;
      _selectedDay = 0;
      if (weekly && _days.length == 1) {
        final base = _days.first;
        _days = [for (var i = 0; i < 7; i++) base.copy()];
      } else if (!weekly && _days.length > 1) {
        _days = [_days.first.copy()];
      }
      _syncCaloriesController();
      _error = null;
    });
  }

  void _selectDay(int index) {
    if (_selectedDay == index) return;
    setState(() {
      _selectedDay = index;
      _syncCaloriesController();
      _error = null;
    });
  }

  void _setAutoCalories(bool auto, double automaticCalories) {
    setState(() {
      final day = _currentDay;
      day.autoCalories = auto;
      if (!auto && day.calories == null) {
        day.calories = automaticCalories.roundToDouble();
      }
      _syncCaloriesController();
      _error = null;
    });
  }

  void _copyDayToAll() {
    setState(() {
      final source = _currentDay;
      _days = [for (var i = 0; i < 7; i++) source.copy()];
      _error = null;
    });
    notify(context, '已应用到周一至周日');
  }

  void _startMacroDrag(String key) {
    final others = _otherMacroKeys(key);
    _dragAnchor = (key, _currentDay.get(others.$1), _currentDay.get(others.$2));
  }

  void _endMacroDrag() {
    _dragAnchor = null;
  }

  void _adjustMacro(String key, double rawValue) {
    final target = rawValue.round().clamp(0, 100);
    if (target == _currentDay.get(key)) return;
    final anchor = _dragAnchor != null && _dragAnchor!.$1 == key
        ? (_dragAnchor!.$2, _dragAnchor!.$3)
        : null;
    setState(() {
      _currentDay.setMacro(key, target, anchor: anchor);
      _error = null;
    });
  }

  Future<void> _update(IntakePlans Function(IntakePlans) update) async {
    await ref.read(storeProvider).updateIntakePlans(update);
    if (mounted) ref.invalidate(journalProvider);
  }

  Future<void> _activate(SavedIntakePlan plan) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _update((plans) => plans.activate(plan.id));
      if (mounted) {
        _loadPlan(plan);
        notify(context, '已启用「${plan.name}」');
      }
    } catch (_) {
      if (mounted) notify(context, '无法启用方案');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(SavedIntakePlan plan, IntakePlans collection) async {
    if (_busy || collection.plans.length <= 1) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const AppText('删除方案'),
        content: AppText('确定删除「${plan.name}」？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const AppText('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: rose),
            onPressed: () => Navigator.pop(context, true),
            child: const AppText('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      late IntakePlans updated;
      await _update((plans) {
        updated = plans.remove(plan.id);
        return updated;
      });
      if (mounted) {
        if (_selectedId == plan.id) {
          _loadPlan(updated.active);
        }
        notify(context, '方案已删除');
      }
    } on FormatException catch (error) {
      if (mounted) notify(context, error.message);
    } catch (_) {
      if (mounted) notify(context, '删除失败');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save(Journal journal) async {
    if (_busy) return;
    try {
      final name = requiredText(_name.text, '方案名称', max: 60);
      final targets = _weekly
          ? [
              for (var i = 0; i < 7; i++)
                _days[i].toTarget(dayLabel: _weekday(i)),
            ]
          : [_days.first.toTarget()];
      final id = _creating ? newId() : (_selectedId ?? newId());
      final plan = SavedIntakePlan(id: id, name: name, targets: targets);
      final wasCreating = _creating;
      setState(() {
        _busy = true;
        _error = null;
      });
      await _update((plans) {
        final saved = plans.save(plan);
        return wasCreating ? saved.activate(plan.id) : saved;
      });
      if (mounted) {
        _loadPlan(plan);
        notify(context, wasCreating ? '方案已创建并启用' : '方案已保存');
      }
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = '无法保存方案');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(journalProvider);
    final journal = state.valueOrNull;
    final collection = journal?.availableIntakePlans;
    if (collection != null) _syncSelection(collection);

    final body = journal == null || collection == null
        ? Center(
            child: state.hasError
                ? TextButton(
                    onPressed: () => ref.invalidate(journalProvider),
                    child: const AppText('重新加载'),
                  )
                : const CircularProgressIndicator(),
          )
        : _buildBody(context, journal, collection);

    if (!widget.showAppBar) return body;
    return AppPage(title: '摄入方案', child: body);
  }

  Widget _buildBody(
    BuildContext context,
    Journal journal,
    IntakePlans collection,
  ) {
    final autoKcal = journal.automaticCalories;
    final current = _currentDay;
    final effectiveKcal = current.autoCalories
        ? autoKcal
        : (current.calories ?? autoKcal);
    final preview = IntakeTarget(
      calories: effectiveKcal.clamp(1200, 10000).toDouble(),
      carbs: current.carbs.toDouble(),
      protein: current.protein.toDouble(),
      fat: current.fat.toDouble(),
    ).resolve(autoKcal);
    final small = Theme.of(context).textTheme.bodySmall;

    return ContentColumn(
      children: [
        // Plan list card
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: AppText(
                      '摄入方案',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _busy ? null : () => _startNew(journal),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 38),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const AppText('新建方案'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < collection.plans.length; i++)
                _planRow(
                  context,
                  collection.plans[i],
                  collection,
                  canDelete: collection.plans.length > 1,
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        // Inline editor card
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_creating) ...[
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: const AppText(
                        '新建方案',
                        style: TextStyle(
                          color: accent,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => _loadPlan(collection.active),
                      child: const AppText('取消'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
              AppText('方案名称', style: small),
              const SizedBox(height: 8),
              TextField(
                controller: _name,
                enabled: !_busy,
                decoration: InputDecoration(
                  fillColor: canvas,
                  hintText: context.tr('例如：高蛋白减脂方案'),
                  hintStyle: const TextStyle(color: muted),
                ),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
              ),
              const SizedBox(height: 16),
              AppText('执行周期', style: small),
              const SizedBox(height: 8),
              PillTabs(
                labels: const ['每日相同', '周一到周日分别设置'],
                selected: _weekly ? 1 : 0,
                expand: true,
                background: canvas,
                indicator: raised,
                onChanged: _busy ? null : (index) => _switchCycle(index == 1),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: _weekly
                    ? Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                for (var day = 0; day < 7; day++)
                                  Expanded(
                                    child: Padding(
                                      padding: EdgeInsets.only(
                                        right: day < 6 ? 5 : 0,
                                      ),
                                      child: Pressable(
                                        scale: 0.94,
                                        onTap: _busy
                                            ? null
                                            : () => _selectDay(day),
                                        child: AnimatedContainer(
                                          duration: const Duration(
                                            milliseconds: 220,
                                          ),
                                          height: 36,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: _selectedDay == day
                                                ? accent
                                                : canvas,
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                          ),
                                          child: AppText(
                                            _weekday(day),
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: _selectedDay == day
                                                  ? FontWeight.w800
                                                  : FontWeight.w500,
                                              color: _selectedDay == day
                                                  ? onAccent
                                                  : muted,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                onPressed: _busy ? null : _copyDayToAll,
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                ),
                                icon: const Icon(
                                  Icons.copy_all_rounded,
                                  size: 16,
                                ),
                                label: const AppText('应用到全周'),
                              ),
                            ),
                          ],
                        ),
                      )
                    : const SizedBox(width: double.infinity),
              ),
              const SizedBox(height: 16),
              Divider(color: Colors.white.withValues(alpha: 0.06), height: 1),
              const SizedBox(height: 16),
              // Calorie mode chips
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _modeChip(
                    label: '${context.tr('自动估算热量')} (${autoKcal.round()} kcal)',
                    selected: current.autoCalories,
                    onTap: _busy
                        ? null
                        : () => _setAutoCalories(true, autoKcal),
                  ),
                  _modeChip(
                    label: context.tr('手动填写热量'),
                    selected: !current.autoCalories,
                    onTap: _busy
                        ? null
                        : () => _setAutoCalories(false, autoKcal),
                  ),
                ],
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: current.autoCalories
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: TextField(
                          controller: _manualCalories,
                          enabled: !_busy,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            fillColor: canvas,
                            hintText: '1200 – 10000',
                            suffixText: 'kcal',
                            prefixIcon: const Icon(
                              Icons.local_fire_department_rounded,
                              size: 18,
                              color: amber,
                            ),
                          ),
                          onChanged: (text) => setState(() {
                            current.calories = double.tryParse(text.trim());
                            _error = null;
                          }),
                        ),
                      ),
              ),
              const SizedBox(height: 18),
              Divider(color: Colors.white.withValues(alpha: 0.06), height: 1),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: AppText(
                      '三大营养素比例',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '${current.carbs + current.protein + current.fat}%',
                      style: numStyle(12, color: accent),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              RepaintBoundary(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Visual macro split bar
                    _MacroSplitBar(
                      carbs: current.carbs,
                      protein: current.protein,
                      fat: current.fat,
                    ),
                    const SizedBox(height: 12),
                    _macroSlider(
                      context,
                      label: '碳水',
                      percent: current.carbs,
                      grams: preview.carbs.round(),
                      color: carbsColor,
                      onChangeStart: _busy ? null : (_) => _startMacroDrag('carbs'),
                      onChangeEnd: _busy ? null : (_) => _endMacroDrag(),
                      onChanged: _busy
                          ? null
                          : (value) => _adjustMacro('carbs', value),
                    ),
                    _macroSlider(
                      context,
                      label: '蛋白质',
                      percent: current.protein,
                      grams: preview.protein.round(),
                      color: proteinColor,
                      onChangeStart: _busy
                          ? null
                          : (_) => _startMacroDrag('protein'),
                      onChangeEnd: _busy ? null : (_) => _endMacroDrag(),
                      onChanged: _busy
                          ? null
                          : (value) => _adjustMacro('protein', value),
                    ),
                    _macroSlider(
                      context,
                      label: '脂肪',
                      percent: current.fat,
                      grams: preview.fat.round(),
                      color: fatColor,
                      onChangeStart: _busy ? null : (_) => _startMacroDrag('fat'),
                      onChangeEnd: _busy ? null : (_) => _endMacroDrag(),
                      onChanged: _busy
                          ? null
                          : (value) => _adjustMacro('fat', value),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              // Gram conversion preview panel
              Tile(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        AppText('换算克数预览', style: small),
                        Text(
                          ' · ${preview.calories.round()} kcal',
                          style: small?.copyWith(fontFeatures: numFeatures),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        _gramBox('碳水', preview.carbs.round(), carbsColor),
                        const SizedBox(width: 8),
                        _gramBox('蛋白质', preview.protein.round(), proteinColor),
                        const SizedBox(width: 8),
                        _gramBox('脂肪', preview.fat.round(), fatColor),
                      ],
                    ),
                  ],
                ),
              ),
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: AppText(error, style: const TextStyle(color: amber)),
                ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _busy ? null : () => _save(journal),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(double.infinity, 52),
                ),
                child: const AppText('保存'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _planRow(
    BuildContext context,
    SavedIntakePlan plan,
    IntakePlans collection, {
    required bool canDelete,
  }) {
    final active = plan.id == collection.activeId;
    final selected = !_creating && plan.id == _selectedId;
    final scheduleLabel = context.tr(plan.isWeekly ? '周一到周日分别设置' : '每日相同');
    final subtitle = active
        ? '$scheduleLabel · ${context.tr('当前使用')}'
        : scheduleLabel;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Pressable(
        scale: 0.985,
        onTap: _busy ? null : () => _loadPlan(plan),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          decoration: BoxDecoration(
            color: active
                ? accent.withValues(alpha: 0.12)
                : raised,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected
                  ? accent.withValues(alpha: 0.55)
                  : active
                  ? accent.withValues(alpha: 0.25)
                  : Colors.transparent,
              width: 1.2,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (active) ...[
                          Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                              color: accent,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 7),
                        ],
                        Flexible(
                          child: Text(
                            plan.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: active ? accent.withValues(alpha: 0.85) : muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (active)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: const AppText(
                    '已启用',
                    style: TextStyle(
                      color: accent,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                )
              else
                OutlinedButton(
                  onPressed: _busy ? null : () => _activate(plan),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    backgroundColor: panel,
                  ),
                  child: const AppText('启用', style: TextStyle(fontSize: 12)),
                ),
              if (canDelete)
                IconButton(
                  tooltip: context.tr('删除'),
                  onPressed: _busy ? null : () => _delete(plan, collection),
                  icon: const Icon(
                    Icons.delete_rounded,
                    size: 19,
                    color: rose,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _modeChip({
    required String label,
    required bool selected,
    required VoidCallback? onTap,
  }) => Pressable(
    scale: 0.96,
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: selected ? accent.withValues(alpha: 0.15) : raised,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(
          color: selected ? accent.withValues(alpha: 0.5) : Colors.transparent,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontFeatures: numFeatures,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? accent : muted,
        ),
      ),
    ),
  );

  Widget _macroSlider(
    BuildContext context, {
    required String label,
    required int percent,
    required int grams,
    required Color color,
    required ValueChanged<double>? onChanged,
    ValueChanged<double>? onChangeStart,
    ValueChanged<double>? onChangeEnd,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Column(
      children: [
        Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: AppText(
                label,
                style: const TextStyle(color: ink, fontWeight: FontWeight.w500),
              ),
            ),
            Text(
              '$percent% · ${grams}g',
              style: numStyle(13, color: ink, weight: FontWeight.w600),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: color,
            thumbColor: color,
            overlayColor: color.withValues(alpha: 0.16),
            inactiveTrackColor: raised,
            trackHeight: 7,
            trackShape: const RoundedRectSliderTrackShape(),
            thumbShape: const RoundSliderThumbShape(
              enabledThumbRadius: 10,
              elevation: 0,
              pressedElevation: 0,
            ),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
            showValueIndicator: ShowValueIndicator.never,
          ),
          child: Slider(
            value: percent.toDouble().clamp(0, 100),
            min: 0,
            max: 100,
            onChangeStart: onChangeStart,
            onChanged: onChanged,
            onChangeEnd: onChangeEnd,
          ),
        ),
      ],
    ),
  );

  Widget _gramBox(String label, int grams, Color color) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: BoxDecoration(
        color: canvas,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.18)),
      ),
      child: Column(
        children: [
          AppText(
            label,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('$grams', style: numStyle(18)),
              const SizedBox(width: 3),
              Text('g', style: numStyle(12, color: muted, weight: FontWeight.w500)),
            ],
          ),
        ],
      ),
    ),
  );
}

class _MacroSplitBar extends StatelessWidget {
  const _MacroSplitBar({
    required this.carbs,
    required this.protein,
    required this.fat,
  });
  final int carbs;
  final int protein;
  final int fat;

  @override
  Widget build(BuildContext context) {
    final total = (carbs + protein + fat).clamp(1, 300);
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: SizedBox(
        height: 8,
        child: Row(
          children: [
            if (carbs > 0) Expanded(flex: carbs, child: Container(color: carbsColor)),
            if (protein > 0) Expanded(flex: protein, child: Container(color: proteinColor)),
            if (fat > 0) Expanded(flex: fat, child: Container(color: fatColor)),
            if (carbs + protein + fat < total)
              Expanded(
                flex: total - (carbs + protein + fat),
                child: Container(color: raised),
              ),
          ],
        ),
      ),
    );
  }
}

(String, String) _otherMacroKeys(String key) => switch (key) {
  'carbs' => ('protein', 'fat'),
  'protein' => ('carbs', 'fat'),
  _ => ('carbs', 'protein'),
};

class _DayDraft {
  _DayDraft({
    required this.autoCalories,
    this.calories,
    required this.carbs,
    required this.protein,
    required this.fat,
  });

  factory _DayDraft.fromTarget(IntakeTarget target) {
    final c = target.carbs.round().clamp(0, 100);
    final p = target.protein.round().clamp(0, 100 - c);
    final f = (100 - c - p).clamp(0, 100);
    return _DayDraft(
      autoCalories: target.calories == null,
      calories: target.calories,
      carbs: c,
      protein: p,
      fat: f,
    );
  }

  bool autoCalories;
  double? calories;
  int carbs;
  int protein;
  int fat;

  _DayDraft copy() => _DayDraft(
    autoCalories: autoCalories,
    calories: calories,
    carbs: carbs,
    protein: protein,
    fat: fat,
  );

  /// Updates one macro percentage while smoothly rebalancing the other two so
  /// all three always sum to 100%.
  void setMacro(String key, int value, {(int, int)? anchor}) {
    final remaining = 100 - value;
    final keys = _otherMacroKeys(key);
    final a = anchor?.$1 ?? get(keys.$1);
    final b = anchor?.$2 ?? get(keys.$2);
    final sum = a + b;
    final nextA = sum == 0
        ? remaining ~/ 2
        : (remaining * a / sum).round().clamp(0, remaining);
    final nextB = remaining - nextA;
    _set(key, value);
    _set(keys.$1, nextA);
    _set(keys.$2, nextB);
  }

  int get(String key) => switch (key) {
    'carbs' => carbs,
    'protein' => protein,
    _ => fat,
  };

  void _set(String key, int value) {
    switch (key) {
      case 'carbs':
        carbs = value;
      case 'protein':
        protein = value;
      default:
        fat = value;
    }
  }

  IntakeTarget toTarget({String? dayLabel}) {
    try {
      final kcal = autoCalories
          ? null
          : number(calories ?? '', '热量', min: 1200, max: 10000);
      return IntakeTarget(
        calories: kcal,
        carbs: carbs.toDouble(),
        protein: protein.toDouble(),
        fat: fat.toDouble(),
      );
    } on FormatException catch (error) {
      throw FormatException(
        dayLabel == null ? error.message : '$dayLabel · ${error.message}',
      );
    }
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
              AppText('碳水 ${target.carbs.round()} g', style: const TextStyle(color: carbsColor)),
              AppText('蛋白质 ${target.protein.round()} g', style: const TextStyle(color: proteinColor)),
              AppText('脂肪 ${target.fat.round()} g', style: const TextStyle(color: fatColor)),
            ],
          )
        else if (feedback case final message?)
          AppText(message, style: const TextStyle(color: muted)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => AppPage(
    title: widget.initial == null ? '新建方案' : '编辑方案',
    child: ContentColumn(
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
                          if (weekly != null) {
                            setState(() {
                              _weekly = weekly;
                              _error = null;
                            });
                          }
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
