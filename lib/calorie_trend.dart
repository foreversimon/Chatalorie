import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'language.dart';
import 'models.dart';
import 'style.dart';

typedef CalorieTrendDay = ({String date, double? intake, double goal});

List<CalorieTrendDay> calorieTrendWeek(Journal journal, DateTime end) => [
  for (var i = 6; i >= 0; i--)
    _trendDay(journal, dayKey(DateTime(end.year, end.month, end.day - i))),
];

CalorieTrendDay _trendDay(Journal journal, String date) => (
  date: date,
  intake: journal.on(date).any((entry) => entry.kind == 'meal')
      ? journal.kcalOn(date)
      : null,
  goal: journal.nutritionOn(date)?.calories ?? journal.goal,
);

class CalorieTrendChart extends StatelessWidget {
  const CalorieTrendChart({
    super.key,
    required this.days,
    this.compact = false,
  });

  final List<CalorieTrendDay> days;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final plotHeight = compact ? 76.0 : 152.0;
    final peak =
        days.fold(1.0, (max, day) {
          return math.max(max, math.max(day.goal, day.intake ?? 0));
        }) *
        1.1;
    double heightFor(double kcal) => plotHeight * (math.max(0.0, kcal) / peak);
    final label = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(fontSize: 10.5, fontFeatures: numFeatures);

    return LayoutBuilder(
      builder: (context, constraints) {
        final barWidth = math.min(
          constraints.maxWidth / days.length * 0.42,
          compact ? 18.0 : 22.0,
        );
        Widget labels(Widget Function(CalorieTrendDay, bool) buildLabel) => Row(
          children: [
            for (final day in days)
              Expanded(child: buildLabel(day, compact && day == days.last)),
          ],
        );
        String dateLabel(CalorieTrendDay day) =>
            day.date.substring(5).replaceFirst('-', '/');

        return Column(
          children: [
            labels((day, today) {
              final hasIntake = day.intake != null;
              final overGoal = hasIntake && day.intake! > day.goal;
              return Text(
                day.intake?.round().toString() ?? '—',
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.clip,
                style: today
                    ? label?.copyWith(
                        color: overGoal ? amber : accent,
                        fontWeight: FontWeight.w700,
                      )
                    : hasIntake
                    ? label?.copyWith(color: ink.withValues(alpha: 0.72))
                    : label?.copyWith(color: muted.withValues(alpha: 0.4)),
              );
            }),
            const SizedBox(height: 8),
            SizedBox(
              key: const ValueKey('trend-plot'),
              height: plotHeight,
              child: Stack(
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      height: 1,
                      color: Colors.white.withValues(alpha: 0.06),
                    ),
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final day in days)
                        Expanded(
                          child: Tooltip(
                            message:
                                '${dateLabel(day)} ${context.tr('当日目标')} ${day.goal.round()} kcal',
                            child: Stack(
                              alignment: Alignment.bottomCenter,
                              children: [
                                if (day.intake case final intake?
                                    when intake > 0)
                                  Positioned(
                                    bottom: 0,
                                    child: DecoratedBox(
                                      key: ValueKey('trend-intake-${day.date}'),
                                      decoration: BoxDecoration(
                                        borderRadius:
                                            const BorderRadius.vertical(
                                              top: Radius.circular(5),
                                              bottom: Radius.circular(2),
                                            ),
                                        color: compact
                                            ? (day == days.last
                                                  ? (intake > day.goal
                                                        ? amber
                                                        : accent)
                                                  : Colors.white.withValues(
                                                      alpha: 0.22,
                                                    ))
                                            : (intake > day.goal
                                                  ? amber
                                                  : accent),
                                      ),
                                      child: SizedBox(
                                        width: barWidth,
                                        height: heightFor(intake),
                                      ),
                                    ),
                                  ),
                                Positioned(
                                  bottom: math.max(
                                    0.0,
                                    heightFor(day.goal) - 0.5,
                                  ),
                                  child: CustomPaint(
                                    key: ValueKey('trend-target-${day.date}'),
                                    size: Size(barWidth * 1.4, 1),
                                    painter: const _TargetDashes(),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            labels(
              (day, today) => Text(
                today ? context.tr('今天') : dateLabel(day),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.clip,
                style: today
                    ? label?.copyWith(color: ink, fontWeight: FontWeight.w700)
                    : label?.copyWith(color: muted.withValues(alpha: 0.8)),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _TargetDashes extends CustomPainter {
  const _TargetDashes();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.white.withValues(alpha: 0.18);
    for (var x = 0.0; x < size.width; x += 5) {
      canvas.drawRect(
        Rect.fromLTRB(x, 0, math.min(x + 2.5, size.width), 1),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TargetDashes oldDelegate) => false;
}
