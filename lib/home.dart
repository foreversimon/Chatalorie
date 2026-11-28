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
  double sourceRadius = 28,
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
  double sourceRadius = 28,
}) => pushPage<void>(
  context,
  ChatScreen(startCamera: camera),
  sourceContext: sourceContext,
  sourceColor: const Color(0xFF12322A),
  sourceRadius: sourceRadius,
);

void openRecords(
  BuildContext context, {
  BuildContext? sourceContext,
  Color sourceColor = const Color(0xFF2D1620),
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
      sourceColor: const Color(0xFF102C21),
    );

void openUsage(BuildContext context, {BuildContext? sourceContext}) =>
    pushPage<void>(
      context,
      const AppPage(title: '用量', child: UsagePage()),
      sourceContext: sourceContext,
      sourceColor: const Color(0xFF122838),
    );

void openProfile(BuildContext context, {BuildContext? sourceContext}) =>
    pushPage<void>(
      context,
      const AppPage(title: '身体资料', child: BodyProfilePage()),
      sourceContext: sourceContext,
      sourceColor: const Color(0xFF2D200C),
    );

void openPacks(BuildContext context, {BuildContext? sourceContext}) =>
    pushPage<void>(
      context,
      const AppPage(title: '数据包', child: PacksPage()),
      sourceContext: sourceContext,
      sourceColor: const Color(0xFF1D2422),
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
      sourceRadius: 22,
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
            final tiles = [
              _MiniCard(
                key: const ValueKey('home-usage'),
                title: '用量',
                subtitle: context.tr('今日'),
                value: '${compactTokens(todayUsage.total)} tokens',
                colors: const [Color(0xFF15304A), Color(0xFF0D1C2B)],
                tint: sky,
                icon: Icons.data_usage_rounded,
                onTap: (cardContext) =>
                    openUsage(context, sourceContext: cardContext),
              ),
              _MiniCard(
                key: const ValueKey('home-plans'),
                title: '方案',
                subtitle: activePlan.name,
                value: '${journal.goal.round()} kcal',
                colors: const [Color(0xFF14382A), Color(0xFF0C2018)],
                tint: const Color(0xFF8FE8BD),
                icon: Icons.tune_rounded,
                onTap: (cardContext) =>
                    openPlans(context, sourceContext: cardContext),
              ),
              _MiniCard(
                key: const ValueKey('home-profile'),
                title: '资料',
                value: _latestWeight(journal) == null
                    ? '未填写'
                    : '${amount(_latestWeight(journal)!)} kg',
                colors: const [Color(0xFF3C2A10), Color(0xFF22190A)],
                tint: amber,
                icon: Icons.person_rounded,
                onTap: (cardContext) =>
                    openProfile(context, sourceContext: cardContext),
              ),
              _MiniCard(
                key: const ValueKey('home-packs'),
                title: '数据',
                value: '$installed/${dataPacks.length}',
                colors: const [Color(0xFF242D2B), Color(0xFF161C1B)],
                tint: const Color(0xFFB7C4BF),
                icon: Icons.layers_rounded,
                onTap: (cardContext) =>
                    openPacks(context, sourceContext: cardContext),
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
                  compact ? 12 : 16,
                  8,
                  compact ? 12 : 16,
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
                            padding: const EdgeInsets.fromLTRB(4, 4, 0, 14),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      AppText(
                                        _greeting(),
                                        style: Theme.of(
                                          context,
                                        ).textTheme.bodySmall,
                                      ),
                                      const SizedBox(height: 2),
                                      AppText(
                                        'Chatalorie',
                                        style: Theme.of(
                                          context,
                                        ).textTheme.headlineSmall,
                                      ),
                                    ],
                                  ),
                                ),
                                Builder(
                                  builder: (buttonContext) => CircleButton(
                                    icon: Icons.settings_rounded,
                                    tooltip: '设置',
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
                            Row(
                              children: [
                                for (var i = 0; i < tiles.length; i++) ...[
                                  if (i > 0) SizedBox(width: gap),
                                  Expanded(child: tiles[i]),
                                ],
                              ],
                            ),
                          ] else ...[
                            chat,
                            SizedBox(height: gap),
                            trend,
                            SizedBox(height: gap),
                            for (var row = 0; row < 2; row++) ...[
                              if (row > 0) SizedBox(height: gap),
                              Row(
                                children: [
                                  Expanded(child: tiles[row * 2]),
                                  SizedBox(width: gap),
                                  Expanded(child: tiles[row * 2 + 1]),
                                ],
                              ),
                            ],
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

/// A tappable gradient card that passes its own context for expand-out routing.
class _GlowCard extends StatelessWidget {
  const _GlowCard({
    super.key,
    required this.colors,
    required this.child,
    required this.onTap,
    this.height,
    this.padding = const EdgeInsets.all(18),
  });
  final List<Color> colors;
  final Widget child;
  final void Function(BuildContext cardContext) onTap;
  final double? height;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Builder(
    builder: (cardContext) => Pressable(
      onTap: () => onTap(cardContext),
      scale: 0.98,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: colors,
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

    return _GlowCard(
      key: const ValueKey('home-chat'),
      colors: const [Color(0xFF16453A), Color(0xFF0F2520), Color(0xFF0C1A17)],
      onTap: (cardContext) => openChat(context, sourceContext: cardContext),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          const Positioned(
            right: 4,
            top: -2,
            child: _Sparkle(size: 72, color: Color(0xFF2DA87F)),
          ),
          const Positioned(
            right: 70,
            top: 46,
            child: _Sparkle(size: 26, color: Color(0xFF218666)),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  AppText('对话', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: (ratio > 1 ? amber : accent).withValues(
                        alpha: 0.16,
                      ),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '${(ratio * 100).round()}%',
                      style: numStyle(12, color: ratio > 1 ? amber : accent),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              AppText(
                '拍照或说一句，就能记下这一餐',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              SizedBox(height: compact ? 24 : 32),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    total.round().toString(),
                    style: numStyle(
                      compact ? 38 : 44,
                      color: total > goal ? amber : ink,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      '/ ${goal.round()} kcal',
                      style: numStyle(
                        14,
                        color: muted,
                        weight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: SizedBox(
                            key: const ValueKey('home-pcf-bar'),
                            height: 7,
                            child: ColoredBox(
                              color: Colors.white.withValues(alpha: 0.07),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (final nutrient in nutrients)
                                    if (percentages[nutrient.key]
                                        case final percent? when percent > 0)
                                      Expanded(
                                        flex: (percent * 100).round().clamp(
                                          1,
                                          10000,
                                        ),
                                        child: ColoredBox(
                                          color: nutrient.color,
                                        ),
                                      ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 10,
                          runSpacing: 4,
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
                                  const SizedBox(width: 4),
                                  Text(
                                    '${nutrient.letter} ${macro(nutrient.key).round()}g',
                                    semanticsLabel:
                                        '${context.tr(nutrient.label)} ${macro(nutrient.key).round()}g',
                                    style: small?.copyWith(
                                      color: nutrient.color,
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  Builder(
                    builder: (buttonContext) => CircleButton(
                      icon: Icons.photo_camera_rounded,
                      tooltip: '拍照记录',
                      size: 50,
                      color: const Color(0xFF1E5B4B),
                      foreground: ink,
                      onPressed: () => openChat(
                        context,
                        camera: true,
                        sourceContext: buttonContext,
                        sourceRadius: 25,
                      ),
                    ),
                  ),
                ],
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
    final small = Theme.of(context).textTheme.bodySmall;

    return _GlowCard(
      key: const ValueKey('home-trend'),
      colors: const [Color(0xFF2C1B4A), Color(0xFF1B1231), Color(0xFF140E23)],
      onTap: (cardContext) => openRecords(
        context,
        sourceContext: cardContext,
        sourceColor: const Color(0xFF21153B),
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            right: 0,
            top: 0,
            child: Icon(
              Icons.trending_up_rounded,
              size: 46,
              color: violet.withValues(alpha: 0.45),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  AppText('趋势', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      '${context.tr('今日目标')} ${days.last.goal.round()}',
                      style: small,
                    ),
                  ),
                  const SizedBox(width: 46),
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
                    style: numStyle(14),
                  ),
                  if (latest != null)
                    Text(
                      '${amount(latest.kg)}kg',
                      style: numStyle(14, weight: FontWeight.w500),
                    ),
                  if (delta != null)
                    Text(
                      '(${delta > 0 ? '+' : ''}${delta.toStringAsFixed(1)})',
                      style: numStyle(
                        13,
                        color: delta <= 0 ? amber : rose,
                        weight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              CalorieTrendChart(days: days, compact: true),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniCard extends StatelessWidget {
  const _MiniCard({
    super.key,
    required this.title,
    required this.value,
    this.subtitle,
    required this.colors,
    required this.tint,
    required this.icon,
    required this.onTap,
  });
  final String title;
  final String value;
  final String? subtitle;
  final List<Color> colors;
  final Color tint;
  final IconData icon;
  final void Function(BuildContext cardContext) onTap;

  @override
  Widget build(BuildContext context) => _GlowCard(
    colors: colors,
    onTap: onTap,
    height: 132,
    padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          right: -14,
          bottom: -22,
          child: Icon(icon, size: 80, color: tint.withValues(alpha: 0.2)),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppText(
              title,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontSize: 17),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 3),
              Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: tint.withValues(alpha: 0.65),
                  fontSize: 11.5,
                ),
              ),
            ],
            const Spacer(),
            AppText(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: numStyle(13.5, color: tint, weight: FontWeight.w600),
            ),
          ],
        ),
      ],
    ),
  );
}

/// Crisp geometric four-pointed sparkle without runtime blur filters.
class _Sparkle extends StatelessWidget {
  const _Sparkle({required this.size, required this.color});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _SparklePainter(color));
}

class _SparklePainter extends CustomPainter {
  _SparklePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final pinch = r * 0.16;
    final path = Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx + pinch, c.dy - pinch, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx + pinch, c.dy + pinch, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx - pinch, c.dy + pinch, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx - pinch, c.dy - pinch, c.dx, c.dy - r)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: 0.55),
            color.withValues(alpha: 0.12),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
  }

  @override
  bool shouldRepaint(covariant _SparklePainter oldDelegate) =>
      oldDelegate.color != color;
}
