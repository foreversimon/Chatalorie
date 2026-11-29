import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'calorie_trend.dart';
import 'chat.dart';
import 'intake_plans.dart';
import 'language.dart';
import 'models.dart';
import 'motion.dart';
import 'onboarding.dart';
import 'packs.dart';
import 'records.dart';
import 'settings.dart';
import 'state.dart';
import 'style.dart';
import 'token_usage.dart';
import 'usage_page.dart';

Future<T?> pushPage<T>(
  BuildContext context,
  Widget page, {
  BuildContext? sourceContext,
  Color sourceColor = panel,
  double sourceRadius = 22,
}) => Navigator.of(context).push<T>(
  ExpandCardRoute<T>(
    builder: (_) => page,
    sourceRect: rectOf(sourceContext),
    sourceColor: sourceColor,
    destinationColor: canvas,
    sourceRadius: sourceRadius,
  ),
);

void openChat(
  BuildContext context, {
  bool camera = false,
  BuildContext? sourceContext,
  double sourceRadius = 22,
}) => pushPage<void>(
  context,
  ChatScreen(startCamera: camera),
  sourceContext: sourceContext,
  sourceColor: panel,
  sourceRadius: sourceRadius,
);

void openRecords(
  BuildContext context, {
  BuildContext? sourceContext,
  Color sourceColor = panel,
}) => pushPage<void>(
  context,
  const AppPage(title: '记录与趋势', child: RecordsPage()),
  sourceContext: sourceContext,
  sourceColor: sourceColor,
);

void openPlans(BuildContext context, {BuildContext? sourceContext}) =>
    pushPage<void>(
      context,
      const IntakePlansPage(),
      sourceContext: sourceContext,
      sourceColor: panel,
      sourceRadius: 18,
    );

void openUsage(BuildContext context, {BuildContext? sourceContext}) =>
    pushPage<void>(
      context,
      const AppPage(title: '用量', child: UsagePage()),
      sourceContext: sourceContext,
      sourceColor: panel,
      sourceRadius: 18,
    );

void openProfile(BuildContext context, {BuildContext? sourceContext}) =>
    pushPage<void>(
      context,
      const AppPage(title: '身体资料', child: BodyProfilePage()),
      sourceContext: sourceContext,
      sourceColor: panel,
      sourceRadius: 18,
    );

void openPacks(BuildContext context, {BuildContext? sourceContext}) =>
    pushPage<void>(
      context,
      const AppPage(title: '数据包', child: PacksPage()),
      sourceContext: sourceContext,
      sourceColor: panel,
      sourceRadius: 18,
    );

void openSettings(BuildContext context, {BuildContext? sourceContext}) =>
    pushPage<void>(
      context,
      Builder(
        builder: (context) => AppPage(
          title: '设置',
          child: const SettingsPage(),
        ),
      ),
      sourceContext: sourceContext,
      sourceColor: panel,
      sourceRadius: 20,
    );

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(journalProvider);
    final journal = state.valueOrNull ?? const Journal();
    final installed = ref.watch(packsProvider).valueOrNull?.length ?? 0;
    final compact = MediaQuery.sizeOf(context).width < compactPhoneWidth;
    final gap = compact ? 10.0 : 12.0;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, viewport) {
            final wide = viewport.maxWidth >= 720;
            final chat = _ChatCard(journal: journal);
            final trend = _TrendCard(journal: journal);
            final activePlan = journal.availableIntakePlans.active;
            final todayUsage = usageOn(
              ref.watch(usageProvider).valueOrNull ?? const [],
              dayKey(DateTime.now()),
            );
            final quickItems = [
              _QuickItem(
                key: const ValueKey('home-plans'),
                title: '方案',
                subtitle: activePlan.name,
                number: '${journal.goal.round()}',
                unit: 'kcal',
                icon: Icons.calendar_today_outlined,
                onTap: (cardContext) =>
                    openPlans(context, sourceContext: cardContext),
              ),
              _QuickItem(
                key: const ValueKey('home-profile'),
                title: '资料',
                number: _latestWeight(journal) == null
                    ? '未填写'
                    : amount(_latestWeight(journal)!),
                unit: _latestWeight(journal) == null ? null : 'kg',
                icon: Icons.person_outline_rounded,
                onTap: (cardContext) =>
                    openProfile(context, sourceContext: cardContext),
              ),
              _QuickItem(
                key: const ValueKey('home-packs'),
                title: '数据',
                number: '$installed/${dataPacks.length}',
                icon: Icons.layers_outlined,
                onTap: (cardContext) =>
                    openPacks(context, sourceContext: cardContext),
              ),
              _QuickItem(
                key: const ValueKey('home-usage'),
                title: '用量',
                subtitle: context.tr('今日'),
                number: '${compactTokens(todayUsage.total)} tokens',
                icon: Icons.data_usage_rounded,
                onTap: (cardContext) =>
                    openUsage(context, sourceContext: cardContext),
              ),
            ];

            return RefreshIndicator(
              color: accent,
              backgroundColor: panel,
              onRefresh: () async {
                ref.invalidate(journalProvider);
                ref.invalidate(packsProvider);
                ref.invalidate(usageProvider);
                await ref
                    .read(journalProvider.future)
                    .catchError((_) => const Journal());
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                padding: EdgeInsets.fromLTRB(
                  compact ? 14 : 18,
                  10,
                  compact ? 14 : 18,
                  28 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1000),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(2, 4, 0, 18),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      AppText(
                                        _greeting(),
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(letterSpacing: 0.2),
                                      ),
                                      const SizedBox(height: 2),
                                      AppText(
                                        'Chatalorie',
                                        style: Theme.of(context)
                                            .textTheme
                                            .headlineSmall
                                            ?.copyWith(letterSpacing: -0.5),
                                      ),
                                    ],
                                  ),
                                ),
                                Builder(
                                  builder: (buttonContext) => CircleButton(
                                    icon: Icons.settings_outlined,
                                    tooltip: '设置',
                                    size: 40,
                                    onPressed: () => openSettings(
                                      context,
                                      sourceContext: buttonContext,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (state.hasError)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: TextButton(
                                onPressed: () =>
                                    ref.invalidate(journalProvider),
                                child: const AppText('本地记录读取失败，点击重试'),
                              ),
                            ),
                          if (wide) ...[
                            IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(child: chat),
                                  SizedBox(width: gap),
                                  Expanded(child: trend),
                                ],
                              ),
                            ),
                            SizedBox(height: gap),
                            _QuickGroup(items: quickItems, horizontal: true),
                          ] else ...[
                            chat,
                            SizedBox(height: gap),
                            trend,
                            SizedBox(height: gap),
                            _QuickGroup(items: quickItems, horizontal: false),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

String _greeting() {
  final hour = DateTime.now().hour;
  if (hour < 5) return '夜深了，早点休息';
  if (hour < 11) return '早上好';
  if (hour < 14) return '中午好';
  if (hour < 18) return '下午好';
  return '晚上好';
}

double? _latestWeight(Journal journal) {
  final weights =
      journal.entries.where((entry) => entry.kind == 'weight').toList()
        ..sort((a, b) => b.day.compareTo(a.day));
  return weights.isEmpty ? journal.nutrition?.kg : weights.first.kg;
}

/// Clean dark surface card with restrained border and optional subtle top tint.
class _HomeCard extends StatelessWidget {
  const _HomeCard({
    super.key,
    required this.child,
    required this.onTap,
    this.padding = const EdgeInsets.all(20),
    this.radius = 22,
    this.topTint,
  });

  final Widget child;
  final void Function(BuildContext cardContext) onTap;
  final EdgeInsets padding;
  final double radius;
  final Color? topTint;

  @override
  Widget build(BuildContext context) => Builder(
    builder: (cardContext) => Pressable(
      onTap: () => onTap(cardContext),
      scale: 0.985,
      child: Container(
        decoration: BoxDecoration(
          color: panel,
          borderRadius: BorderRadius.circular(radius),
          gradient: topTint == null
              ? null
              : LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.55],
                  colors: [
                    Color.alphaBlend(topTint!.withValues(alpha: 0.07), panel),
                    panel,
                  ],
                ),
          border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: padding, child: child),
      ),
    ),
  );
}

class _ChatCard extends StatelessWidget {
  const _ChatCard({required this.journal});
  final Journal journal;

  @override
  Widget build(BuildContext context) {
    final day = dayKey(DateTime.now());
    final meals = journal
        .on(day)
        .where((entry) => entry.kind == 'meal')
        .toList();
    final total = journal.kcalOn(day);
    final target = journal.nutritionOn(day);
    final goal = target?.calories ?? journal.goal;
    final ratio = goal <= 0 ? 0.0 : total / goal;
    final overGoal = total > goal;
    final statusColor = overGoal ? amber : accent;
    double macro(String key) =>
        meals.fold(0.0, (sum, meal) => sum + meal.macro(key));
    final percentages = macroEnergyPercentages(
      meals.expand((meal) => meal.foods),
    );
    const nutrients = [
      (key: 'protein', letter: 'P', label: '蛋白质', color: proteinColor),
      (key: 'carbs', letter: 'C', label: '碳水', color: carbsColor),
      (key: 'fat', letter: 'F', label: '脂肪', color: fatColor),
    ];
    final compact = MediaQuery.sizeOf(context).width < compactPhoneWidth;
    final small = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(fontFeatures: numFeatures);

    return _HomeCard(
      key: const ValueKey('home-chat'),
      topTint: statusColor,
      padding: EdgeInsets.all(compact ? 16 : 20),
      onTap: (cardContext) => openChat(context, sourceContext: cardContext),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppText('对话', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(
                    color: statusColor.withValues(alpha: 0.22),
                  ),
                ),
                child: Text(
                  '${(ratio * 100).round()}%',
                  style: numStyle(
                    11.5,
                    color: statusColor,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
              const Spacer(),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: muted.withValues(alpha: 0.65),
              ),
            ],
          ),
          SizedBox(height: compact ? 18 : 22),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                total.round().toString(),
                style: numStyle(
                  compact ? 40 : 46,
                  color: overGoal ? amber : ink,
                ).copyWith(letterSpacing: -1.4, height: 1.0),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '/ ${goal.round()} kcal',
                  style: numStyle(14, color: muted, weight: FontWeight.w500),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: SizedBox(
              key: const ValueKey('home-pcf-bar'),
              height: 5,
              child: ColoredBox(
                color: Colors.white.withValues(alpha: 0.06),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final nutrient in nutrients)
                      if (percentages[nutrient.key] case final percent?
                          when percent > 0)
                        Expanded(
                          flex: (percent * 100).round().clamp(1, 10000),
                          child: ColoredBox(color: nutrient.color),
                        ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final nutrient in nutrients)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox.square(
                      dimension: 6,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: nutrient.color,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '${nutrient.letter} ${macro(nutrient.key).round()}g',
                      semanticsLabel:
                          '${context.tr(nutrient.label)} ${macro(nutrient.key).round()}g',
                      style: small?.copyWith(
                        color: ink.withValues(alpha: 0.82),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: raised,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.05),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 15,
                        color: muted.withValues(alpha: 0.85),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: AppText(
                          '拍照或说一句，就能记下这一餐',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Builder(
                builder: (buttonContext) => CircleButton(
                  icon: Icons.photo_camera_rounded,
                  tooltip: '拍照记录',
                  size: 44,
                  color: accent,
                  foreground: onAccent,
                  onPressed: () => openChat(
                    context,
                    camera: true,
                    sourceContext: buttonContext,
                    sourceRadius: 22,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TrendCard extends StatelessWidget {
  const _TrendCard({required this.journal});
  final Journal journal;

  @override
  Widget build(BuildContext context) {
    final days = calorieTrendWeek(journal, DateTime.now());
    final logged = days.map((day) => day.intake).whereType<double>().toList();
    final average = logged.isEmpty
        ? null
        : logged.reduce((a, b) => a + b) / logged.length;
    final weights =
        journal.entries.where((entry) => entry.kind == 'weight').toList()
          ..sort((a, b) => b.day.compareTo(a.day));
    final latest = weights.firstOrNull;
    final previous = weights
        .where((entry) => entry.day != latest?.day)
        .firstOrNull;
    final delta = latest == null || previous == null
        ? null
        : latest.kg - previous.kg;
    final compact = MediaQuery.sizeOf(context).width < compactPhoneWidth;
    final small = Theme.of(context).textTheme.bodySmall;

    return _HomeCard(
      key: const ValueKey('home-trend'),
      padding: EdgeInsets.all(compact ? 16 : 20),
      onTap: (cardContext) => openRecords(
        context,
        sourceContext: cardContext,
        sourceColor: panel,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppText('趋势', style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              Text(
                '${context.tr('今日目标')} ${days.last.goal.round()}',
                style: small?.copyWith(fontFeatures: numFeatures),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: muted.withValues(alpha: 0.65),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AppText('7日均', style: small),
              Text(
                average == null ? '—' : '${average.round()} kcal',
                style: numStyle(13.5, color: ink, weight: FontWeight.w600),
              ),
              if (latest != null) ...[
                Text('·', style: small),
                Text(
                  '${amount(latest.kg)}kg',
                  style: numStyle(13.5, color: ink, weight: FontWeight.w500),
                ),
              ],
              if (delta != null)
                Text(
                  '(${delta > 0 ? '+' : ''}${delta.toStringAsFixed(1)})',
                  style: numStyle(
                    12.5,
                    color: delta <= 0 ? accent : amber,
                    weight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          CalorieTrendChart(days: days, compact: true),
        ],
      ),
    );
  }
}

class _QuickItem {
  const _QuickItem({
    required this.key,
    required this.title,
    required this.number,
    this.unit,
    this.subtitle,
    required this.icon,
    required this.onTap,
  });

  final Key key;
  final String title;
  final String number;
  final String? unit;
  final String? subtitle;
  final IconData icon;
  final void Function(BuildContext cardContext) onTap;
}

class _QuickGroup extends StatelessWidget {
  const _QuickGroup({required this.items, required this.horizontal});

  final List<_QuickItem> items;
  final bool horizontal;

  @override
  Widget build(BuildContext context) {
    final divider = Colors.white.withValues(alpha: 0.055);
    return Container(
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      clipBehavior: Clip.antiAlias,
      child: horizontal
          ? IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < items.length; i++) ...[
                    if (i > 0) Container(width: 1, color: divider),
                    Expanded(child: _QuickRow(item: items[i], stacked: true)),
                  ],
                ],
              ),
            )
          : Column(
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0)
                    Padding(
                      padding: const EdgeInsets.only(left: 50, right: 16),
                      child: Container(height: 1, color: divider),
                    ),
                  _QuickRow(item: items[i], stacked: false),
                ],
              ],
            ),
    );
  }
}

class _QuickRow extends StatelessWidget {
  const _QuickRow({required this.item, required this.stacked});

  final _QuickItem item;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final valueWidget = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        AppText(
          item.number,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: numStyle(14.5, color: ink, weight: FontWeight.w600),
        ),
        if (item.unit != null) ...[
          const SizedBox(width: 3),
          Text(
            item.unit!,
            style: numStyle(11.5, color: muted, weight: FontWeight.w500),
          ),
        ],
      ],
    );

    return Builder(
      key: item.key,
      builder: (rowContext) => Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => item.onTap(rowContext),
          highlightColor: Colors.white.withValues(alpha: 0.03),
          splashColor: Colors.white.withValues(alpha: 0.04),
          child: stacked
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            item.icon,
                            size: 16,
                            color: muted.withValues(alpha: 0.85),
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: AppText(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14,
                                  ),
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 16,
                            color: muted.withValues(alpha: 0.4),
                          ),
                        ],
                      ),
                      if (item.subtitle != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          item.subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(fontSize: 11.5),
                        ),
                      ],
                      const SizedBox(height: 10),
                      valueWidget,
                    ],
                  ),
                )
              : SizedBox(
                  height: 52,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 22,
                          child: Icon(
                            item.icon,
                            size: 18,
                            color: muted.withValues(alpha: 0.88),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Row(
                            children: [
                              AppText(
                                item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14.5,
                                    ),
                              ),
                              if (item.subtitle != null) ...[
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    item.subtitle!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          fontSize: 12.5,
                                          color: muted.withValues(alpha: 0.78),
                                        ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        valueWidget,
                        const SizedBox(width: 6),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 17,
                          color: muted.withValues(alpha: 0.38),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
