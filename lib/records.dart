import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'calorie_trend.dart';
import 'editor.dart';
import 'models.dart';
import 'motion.dart';
import 'state.dart';
import 'language.dart';
import 'style.dart';

Color entryColor(String kind) => switch (kind) {
  'meal' => rose,
  'workout' => sky,
  _ => violet,
};

IconData entryIcon(String kind) => switch (kind) {
  'meal' => Icons.rice_bowl_rounded,
  'workout' => Icons.fitness_center_rounded,
  _ => Icons.monitor_weight_rounded,
};

class RecordsPage extends ConsumerStatefulWidget {
  const RecordsPage({super.key});

  @override
  ConsumerState<RecordsPage> createState() => _RecordsPageState();
}

class _RecordsPageState extends ConsumerState<RecordsPage> {
  DateTime _date = DateTime.now();
  String? _error;

  Future<void> _edit({Entry? old, String? kind}) async {
    final type = old?.kind ?? kind ?? await chooseEntryType(context);
    if (type == null || !mounted) return;
    final entry = await editEntry(context, entry: old, kind: type, day: dayKey(_date));
    if (entry == null || !mounted) return;
    setState(() => _error = null);
    try {
      await ref.read(storeProvider).saveEntry(entry);
      if (mounted) ref.invalidate(journalProvider);
    } catch (_) {
      if (mounted) setState(() => _error = '保存失败');
    }
  }

  Future<void> _delete(Entry entry) async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const AppText('删除记录'),
      content: AppText('删除 ${entry.day} 的「${entry.title}」？'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const AppText('取消')),
        FilledButton(style: FilledButton.styleFrom(backgroundColor: rose), onPressed: () => Navigator.pop(context, true),
          child: const AppText('删除')),
      ],
    ));
    if (confirmed != true || !mounted) return;
    setState(() => _error = null);
    try {
      await ref.read(storeProvider).deleteEntry(entry.id);
      if (mounted) ref.invalidate(journalProvider);
    } catch (_) {
      if (mounted) setState(() => _error = '删除失败');
    }
  }

  @override
  Widget build(BuildContext context) => ref.watch(journalProvider).when(
    loading: () => const Center(child: CircularProgressIndicator()),
    error: (_, stackTrace) => Center(child: TextButton(onPressed: () => ref.invalidate(journalProvider),
      child: const AppText('无法读取本地记录，点击重试'))),
    data: (journal) {
      final day = dayKey(_date);
      final entries = journal.on(day);
      return ContentColumn(children: [
        _RecordCalendar(
          selected: _date,
          recorded: journal.entries.map((entry) => entry.day).toSet(),
          onSelected: (date) => setState(() {
            _date = date;
            _error = null;
          }),
        ),
        const SizedBox(height: 12),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 320),
          switchInCurve: Curves.easeOutCubic,
          transitionBuilder: (child, animation) => FadeTransition(opacity: animation, child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.03), end: Offset.zero).animate(animation), child: child)),
          layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
          child: Column(key: ValueKey(day), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Surface(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              DaySummary(journal: journal, day: day, embedded: true),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(child: FilledButton.icon(onPressed: () => _edit(kind: 'meal'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    minimumSize: const Size(0, 44),
                    textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, fontFamily: appFontFamily),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 16), label: const AppText('记饮食', maxLines: 1))),
                const SizedBox(width: 8),
                Expanded(child: OutlinedButton.icon(onPressed: () => _edit(kind: 'workout'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    minimumSize: const Size(0, 44),
                    textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, fontFamily: appFontFamily),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 16), label: const AppText('记训练', maxLines: 1))),
                const SizedBox(width: 8),
                Expanded(child: OutlinedButton.icon(onPressed: () => _edit(kind: 'weight'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    minimumSize: const Size(0, 44),
                    textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, fontFamily: appFontFamily),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 16), label: const AppText('记体重', maxLines: 1))),
              ]),
            ])),
            const SizedBox(height: 12),
            if (_error case final error?) InlineActionError(error),
            _EntryGroups(entries: entries, edit: (entry) => _edit(old: entry), delete: _delete),
          ]),
        ),
        const SizedBox(height: 12),
        _CaloriesChart(journal: journal, end: _date),
        const SizedBox(height: 12),
        _MacroChart(journal: journal, end: _date),
        const SizedBox(height: 12),
        _VolumeChart(journal: journal, end: _date),
        const SizedBox(height: 12),
        _WeightChart(journal: journal),
      ]);
    },
  );
}

class _EntryGroups extends StatelessWidget {
  const _EntryGroups({required this.entries, required this.edit, required this.delete});
  final List<Entry> entries;
  final ValueChanged<Entry> edit;
  final ValueChanged<Entry> delete;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return Surface(child: Column(children: [
        Icon(Icons.event_note_rounded, size: 38, color: muted.withValues(alpha: 0.7)),
        const SizedBox(height: 8),
        const AppText('当天还没有记录。', style: TextStyle(color: muted)),
      ]));
    }
    final small = Theme.of(context).textTheme.bodySmall;
    return Surface(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final kind in entryLabels.keys)
        if (entries.where((entry) => entry.kind == kind).toList() case final group when group.isNotEmpty) ...[
          Padding(padding: const EdgeInsets.only(top: 4, bottom: 8), child: Row(children: [
            Icon(entryIcon(kind), size: 15, color: muted.withValues(alpha: 0.85)),
            const SizedBox(width: 7),
            AppText('${entryLabels[kind]}记录 (${group.length})', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 15)),
          ])),
          for (var i = 0; i < group.length; i++)
            Reveal(
              key: ValueKey(group[i].id), delay: Duration(milliseconds: 40 * i), offset: 10,
              child: Padding(padding: const EdgeInsets.only(bottom: 8), child: Tile(
                padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
                child: Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    AppText(group[i].title, style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 3),
                    AppText(_summary(group[i]), style: small?.copyWith(fontFeatures: numFeatures)),
                  ])),
                  IconButton(tooltip: context.tr('编辑'), onPressed: () => edit(group[i]),
                    icon: const Icon(Icons.edit_outlined, size: 18, color: muted)),
                  IconButton(tooltip: context.tr('删除'), onPressed: () => delete(group[i]),
                    icon: Icon(Icons.delete_outline_rounded, size: 18, color: muted.withValues(alpha: 0.7))),
                ]),
              )),
            ),
          const SizedBox(height: 6),
        ],
    ]));
  }

  String _summary(Entry entry) => switch (entry.kind) {
    'meal' => [
      entry.foods.map((food) => food['name']).join('、'),
      '${amount(entry.calories)} kcal · P ${amount(entry.macro('protein'))}g / C ${amount(entry.macro('carbs'))}g / F ${amount(entry.macro('fat'))}g',
    ].join('\n'),
    'workout' => '${entry.data['sets']} 组 × ${entry.data['reps']} 次 · '
      '${entry.data['mode'] == 'bodyweight' ? '自重' : '${weightModes[entry.data['mode']]} ${amount(entry.kg)} kg'}',
    _ => '体重 ${amount(entry.kg)} kg',
  };
}

class _RecordCalendar extends StatefulWidget {
  const _RecordCalendar({
    required this.selected,
    required this.recorded,
    required this.onSelected,
  });
  final DateTime selected;
  final Set<String> recorded;
  final ValueChanged<DateTime> onSelected;

  @override
  State<_RecordCalendar> createState() => _RecordCalendarState();
}

class _RecordCalendarState extends State<_RecordCalendar>
    with SingleTickerProviderStateMixin {
  late final _highlight = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );
  late DateTime _month = DateTime(widget.selected.year, widget.selected.month);
  bool _expanded = false;
  int _direction = 1;

  @override
  void dispose() {
    _highlight.dispose();
    super.dispose();
  }

  void _toggleCalendar() {
    _highlight.reverse(from: 1);
    setState(() {
      _month = DateTime(widget.selected.year, widget.selected.month);
      _expanded = !_expanded;
    });
  }

  void _select(DateTime date) {
    setState(() {
      _direction = date.isBefore(widget.selected) ? -1 : 1;
      _month = DateTime(date.year, date.month);
    });
    widget.onSelected(date);
  }

  void _shift(int step) {
    if (_expanded) {
      setState(() {
        _direction = step;
        _month = DateTime(_month.year, _month.month + step);
      });
      return;
    }
    final date = widget.selected;
    _select(DateTime(date.year, date.month, date.day + 7 * step));
  }

  @override
  Widget build(BuildContext context) {
    final anchor = _expanded ? _month : widget.selected;
    final firstCell = DateTime(
      anchor.year,
      anchor.month,
      anchor.day + 1 - anchor.weekday,
    );
    final lastDay = DateTime(_month.year, _month.month + 1, 0).day;
    final count = _expanded ? ((_month.weekday - 1 + lastDay + 6) ~/ 7) * 7 : 7;
    final gridKey = ValueKey((_expanded, firstCell));
    final selected = dayKey(widget.selected);
    final today = dayKey(DateTime.now());
    final title = '${anchor.year}-${anchor.month.toString().padLeft(2, '0')}';
    const weekdayStyle = TextStyle(color: muted, fontSize: 11);
    final weekdayPainter = TextPainter(
      text: TextSpan(
        text: context.tr('周一'),
        style: DefaultTextStyle.of(context).style.merge(weekdayStyle),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    )..layout();
    final weekdayWidth = weekdayPainter.width;
    weekdayPainter.dispose();
    return AnimatedBuilder(
      animation: _highlight,
      builder: (context, child) => Surface(
        padding: EdgeInsets.zero,
        color: Color.alphaBlend(
          accent.withValues(alpha: 0.16 * _highlight.value),
          panel,
        ),
        child: child!,
      ),
      child: InkWell(
        key: const ValueKey('record-calendar-card'),
        onTap: _toggleCalendar,
        borderRadius: BorderRadius.circular(23),
        highlightColor: Colors.transparent,
        splashFactory: NoSplash.splashFactory,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
          child: Column(
            children: [
              LayoutBuilder(
                builder: (context, constraints) => Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: EdgeInsets.only(
                            left: ((constraints.maxWidth / 7 - weekdayWidth) / 2)
                                .clamp(0.0, constraints.maxWidth),
                          ),
                          child: Tooltip(
                            key: const ValueKey('record-calendar-toggle'),
                            message: context.tr(_expanded ? '收起月历' : '展开月历'),
                            child: Text(
                              title,
                              style: numStyle(18),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Pressable(
                      onTap: () => _select(DateTime.now()),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: raised,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: const AppText(
                          '今天',
                          style: TextStyle(fontSize: 13),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: constraints.maxWidth / 7,
                      child: IconButton(
                        tooltip: context.tr(_expanded ? '上个月' : '上一周'),
                        onPressed: () => _shift(-1),
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                    ),
                    SizedBox(
                      width: constraints.maxWidth / 7,
                      child: IconButton(
                        tooltip: context.tr(_expanded ? '下个月' : '下一周'),
                        onPressed: () => _shift(1),
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (var index = 0; index < 7; index++)
                    Expanded(
                      child: Center(
                        child: AppText(
                          '周${'一二三四五六日'[index]}',
                          style: weekdayStyle,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              AnimatedSize(
                alignment: Alignment.topCenter,
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 320),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) {
                    final dx = child.key == gridKey ? 0.12 * _direction : 0.0;
                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween(
                          begin: Offset(dx, 0),
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    );
                  },
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.topCenter,
                    children: [
                      for (final old in previous)
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: IgnorePointer(child: old),
                        ),
                      ?current,
                    ],
                  ),
                  child: Column(
                    key: gridKey,
                    children: [
                      for (var week = 0; week < count; week += 7)
                        Row(
                          children: [
                            for (var offset = 0; offset < 7; offset++)
                              Expanded(
                                child: _cell(
                                  DateTime(
                                    firstCell.year,
                                    firstCell.month,
                                    firstCell.day + week + offset,
                                  ),
                                  selected,
                                  today,
                                ),
                              ),
                          ],
                        ),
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

  Widget _cell(DateTime date, String selected, String today) {
    final key = dayKey(date);
    final hasRecords = widget.recorded.contains(key);
    final active = key == selected;
    final inMonth = !_expanded || date.month == _month.month;
    final isToday = key == today;
    return Padding(
      key: ValueKey('record-date-$key'),
      padding: const EdgeInsets.all(2),
      child: Semantics(
        label: '$key${hasRecords ? '，有记录' : ''}',
        selected: active,
        button: true,
        child: Pressable(
          scale: 0.9,
          onTap: () => _select(date),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            height: 44,
            decoration: BoxDecoration(
              color: active ? accent : Colors.transparent,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: isToday && !active
                    ? accent.withValues(alpha: 0.55)
                    : Colors.transparent,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '${date.day}',
                  style: TextStyle(
                    fontFeatures: numFeatures,
                    color: active
                        ? onAccent
                        : inMonth
                        ? ink
                        : muted.withValues(alpha: 0.5),
                    fontWeight: active || isToday
                        ? FontWeight.w800
                        : FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 3),
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 200),
                  opacity: hasRecords ? 1 : 0,
                  child: Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      color: active ? onAccent : accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class DaySummary extends StatelessWidget {
  const DaySummary({super.key, required this.journal, required this.day, this.embedded = false});
  final Journal journal;
  final String day;
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final entries = journal.on(day);
    final meals = entries.where((entry) => entry.kind == 'meal').toList();
    final foods = meals.expand((entry) => entry.foods);
    final percentages = macroEnergyPercentages(foods);
    final total = journal.kcalOn(day);
    final target = journal.nutritionOn(day);
    final goal = target?.calories ?? journal.goal;
    final weights = entries.where((entry) => entry.kind == 'weight').toList();
    final recentWeight = () {
      if (weights.isNotEmpty) return (weights.first.kg, true);
      final earlier = journal.entries
          .where((entry) => entry.kind == 'weight' && entry.day.compareTo(day) <= 0)
          .toList()
        ..sort((a, b) => b.day.compareTo(a.day));
      if (earlier.isNotEmpty) return (earlier.first.kg, false);
      if (journal.nutrition != null) return (journal.nutrition!.kg, false);
      return null;
    }();
    final small = Theme.of(context).textTheme.bodySmall;

    Widget macro(String key, String label, Color color) {
      final targetGrams = target?.macro(key);
      final has = foods.any((food) => food[key] is num);
      final sum = meals.fold(0.0, (sum, meal) => sum + meal.macro(key));
      final prefix = has && foods.any((food) => food[key] == null) ? '≥' : '';
      return Padding(padding: const EdgeInsets.only(top: 10), child: Column(children: [
        Row(children: [
          AppText(label, style: small?.copyWith(color: ink)),
          if (percentages[key] case final percent?) ...[
            const SizedBox(width: 6),
            Text('${amount(percent)}%', style: small?.copyWith(color: color)),
          ],
          const Spacer(),
          Text('${has ? '$prefix${amount(sum)}' : '—'}g${targetGrams == null ? '' : ' / ${targetGrams.round()}g'}',
            style: small?.copyWith(fontFeatures: numFeatures)),
        ]),
        const SizedBox(height: 6),
        MacroBar(value: targetGrams == null || targetGrams == 0 ? 0 : sum / targetGrams, color: color),
      ]));
    }

    final content = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: Tile(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AppText('热量', style: small),
          const SizedBox(height: 4),
          Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            CountUp(total, style: numStyle(22, color: total > goal ? amber : ink)),
            Flexible(child: Text(' / ${goal.round()}', overflow: TextOverflow.ellipsis,
              style: numStyle(12, color: muted, weight: FontWeight.w500))),
          ]),
          const SizedBox(height: 2),
          AppText(
            meals.isEmpty ? '暂无摄入记录' : total > goal
                ? '超出 ${amount(total - goal)}' : '剩余 ${amount(goal - total)}',
            style: small?.copyWith(color: total > goal ? amber : accent),
          ),
        ]))),
        const SizedBox(width: 10),
        Expanded(child: Tile(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AppText('当前体重', style: small),
          const SizedBox(height: 4),
          recentWeight == null
              ? Text('—', style: numStyle(22))
              : Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                  CountUp(recentWeight.$1, decimals: 1, style: numStyle(22, color: recentWeight.$2 ? ink : ink.withValues(alpha: 0.85))),
                  Text(' kg', style: numStyle(12, color: muted, weight: FontWeight.w500)),
                ]),
          const SizedBox(height: 2),
          AppText('记录条数: ${entries.length}', style: small),
        ]))),
      ])),
      const SizedBox(height: 4),
      macro('protein', '蛋白质', proteinColor),
      macro('carbs', '碳水', carbsColor),
      macro('fat', '脂肪', fatColor),
    ]);
    return embedded ? content : Surface(child: content);
  }
}

class EntryDetails extends StatelessWidget {
  const EntryDetails({super.key, required this.entry});
  final Entry entry;

  static const _nutrients = {'protein': '蛋白质', 'carbs': '碳水', 'fat': '脂肪'};

  Widget _macroGrams(BuildContext context, num? Function(String) grams) => Wrap(
    spacing: 12,
    runSpacing: 2,
    children: [
      for (final nutrient in _nutrients.entries)
        AppText(
          '${nutrient.value} ${switch (grams(nutrient.key)) {
            final num value => '${amount(value)} g',
            null => '—',
          }}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final foods = entry.foods;
    return switch (entry.kind) {
      'meal' => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final food in foods)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Text('${food['name']} · ${food['portion']}')),
                const SizedBox(width: 8),
                Text('${amount(food['kcal'] as num)} kcal',
                  style: const TextStyle(fontFeatures: numFeatures, fontWeight: FontWeight.w600)),
              ]),
              _macroGrams(context, (key) => food[key] as num?),
              Text(food['source'] as String, style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(color: accent.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(99)),
          child: AppText('${entry.isEstimate ? '估算合计' : '合计'} ${amount(entry.calories)} kcal',
            style: const TextStyle(color: accent, fontWeight: FontWeight.w600)),
        ),
        const SizedBox(height: 5),
        _macroGrams(context, (key) =>
          foods.every((food) => food[key] is num) ? entry.macro(key) : null),
      ]),
      'workout' => AppText('${entry.data['sets']} 组 × ${entry.data['reps']} 次 · '
        '${entry.data['mode'] == 'bodyweight' ? '自重' : '${weightModes[entry.data['mode']]} ${amount(entry.kg)} kg'}'),
      _ => AppText('体重 ${amount(entry.kg)} kg'),
    };
  }
}

List<String> _week(DateTime end) => List.generate(7,
  (index) => dayKey(DateTime(end.year, end.month, end.day - 6 + index)));

const _chartDuration = Duration(milliseconds: 700);
const _chartCurve = Curves.easeOutCubic;
const _chartTooltipStyle = TextStyle(color: ink, fontSize: 12, fontFamily: appFontFamily);

class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.title, required this.child, this.legend = const []});
  final String title;
  final Widget child;
  final List<(String, Color)> legend;

  @override
  Widget build(BuildContext context) => Surface(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    SectionTitle(title, trailing: legend.isEmpty ? null : Wrap(spacing: 10, children: [
      for (final (label, color) in legend)
        Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 4),
          AppText(label, style: Theme.of(context).textTheme.bodySmall),
        ]),
    ])),
    child,
  ]));
}

Widget _empty(String text) => Padding(padding: const EdgeInsets.symmetric(vertical: 18),
  child: Center(child: AppText(text, style: const TextStyle(color: muted))));

BarTouchData _tooltip(BarTooltipItem? Function(BarChartGroupData group, int rodIndex, BarChartRodData rod) item) =>
    BarTouchData(touchTooltipData: BarTouchTooltipData(
      getTooltipColor: (_) => raised,
      tooltipRoundedRadius: 10,
      getTooltipItem: (group, groupIndex, rod, rodIndex) => item(group, rodIndex, rod),
    ));

class _CaloriesChart extends StatelessWidget {
  const _CaloriesChart({required this.journal, required this.end});
  final Journal journal;
  final DateTime end;

  @override
  Widget build(BuildContext context) {
    final days = calorieTrendWeek(journal, end);
    return _ChartCard(
      title: '近 7 日热量与目标对比',
      child: days.every((day) => day.intake == null)
          ? _empty('还没有记录。')
          : CalorieTrendChart(days: days),
    );
  }
}

class _VolumeChart extends StatelessWidget {
  const _VolumeChart({required this.journal, required this.end});
  final Journal journal;
  final DateTime end;

  @override
  Widget build(BuildContext context) {
    final days = _week(end);
    final points = <double?>[];
    for (final day in days) {
      final exercises = journal.on(day).where((entry) => entry.kind == 'workout' && entry.data['mode'] != 'bodyweight');
      points.add(exercises.isEmpty ? null : exercises.fold<double>(0.0, (sum, entry) => sum + entry.volume));
    }
    final maxY = [1.0, ...points.whereType<double>()].reduce((a, b) => a > b ? a : b) * 1.2;
    return _ChartCard(
      title: '负重训练容量 (kg)',
      child: points.every((value) => value == null) ? _empty('还没有训练记录。') : SizedBox(height: 170, child: BarChart(
        duration: _chartDuration, curve: _chartCurve,
        BarChartData(
          minY: 0, maxY: maxY,
          barGroups: [
            for (var i = 0; i < days.length; i++) BarChartGroupData(x: i, barRods: [
              BarChartRodData(
                toY: points[i] ?? 0,
                width: 16,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(5), bottom: Radius.circular(2)),
                color: accent,
                backDrawRodData: BackgroundBarChartRodData(show: true, toY: maxY / 1.2, color: Colors.white.withValues(alpha: 0.04)),
              ),
            ]),
          ],
          barTouchData: _tooltip((group, rodIndex, rod) => points[group.x] == null ? null
              : BarTooltipItem('${amount(rod.toY)} kg × 次', _chartTooltipStyle)),
          titlesData: _titles((index) => days[index].substring(5).replaceFirst('-', '/'), days.length,
            top: (index) => points[index] == null ? '0' : points[index]!.round().toString()),
          borderData: FlBorderData(show: false), gridData: const FlGridData(show: false),
        ),
      )),
    );
  }
}

class _MacroChart extends StatelessWidget {
  const _MacroChart({required this.journal, required this.end});
  final Journal journal;
  final DateTime end;

  static const nutrients = [
    (key: 'protein', label: 'P', color: proteinColor),
    (key: 'carbs', label: 'C', color: carbsColor),
    (key: 'fat', label: 'F', color: fatColor),
  ];

  @override
  Widget build(BuildContext context) {
    final days = _week(end);
    final values = [
      for (final day in days)
        _macroTotals(journal.on(day)),
    ];
    final hasData = values.any((day) => day.isNotEmpty);
    double total(Map<String, double> day) => day.values.fold(0.0, (sum, value) => sum + value);
    final maxY = values.map(total).fold<double>(1, (max, value) => value > max ? value : max) * 1.2;
    return _ChartCard(
      title: '近 7 日宏量营养 (g)',
      legend: [for (final nutrient in nutrients) (nutrient.label, nutrient.color)],
      child: !hasData ? _empty('还没有完整的宏量营养记录。') : SizedBox(height: 180, child: BarChart(
        duration: _chartDuration, curve: _chartCurve,
        BarChartData(
          minY: 0, maxY: maxY,
          barGroups: [for (var index = 0; index < days.length; index++)
            BarChartGroupData(x: index, barRods: [
              BarChartRodData(
                toY: total(values[index]),
                width: 16,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(5), bottom: Radius.circular(2)),
                rodStackItems: () {
                  var from = 0.0;
                  return [
                    for (final nutrient in nutrients)
                      if (values[index][nutrient.key] case final grams?)
                        BarChartRodStackItem(from, from += grams, nutrient.color),
                  ];
                }(),
                backDrawRodData: BackgroundBarChartRodData(show: true, toY: maxY / 1.2, color: Colors.white.withValues(alpha: 0.04)),
                color: Colors.transparent,
              ),
            ]),
          ],
          barTouchData: _tooltip((group, rodIndex, rod) {
            final day = values[group.x];
            if (day.isEmpty) return null;
            return BarTooltipItem([
              for (final nutrient in nutrients)
                if (day[nutrient.key] case final grams?) '${nutrient.label} ${amount(grams)} g',
            ].join('\n'), _chartTooltipStyle);
          }),
          titlesData: _titles((index) => days[index].substring(5).replaceFirst('-', '/'), days.length,
            top: (index) => values[index].isEmpty ? '' : total(values[index]).round().toString()),
          borderData: FlBorderData(show: false), gridData: const FlGridData(show: false),
        ),
      )),
    );
  }

  Map<String, double> _macroTotals(List<Entry> entries) {
    final meals = entries.where((entry) => entry.kind == 'meal').toList();
    final foods = meals.expand((entry) => entry.foods).toList();
    if (foods.isEmpty) return {};
    return {
      for (final nutrient in nutrients)
        if (foods.every((food) => food[nutrient.key] is num))
          nutrient.key: meals.fold<double>(0, (sum, meal) => sum + meal.macro(nutrient.key)),
    };
  }
}

FlTitlesData _titles(String Function(int) label, int count, {String Function(int)? top}) {
  const style = TextStyle(color: muted, fontSize: 10, fontFeatures: numFeatures);
  return FlTitlesData(
    leftTitles: const AxisTitles(), rightTitles: const AxisTitles(),
    topTitles: top == null ? const AxisTitles() : AxisTitles(sideTitles: SideTitles(showTitles: true, interval: 1, reservedSize: 18,
      getTitlesWidget: (value, _) {
        final i = value.toInt();
        return i >= 0 && i < count && value == i ? Text(top(i), style: style) : const SizedBox.shrink();
      })),
    bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, interval: 1, reservedSize: 24,
      getTitlesWidget: (value, _) {
        final i = value.toInt();
        return i >= 0 && i < count && value == i ? Padding(padding: const EdgeInsets.only(top: 7),
          child: Text(label(i), style: style)) : const SizedBox.shrink();
      })),
  );
}

class _WeightChart extends StatelessWidget {
  const _WeightChart({required this.journal});
  final Journal journal;

  @override
  Widget build(BuildContext context) {
    final byDay = <String, Entry>{};
    final sorted = journal.entries.where((entry) => entry.kind == 'weight').toList()
      ..sort((a, b) => b.day.compareTo(a.day));
    for (final entry in sorted) {
      byDay.putIfAbsent(entry.day, () => entry);
    }
    final points = byDay.values.take(7).toList().reversed.toList();
    return _ChartCard(
      title: '最近体重变化 (kg)',
      child: points.length < 2
          ? _empty(points.isEmpty ? '还没有体重记录。' : '${amount(points.single.kg)} kg · ${points.single.day}')
          : Padding(padding: const EdgeInsets.only(right: 8, left: 8), child: SizedBox(height: 170, child: LineChart(
              duration: _chartDuration, curve: _chartCurve,
              LineChartData(
                minY: points.map((entry) => entry.kg).reduce((a, b) => a < b ? a : b) - 0.6,
                maxY: points.map((entry) => entry.kg).reduce((a, b) => a > b ? a : b) + 0.6,
                lineBarsData: [LineChartBarData(
                  isCurved: true, curveSmoothness: 0.25, color: accent, barWidth: 2.2,
                  dotData: FlDotData(getDotPainter: (spot, _, _, _) =>
                      FlDotCirclePainter(radius: 3.5, color: panel, strokeWidth: 2, strokeColor: accent)),
                  belowBarData: BarAreaData(show: true, gradient: LinearGradient(begin: Alignment.topCenter,
                    end: Alignment.bottomCenter, colors: [accent.withValues(alpha: 0.16), accent.withValues(alpha: 0)])),
                  spots: [for (var i = 0; i < points.length; i++) FlSpot(i.toDouble(), points[i].kg)],
                )],
                lineTouchData: LineTouchData(touchTooltipData: LineTouchTooltipData(
                  getTooltipColor: (_) => raised,
                  getTooltipItems: (spots) => [for (final spot in spots)
                    LineTooltipItem('${amount(spot.y)} kg', _chartTooltipStyle)],
                )),
                titlesData: _titles((index) => points[index].day.substring(5).replaceFirst('-', '/'), points.length,
                  top: (index) => amount(points[index].kg)),
                borderData: FlBorderData(show: false),
                gridData: FlGridData(drawVerticalLine: false, getDrawingHorizontalLine: (_) =>
                    FlLine(color: Colors.white.withValues(alpha: 0.05), strokeWidth: 1)),
              ),
            ))),
    );
  }
}
