import 'package:chatalorie/models.dart';
import 'package:chatalorie/nutrition.dart';
import 'package:chatalorie/store.dart';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';

NutritionProfile profile({
  Set<int> highDays = const {},
  double? manualCalories,
  IntakePlan? plan,
  Map<int, IntakeOverride> customDays = const {},
}) => NutritionProfile(
  male: true,
  age: 29,
  kg: 70,
  cm: 173,
  activity: Activity.active,
  goal: FitnessGoal.lose,
  highDays: highDays,
  manualCalories: manualCalories,
  plan: plan,
  customDays: customDays,
);

void main() {
  test(
    'named plans switch the single active schedule without modifying other plans',
    () {
      final intake = IntakePlans.fromLegacy(profile(manualCalories: 2000));
      final weekly = SavedIntakePlan(
        id: 'training',
        name: '训练周',
        targets: [
          IntakeTarget(calories: 2400, carbs: 50, protein: 30, fat: 20),
          for (var day = 2; day <= 7; day++) IntakeTarget(calories: 2000),
        ],
      );
      final saved = intake.save(weekly);
      expect(saved.activeId, intake.activeId);
      final selected = saved.activate(weekly.id);
      final journal = decodeBackup(
        jsonEncode({
          'format': 'chatalorie',
          'version': 1,
          'entries': [],
          'messages': [],
          'goal': 2057,
          'automaticCalories': 2000,
          'intakePlans': selected.toJson(),
        }),
      );
      expect(journal.intakePlans!.active.name, '训练周');
      expect(journal.intakePlans!.plans.length, 2);
      final monday = journal.nutritionOn('2026-11-23')!;
      expect(monday.calories, 2400);
      expect(monday.carbs, 300);
      expect(monday.protein, 180);
      expect(monday.fat, closeTo(53.333, 0.001));
      expect(journal.nutritionOn('2026-11-24')!.calories, 2000);
      expect(() => IntakeTarget(carbs: 60), throwsFormatException);
      final removed = selected.remove(weekly.id);
      expect(removed.plans.length, 1);
      expect(removed.activeId, intake.activeId);
      expect(() => removed.remove(removed.activeId), throwsFormatException);
    },
  );

  test(
    'legacy cycling migrates to a named weekly plan with equivalent targets',
    () {
      final legacy = profile(manualCalories: 2000, highDays: {1, 3, 5});
      final migrated = IntakePlans.fromLegacy(legacy).active;
      expect(migrated.isWeekly, isTrue);
      for (var day = 1; day <= 7; day++) {
        final before = legacy.forDay(day);
        final after = migrated.targetOn(day).resolve(2000);
        expect(after.calories, before.calories);
        expect(after.carbs, closeTo(before.carbs, 0.001));
        expect(after.protein, closeTo(before.protein, 0.001));
        expect(after.fat, closeTo(before.fat, 0.001));
      }
    },
  );
  test('Mifflin–St Jeor and goal factor determine automatic energy', () {
    final value = profile();
    expect(value.restingCalories, 1641.25);
    expect(value.averageCalories, (1641.25 * 1.55 * 0.9).roundToDouble());
    expect(profile(manualCalories: 2100).averageCalories, 2100);
  });

  test(
    'cycling shifts carbs without changing weekly energy or protein and fat',
    () {
      for (var count = 1; count < 7; count++) {
        final value = profile(
          highDays: {for (var day = 1; day <= count; day++) day},
        );
        final days = [for (var day = 1; day <= 7; day++) value.forDay(day)];
        expect(days.first.highCarb, isTrue);
        expect(days.last.highCarb, isFalse);
        expect(days.first.carbs, greaterThan(days.last.carbs));
        expect(
          days.fold<double>(0, (sum, day) => sum + day.calories),
          closeTo(value.averageCalories * 7, 0.0001),
        );
        for (final day in days) {
          expect(day.protein, days.first.protein);
          expect(day.fat, days.first.fat);
          expect(
            day.calories,
            closeTo(4 * day.protein + 4 * day.carbs + 9 * day.fat, 0.0001),
          );
        }
      }
    },
  );

  test('low baseline disables cycling and settings round trip', () {
    final value = profile(manualCalories: 1200, highDays: {1, 3, 5});
    final copy = NutritionProfile.fromJson(value.toJson());
    expect(copy.highDays, {1, 3, 5});
    expect(copy.forDay(1).highCarb, isNull);
    expect(copy.forDay(7).calories, 1200);
  });

  test('older nutrition backups infer their plan from high days', () {
    for (final days in [
      <int>{},
      {1, 3, 5},
    ]) {
      final json = profile(highDays: days).toJson()
        ..remove('plan')
        ..remove('customDays');
      final restored = NutritionProfile.fromJson(json);
      expect(
        restored.plan,
        days.isEmpty ? IntakePlan.fixed : IntakePlan.carbCycle,
      );
      expect(
        restored.forDay(1).calories,
        profile(highDays: days).forDay(1).calories,
      );
    }
  });

  test(
    'training and rest days scale macros and keep the weekly calorie budget',
    () {
      final value = profile(plan: IntakePlan.trainingRest, highDays: {2, 4, 6});
      final training = value.forDay(2);
      final rest = value.forDay(1);
      expect(training.trainingDay, isTrue);
      expect(rest.trainingDay, isFalse);
      expect(training.calories, greaterThan(rest.calories));
      expect(training.protein, greaterThan(rest.protein));
      expect(training.fat, greaterThan(rest.fat));
      expect(
        3 * training.calories + 4 * rest.calories,
        closeTo(7 * value.averageCalories, 0.0001),
      );
    },
  );

  test(
    'custom days use overrides and automatic values, including after export',
    () {
      final value = profile(
        plan: IntakePlan.custom,
        manualCalories: 2000,
        customDays: {
          1: const IntakeOverride(calories: 2400, protein: 140),
          6: const IntakeOverride(protein: 140, carbs: 220, fat: 60),
        },
      );
      final restored = NutritionProfile.fromJson(value.toJson());
      final monday = restored.forDay(1);
      expect(monday.calories, 2400);
      expect(monday.protein, 140);
      expect(
        4 * monday.protein + 4 * monday.carbs + 9 * monday.fat,
        closeTo(2400, 0.001),
      );
      expect(restored.forDay(6).calories, 1980);
      expect(restored.forDay(7).calories, 2000);
      expect(
        restored.averageCalories,
        closeTo((2400 + 1980 + 5 * 2000) / 7, 0.001),
      );
      final journal = Journal(nutrition: restored);
      expect(journal.nutritionOn('2026-11-23')?.calories, 2400);
      expect(journal.nutritionOn('2026-11-24')?.calories, 2000);
    },
  );

  test('an inconsistent custom calorie and macro target is rejected', () {
    expect(
      () => profile(
        plan: IntakePlan.custom,
        customDays: {
          3: const IntakeOverride(
            calories: 2000,
            protein: 80,
            carbs: 160,
            fat: 45,
          ),
        },
      ),
      throwsFormatException,
    );
  });

  test('older messages remain in one thread and new threads stay separate', () {
    final old = Message.fromJson({'id': 'old', 'role': 'user', 'text': '旧记录'});
    const next = Message('new', 'user', '看下今天', thread: 'second');
    final journal = Journal(messages: [old, next]);
    expect(journal.conversation(legacyThread), [old]);
    expect(journal.conversations, {legacyThread: '旧记录', 'second': '看下今天'});
    expect(Message.fromJson(next.toJson()).thread, 'second');
  });
}
