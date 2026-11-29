import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'language.dart';
import 'models.dart';
import 'state.dart';
import 'style.dart';
import 'token_usage.dart';

const usageCachedColor = sky;
const usageUncachedColor = violet;
const usageOutputColor = amber;

/// Usage periods: label and number of local days (null = all time).
const _periods = [
  (label: '今日', days: 1),
  (label: '7 天', days: 7),
  (label: '30 天', days: 30),
  (label: '全部', days: null),
];

/// Total usage on [day] across all models.
TokenUsage usageOn(Iterable<UsageRecord> records, String day) => records
    .where((record) => record.day == day)
    .fold(const TokenUsage(), (sum, record) => sum + record.usage);

class UsagePage extends ConsumerStatefulWidget {
  const UsagePage({super.key});

  @override
  ConsumerState<UsagePage> createState() => _UsagePageState();
}

class _UsagePageState extends ConsumerState<UsagePage> {
  int _period = 1;
  String? _error;

  Future<void> _clear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const AppText('清空用量统计'),
        content: const AppText('将删除本机保存的全部 token 用量统计，对话和记录不受影响。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const AppText('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: rose),
            onPressed: () => Navigator.pop(context, true),
            child: const AppText('清空'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _error = null);
    try {
      await ref.read(storeProvider).clearUsage();
      if (mounted) ref.invalidate(usageProvider);
    } catch (_) {
      if (mounted) setState(() => _error = '清空失败');
    }
  }

  @override
  Widget build(BuildContext context) => ref.watch(usageProvider).when(
    loading: () => const Center(child: CircularProgressIndicator()),
    error: (_, _) => Center(
      child: TextButton(
        onPressed: () => ref.invalidate(usageProvider),
        child: const AppText('无法读取用量统计，点击重试'),
      ),
    ),
    data: (records) {
      final now = DateTime.now();
      final period = _periods[_period];
      final days = period.days;
      final start = days == null
          ? null
          : dayKey(DateTime(now.year, now.month, now.day - days + 1));
      final selected = [
        for (final record in records)
          if (start == null || record.day.compareTo(start) >= 0) record,
      ];
      final total = selected.fold(
        const TokenUsage(),
        (sum, record) => sum + record.usage,
      );
      final byModel = <String, TokenUsage>{};
      for (final record in selected) {
        byModel[record.model] =
            (byModel[record.model] ?? const TokenUsage()) + record.usage;
      }
      final models = byModel.entries.toList()
        ..sort((a, b) => b.value.total.compareTo(a.value.total));

      return ContentColumn(
        animate: true,
        children: [
          PillTabs(
            key: const ValueKey('usage-period'),
            labels: [for (final period in _periods) period.label],
            selected: _period,
            expand: true,
            onChanged: (index) => setState(() => _period = index),
          ),
          const SizedBox(height: 12),
          if (total.isEmpty)
            const _EmptyUsage()
          else ...[
            _UsageSummary(usage: total),
            if (days != null && days > 1) ...[
              const SizedBox(height: 12),
              _DailyUsage(records: selected, days: days, today: now),
            ],
            const SizedBox(height: 12),
            Surface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionTitle('按模型', icon: Icons.memory_rounded),
                  for (var i = 0; i < models.length; i++) ...[
                    if (i > 0) const SizedBox(height: 10),
                    _ModelUsage(model: models[i].key, usage: models[i].value),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: AppText(
              '用量来自模型接口返回的统计，仅保存在本机。输入包含缓存命中和未缓存两部分；服务未返回缓存数据时，缓存命中计为 0。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          if (_error != null) InlineActionError(_error!),
          if (records.isNotEmpty) ...[
            const SizedBox(height: 8),
            Align(
              child: TextButton.icon(
                key: const ValueKey('usage-clear'),
                style: TextButton.styleFrom(foregroundColor: rose),
                onPressed: _clear,
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const AppText('清空用量统计'),
              ),
            ),
          ],
        ],
      );
    },
  );
}

class _EmptyUsage extends StatelessWidget {
  const _EmptyUsage();

  @override
  Widget build(BuildContext context) => Surface(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: [
          Icon(
            Icons.data_usage_rounded,
            size: 40,
            color: sky.withValues(alpha: 0.6),
          ),
          const SizedBox(height: 12),
          AppText(
            '这段时间还没有用量',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          AppText(
            '发起对话后，这里会统计各模型消耗的 token。',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    ),
  );
}

class _UsageSummary extends StatelessWidget {
  const _UsageSummary({required this.usage});
  final TokenUsage usage;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    final compact = MediaQuery.sizeOf(context).width < compactPhoneWidth;
    String percent(int part) => usage.total == 0
        ? '0%'
        : '${(part * 100 / usage.total).toStringAsFixed(1)}%';
    return Surface(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0.0, 0.55],
        colors: [
          Color.alphaBlend(sky.withValues(alpha: 0.06), panel),
          panel,
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppText('总消耗', style: small),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: Text(
                  groupedTokens(usage.total),
                  key: const ValueKey('usage-total'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: numStyle(compact ? 34 : 40).copyWith(letterSpacing: -1.1),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                'tokens',
                style: numStyle(14, color: muted, weight: FontWeight.w500),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${context.tr('请求次数')} ${usage.requests} · '
            '${context.tr('缓存命中率')} ${(usage.cacheRate * 100).toStringAsFixed(1)}%',
            style: small?.copyWith(fontFeatures: numFeatures),
          ),
          const SizedBox(height: 16),
          UsageBar(usage: usage, height: 6),
          const SizedBox(height: 14),
          _LegendRow(
            color: usageCachedColor,
            label: '输入 · 缓存命中',
            value: usage.cached,
            percent: percent(usage.cached),
          ),
          _LegendRow(
            color: usageUncachedColor,
            label: '输入 · 未缓存',
            value: usage.uncached,
            percent: percent(usage.uncached),
          ),
          _LegendRow(
            color: usageOutputColor,
            label: '输出',
            value: usage.output,
            percent: percent(usage.output),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: Divider(height: 1),
          ),
          _LegendRow(label: '输入合计', value: usage.input),
        ],
      ),
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({
    required this.label,
    required this.value,
    this.color,
    this.percent,
  });
  final String label;
  final int value;
  final Color? color;
  final String? percent;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        SizedBox.square(
          dimension: 8,
          child: color == null
              ? null
              : DecoratedBox(
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: AppText(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
        Text(groupedTokens(value), style: numStyle(14, weight: FontWeight.w600)),
        if (percent != null)
          SizedBox(
            width: 56,
            child: Text(
              percent!,
              textAlign: TextAlign.end,
              style: numStyle(12.5, color: muted, weight: FontWeight.w500),
            ),
          ),
      ],
    ),
  );
}

/// Stacked bar: cached input, uncached input and output tokens.
class UsageBar extends StatelessWidget {
  const UsageBar({super.key, required this.usage, this.height = 7});
  final TokenUsage usage;
  final double height;

  @override
  Widget build(BuildContext context) {
    final parts = [
      (usage.cached, usageCachedColor),
      (usage.uncached, usageUncachedColor),
      (usage.output, usageOutputColor),
    ];
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: SizedBox(
        height: height,
        child: ColoredBox(
          color: Colors.white.withValues(alpha: 0.07),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (value, color) in parts)
                if (value > 0 && usage.total > 0)
                  Expanded(
                    flex: (value * 10000 / usage.total).round().clamp(1, 10000),
                    child: ColoredBox(color: color),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DailyUsage extends StatelessWidget {
  const _DailyUsage({
    required this.records,
    required this.days,
    required this.today,
  });
  final List<UsageRecord> records;
  final int days;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final dates = [
      for (var i = days - 1; i >= 0; i--)
        DateTime(today.year, today.month, today.day - i),
    ];
    final totals = [for (final date in dates) usageOn(records, dayKey(date))];
    final peak = totals.fold(0, (max, usage) => usage.total > max ? usage.total : max);
    final small = Theme.of(context).textTheme.bodySmall?.copyWith(
      fontSize: 11,
      fontFeatures: numFeatures,
    );
    String label(DateTime date) =>
        '${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}';
    const plotHeight = 110.0;
    return Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(
            '每日用量',
            icon: Icons.bar_chart_rounded,
            trailing: Text(
              '${context.tr('峰值')} ${compactTokens(peak)}',
              style: small,
            ),
          ),
          SizedBox(
            height: plotHeight,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < dates.length; i++)
                  Expanded(
                    child: Tooltip(
                      message:
                          '${label(dates[i])} · ${groupedTokens(totals[i].total)} tokens',
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: days > 7 ? 1.5 : 6,
                        ),
                        child: _DayColumn(
                          key: ValueKey('usage-day-${dayKey(dates[i])}'),
                          usage: totals[i],
                          height: peak == 0
                              ? 0
                              : plotHeight * totals[i].total / peak,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          if (days <= 7)
            Row(
              children: [
                for (final date in dates)
                  Expanded(
                    child: Text(
                      label(date),
                      textAlign: TextAlign.center,
                      style: small,
                    ),
                  ),
              ],
            )
          else
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(label(dates.first), style: small),
                Text(label(dates.last), style: small),
              ],
            ),
        ],
      ),
    );
  }
}

class _DayColumn extends StatelessWidget {
  const _DayColumn({super.key, required this.usage, required this.height});
  final TokenUsage usage;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (usage.total == 0 || height <= 0) {
      return Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          height: 2,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      );
    }
    // Output on top, uncached in the middle, cached input at the base.
    final parts = [
      (usage.output, usageOutputColor),
      (usage.uncached, usageUncachedColor),
      (usage.cached, usageCachedColor),
    ];
    return Align(
      alignment: Alignment.bottomCenter,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: height.clamp(2, double.infinity)),
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeOutCubic,
        builder: (context, value, _) => ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
          child: SizedBox(
            height: value,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (part, color) in parts)
                  if (part > 0)
                    Expanded(
                      flex: (part * 10000 / usage.total).round().clamp(1, 10000),
                      child: ColoredBox(color: color),
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ModelUsage extends StatelessWidget {
  const _ModelUsage({required this.model, required this.usage});
  final String model;
  final TokenUsage usage;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    Widget stat(String label, int value, Color color) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox.square(
          dimension: 6,
          child: DecoratedBox(
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          '${context.tr(label)} ${compactTokens(value)}',
          style: small?.copyWith(fontFeatures: numFeatures),
        ),
      ],
    );
    return Tile(
      key: ValueKey('usage-model-$model'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  model,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                compactTokens(usage.total),
                style: numStyle(15, color: ink),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '${context.tr('输入')} ${groupedTokens(usage.input)} · '
            '${context.tr('输出')} ${groupedTokens(usage.output)} · '
            '${usage.requests} ${context.tr('次请求')}',
            style: small?.copyWith(fontFeatures: numFeatures),
          ),
          const SizedBox(height: 10),
          UsageBar(usage: usage),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              stat('缓存', usage.cached, usageCachedColor),
              stat('未缓存', usage.uncached, usageUncachedColor),
              stat('输出', usage.output, usageOutputColor),
            ],
          ),
        ],
      ),
    );
  }
}
