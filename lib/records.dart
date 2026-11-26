import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'editor.dart';
import 'models.dart';
import 'state.dart';
import 'language.dart';
import 'style.dart';

class RecordsPage extends ConsumerStatefulWidget {
  const RecordsPage({super.key});

  @override
  ConsumerState<RecordsPage> createState() => _RecordsPageState();
}

class _RecordsPageState extends ConsumerState<RecordsPage> {
  DateTime _date = DateTime.now();

  Future<void> _edit({Entry? old}) async {
    final kind = old?.kind ?? await chooseEntryType(context);
    if (kind == null || !mounted) return;
    final entry = await editEntry(context, entry: old, kind: kind, day: dayKey(_date));
    if (entry == null || !mounted) return;
    try {
      await ref.read(storeProvider).saveEntry(entry);
      if (mounted) ref.invalidate(journalProvider);
    } catch (_) {
      if (mounted) notify(context, '保存失败');
    }
  }

  Future<void> _delete(Entry entry) async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const AppText('删除记录'),
      content: AppText('删除 ${entry.day} 的「${entry.title}」？'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const AppText('取消')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const AppText('删除')),
      ],
    ));
    if (confirmed != true || !mounted) return;
    try {
      await ref.read(storeProvider).deleteEntry(entry.id);
      if (mounted) ref.invalidate(journalProvider);
    } catch (_) {
      if (mounted) notify(context, '删除失败');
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
        AppText('记录与趋势', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 14),
        _RecordCalendar(
          selected: _date,
          recorded: journal.entries.map((entry) => entry.day).toSet(),
          onSelected: (date) => setState(() => _date = date),
        ),
        const SizedBox(height: 12),
        Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
          Text(day, style: Theme.of(context).textTheme.titleMedium),
          OutlinedButton.icon(onPressed: _edit, icon: const Icon(Icons.add), label: const AppText('手动记录')),
        ]),
        const SizedBox(height: 12),
        DaySummary(journal: journal, day: day),
        const SizedBox(height: 12),
        if (entries.isEmpty) const Surface(child: AppText('当天还没有记录。', style: TextStyle(color: muted))),
        for (final entry in entries) Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Surface(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: AppText(entry.title, style: Theme.of(context).textTheme.titleMedium)),
              PopupMenuButton<String>(tooltip: context.tr('记录操作'), onSelected: (value) {
                if (value == 'edit') {
                  _edit(old: entry);
                } else {
                  _delete(entry);
                }
              }, itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: AppText('编辑')),
                PopupMenuItem(value: 'delete', child: AppText('删除')),
              ]),
            ]),
            EntryDetails(entry: entry),
          ])),
        ),
        const SizedBox(height: 12),
        _CaloriesChart(journal: journal, end: _date),
        const SizedBox(height: 12),
        _MacroChart(journal: journal, end: _date),
        const SizedBox(height: 12),
        _WeightChart(journal: journal),
        const SizedBox(height: 12),
        _VolumeChart(journal: journal, end: _date),
      ]);
    },
  );
}

class _RecordCalendar extends StatefulWidget {
  const _RecordCalendar({required this.selected, required this.recorded, required this.onSelected});
  final DateTime selected;
  final Set<String> recorded;
  final ValueChanged<DateTime> onSelected;

  @override
  State<_RecordCalendar> createState() => _RecordCalendarState();
}

class _RecordCalendarState extends State<_RecordCalendar> {
  late DateTime _month = DateTime(widget.selected.year, widget.selected.month);

  void _shift(int months) => setState(() => _month = DateTime(_month.year, _month.month + months));

  @override
  Widget build(BuildContext context) {
    final firstCell = DateTime(_month.year, _month.month, 2 - _month.weekday);
    final lastDay = DateTime(_month.year, _month.month + 1, 0).day;
    final count = ((_month.weekday - 1 + lastDay + 6) ~/ 7) * 7;
    final selected = dayKey(widget.selected);
    final today = dayKey(DateTime.now());
    return Surface(padding: const EdgeInsets.all(8), child: Column(children: [
      Row(children: [
        IconButton(tooltip: context.tr('上个月'), onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left)),
        Expanded(child: Text(MaterialLocalizations.of(context).formatMonthYear(_month), textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium)),
        IconButton(tooltip: context.tr('下个月'), onPressed: () => _shift(1), icon: const Icon(Icons.chevron_right)),
        TextButton(onPressed: () {
          final now = DateTime.now();
          setState(() => _month = DateTime(now.year, now.month));
          widget.onSelected(now);
        }, child: const AppText('今天')),
      ]),
      Row(children: [for (var index = 1; index <= 7; index++)
        Expanded(child: Center(child: Text(
          MaterialLocalizations.of(context).narrowWeekdays[index % 7],
          style: const TextStyle(color: muted))))]),
      const SizedBox(height: 4),
      for (var week = 0; week < count; week += 7)
        Row(children: [
          for (var offset = 0; offset < 7; offset++)
            Expanded(child: _cell(DateTime(firstCell.year, firstCell.month, firstCell.day + week + offset), selected, today)),
        ]),
      const SizedBox(height: 6),
      const AppText('绿色日期有记录', style: TextStyle(color: muted, fontSize: 12)),
    ]));
  }

  Widget _cell(DateTime date, String selected, String today) {
    final key = dayKey(date);
    final hasRecords = widget.recorded.contains(key);
    final active = key == selected;
    final inMonth = date.month == _month.month;
    return Padding(padding: const EdgeInsets.all(2), child: Semantics(
      label: '$key${hasRecords ? '，有记录' : ''}', selected: active,
      child: Material(color: active ? accent : hasRecords ? accent.withValues(alpha: 0.16) : Colors.transparent,
        borderRadius: BorderRadius.circular(8), child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () {
            if (!inMonth) setState(() => _month = DateTime(date.year, date.month));
            widget.onSelected(date);
          },
          child: SizedBox(height: 42, child: Center(child: Text('${date.day}', style: TextStyle(
            color: active ? canvas : hasRecords || key == today ? accent : inMonth ? ink : muted,
            fontWeight: active || hasRecords ? FontWeight.w700 : FontWeight.normal,
          )))),
        )),
    ));
  }
}

class DaySummary extends StatelessWidget {
  const DaySummary({super.key, required this.journal, required this.day});
  final Journal journal;
  final String day;

  @override
  Widget build(BuildContext context) {
    final entries = journal.on(day);
    final meals = entries.where((entry) => entry.kind == 'meal').toList();
    final foods = meals.expand((entry) => entry.foods);
    final total = journal.kcalOn(day);
    final target = journal.nutritionOn(day);
    final goal = target?.calories ?? journal.goal;
    final goalLabel = switch ((target?.highCarb, target?.trainingDay)) {
      (true, _) => '高碳日',
      (false, _) => '低碳日',
      (_, true) => '训练日',
      (_, false) => '休息日',
      _ => null,
    };
    String macro(String key) {
      final targetGrams = target?.macro(key);
      final suffix = targetGrams == null ? '' : ' / ${targetGrams.round()} g';
      if (!foods.any((food) => food[key] is num)) return '—$suffix';
      final sum = meals.fold(0.0, (sum, meal) => sum + meal.macro(key));
      final prefix = foods.any((food) => food[key] == null) ? '≥' : '';
      return '$prefix${amount(sum)} g$suffix';
    }

    return Surface(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      AppText(meals.isEmpty ? '暂无摄入记录' : '${amount(total)} kcal',
        style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: accent)),
      const SizedBox(height: 4),
      AppText('目标 ${goal.round()} kcal'
        '${goalLabel == null ? '' : ' · $goalLabel'}'
        '${meals.isEmpty ? '' : total > goal ? ' · 超出 ${amount(total - goal)}' : ' · 剩余 ${amount(goal - total)}'}',
        style: const TextStyle(color: muted)),
      const SizedBox(height: 12),
      LinearProgressIndicator(value: (total / goal).clamp(0, 1).toDouble()),
      const SizedBox(height: 12),
      Wrap(spacing: 17, runSpacing: 8, children: [
        AppText('蛋白质 ${macro('protein')}'), AppText('碳水 ${macro('carbs')}'),
        AppText('脂肪 ${macro('fat')}'), AppText('训练 ${entries.where((entry) => entry.kind == 'workout').length} 项'),
      ]),
    ]));
  }
}

class EntryDetails extends StatelessWidget {
  const EntryDetails({super.key, required this.entry});
  final Entry entry;

  @override
  Widget build(BuildContext context) => switch (entry.kind) {
    'meal' => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final food in entry.foods)
        Padding(padding: const EdgeInsets.only(bottom: 10), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text('${food['name']} · ${food['portion']}')),
            const SizedBox(width: 8), Text('${amount(food['kcal'] as num)} kcal'),
          ]),
          Text(food['source'] as String, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: muted)),
        ])),
      AppText('${entry.isEstimate ? '估算合计' : '合计'} ${amount(entry.calories)} kcal', style: const TextStyle(color: accent)),
    ]),
    'workout' => AppText('${entry.data['sets']} 组 × ${entry.data['reps']} 次 · '
      '${entry.data['mode'] == 'bodyweight' ? '自重' : '${weightModes[entry.data['mode']]} ${amount(entry.kg)} kg'}'),
    _ => AppText('体重 ${amount(entry.kg)} kg'),
  };
}

List<String> _week(DateTime end) => List.generate(7,
  (index) => dayKey(DateTime(end.year, end.month, end.day - 6 + index)));

class _CaloriesChart extends StatelessWidget {
  const _CaloriesChart({required this.journal, required this.end});
  final Journal journal;
  final DateTime end;

  @override
  Widget build(BuildContext context) {
    final days = _week(end);
    final points = [
      for (final day in days)
        journal.on(day).any((entry) => entry.kind == 'meal') ? journal.kcalOn(day) : null,
    ];
    return _Bars(title: '近 7 日摄入', unit: 'kcal', days: days, values: points,
      goals: [for (final day in days) journal.nutritionOn(day)?.calories ?? journal.goal]);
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
    return _Bars(title: '近 7 日训练容量', unit: 'kg × 次', days: days, values: points);
  }
}

class _MacroChart extends StatelessWidget {
  const _MacroChart({required this.journal, required this.end});
  final Journal journal;
  final DateTime end;

  static const nutrients = [
    (key: 'carbs', label: '碳水', color: accent),
    (key: 'protein', label: '蛋白质', color: Color(0xFF91BDF5)),
    (key: 'fat', label: '脂肪', color: amber),
  ];

  @override
  Widget build(BuildContext context) {
    final days = _week(end);
    final values = [
      for (final day in days)
        _macroTotals(journal.on(day)),
    ];
    final hasData = values.any((day) => day.isNotEmpty);
    return Surface(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      AppText('近 7 日宏量营养', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      Wrap(spacing: 12, children: [
        for (final nutrient in nutrients)
          AppText(nutrient.label, style: TextStyle(color: nutrient.color)),
        const AppText('单位 g', style: TextStyle(color: muted)),
      ]),
      const SizedBox(height: 12),
      if (!hasData)
        const AppText('还没有完整的宏量营养记录。', style: TextStyle(color: muted))
      else
        SizedBox(height: 160, child: BarChart(BarChartData(
          minY: 0,
          maxY: values.expand((day) => day.values).fold<double>(1, (max, value) => value > max ? value : max) * 1.15,
          barGroups: [for (var index = 0; index < days.length; index++)
            BarChartGroupData(x: index, barsSpace: 3, barRods: [
              for (final nutrient in nutrients)
                BarChartRodData(toY: values[index][nutrient.key] ?? 0, color: nutrient.color, width: 5),
            ]),
          ],
          barTouchData: BarTouchData(touchTooltipData: BarTouchTooltipData(
            getTooltipItem: (group, groupIndex, rod, rodIndex) {
              final nutrient = nutrients[rodIndex];
              final value = values[group.x][nutrient.key];
              return value == null ? null : BarTooltipItem('${nutrient.label} ${amount(value)} g', const TextStyle(color: ink));
            },
          )),
          titlesData: _titles((index) => days[index].substring(5), days.length),
          borderData: FlBorderData(show: false), gridData: const FlGridData(show: false),
        ))),
    ]));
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

class _Bars extends StatelessWidget {
  const _Bars({required this.title, required this.unit, required this.days, required this.values, this.goals});
  final String title;
  final String unit;
  final List<String> days;
  final List<double?> values;
  final List<double>? goals;

  @override
  Widget build(BuildContext context) => Surface(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    AppText(title, style: Theme.of(context).textTheme.titleMedium),
    Wrap(spacing: 12, children: [
      Text(unit, style: const TextStyle(color: muted)),
      if (goals != null) const AppText('实际摄入', style: TextStyle(color: accent)),
      if (goals != null) const AppText('当日目标', style: TextStyle(color: amber)),
    ]),
    const SizedBox(height: 14),
    if (values.every((value) => value == null))
      const AppText('还没有记录。', style: TextStyle(color: muted))
    else
      SizedBox(height: 170, child: BarChart(BarChartData(
        minY: 0,
        maxY: [1.0, ...?goals, ...values.whereType<double>()].reduce((a, b) => a > b ? a : b) * 1.15,
        barGroups: [
          for (var i = 0; i < days.length; i++) BarChartGroupData(x: i, barRods: [
            BarChartRodData(toY: values[i] ?? 0, color: accent,
              width: goals == null ? 17 : 10, borderRadius: BorderRadius.circular(4)),
            if (goals case final targets?)
              BarChartRodData(toY: targets[i], color: amber, width: 6, borderRadius: BorderRadius.circular(4)),
          ]),
        ],
        barTouchData: BarTouchData(touchTooltipData: BarTouchTooltipData(
          getTooltipItem: (group, groupIndex, rod, rodIndex) => rodIndex == 1
              ? BarTooltipItem('目标 ${rod.toY.round()} $unit', const TextStyle(color: amber))
              : values[group.x] == null ? null : BarTooltipItem('${amount(rod.toY)} $unit', const TextStyle(color: ink)),
        )),
        titlesData: _titles((index) => days[index].substring(5), days.length),
        borderData: FlBorderData(show: false),
        gridData: const FlGridData(show: false),
      ))),
  ]));
}

FlTitlesData _titles(String Function(int) label, int count) => FlTitlesData(
  leftTitles: const AxisTitles(), topTitles: const AxisTitles(), rightTitles: const AxisTitles(),
  bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, interval: 1, reservedSize: 23,
    getTitlesWidget: (value, _) {
      final i = value.toInt();
      return i >= 0 && i < count ? Padding(padding: const EdgeInsets.only(top: 7),
        child: Text(label(i), style: const TextStyle(color: muted, fontSize: 10))) : const SizedBox.shrink();
    })),
);

class _WeightChart extends StatelessWidget {
  const _WeightChart({required this.journal});
  final Journal journal;

  @override
  Widget build(BuildContext context) {
    final byDay = <String, Entry>{};
    for (final entry in journal.entries.where((entry) => entry.kind == 'weight')) {
      byDay.putIfAbsent(entry.day, () => entry);
    }
    final points = byDay.values.take(7).toList().reversed.toList();
    return Surface(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      AppText('最近体重', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 12),
      if (points.length < 2)
        AppText(points.isEmpty ? '还没有体重记录。' : '${amount(points.single.kg)} kg · ${points.single.day}',
          style: const TextStyle(color: muted))
      else
        SizedBox(height: 155, child: LineChart(LineChartData(
          minY: points.map((entry) => entry.kg).reduce((a, b) => a < b ? a : b) - 0.4,
          maxY: points.map((entry) => entry.kg).reduce((a, b) => a > b ? a : b) + 0.4,
          lineBarsData: [LineChartBarData(color: accent, barWidth: 2,
            spots: [for (var i = 0; i < points.length; i++) FlSpot(i.toDouble(), points[i].kg)])],
          titlesData: _titles((index) => points[index].day.substring(5), points.length),
          borderData: FlBorderData(show: false), gridData: const FlGridData(show: false),
        ))),
    ]));
  }
}
