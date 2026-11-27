import 'dart:math' as math;

enum FitnessGoal { lose, maintain, gain }

enum IntakePlan {
  fixed('每日固定'),
  carbCycle('碳循环'),
  trainingRest('训练日 / 休息日'),
  custom('自定义');

  const IntakePlan(this.label);
  final String label;

  bool get usesDayGroups => this == carbCycle || this == trainingRest;
}

enum Activity {
  mostlySeated(1.2, '大多坐着，较少运动'),
  lightlyActive(1.375, '日常有走动，每周轻度运动 1–3 天'),
  active(1.55, '每周中等强度运动约 3–5 天'),
  veryActive(1.725, '体力工作或几乎每天高强度训练');

  const Activity(this.factor, this.label);
  final double factor;
  final String label;
}

extension FitnessGoalLabel on FitnessGoal {
  String get label => switch (this) {
    FitnessGoal.lose => '减脂',
    FitnessGoal.maintain => '维持',
    FitnessGoal.gain => '增肌',
  };
}

class NutritionProfile {
  NutritionProfile({
    required this.male,
    required this.age,
    required this.kg,
    required this.cm,
    required this.activity,
    required this.goal,
    this.bodyFat,
    this.targetBodyFat,
    Set<int> highDays = const {},
    this.manualCalories,
    IntakePlan? plan,
    Map<int, IntakeOverride> customDays = const {},
  }) : plan =
           plan ?? (highDays.isEmpty ? IntakePlan.fixed : IntakePlan.carbCycle),
       highDays = Set.unmodifiable(highDays),
       customDays = Map.unmodifiable(customDays) {
    if (age < 18 ||
        age > 100 ||
        !_inRange(kg, 30, 350) ||
        !_inRange(cm, 100, 250) ||
        (bodyFat != null && !_inRange(bodyFat!, 3, 75)) ||
        (targetBodyFat != null && !_inRange(targetBodyFat!, 3, 75)) ||
        (manualCalories != null && !_inRange(manualCalories!, 1200, 10000)) ||
        highDays.length == 7 ||
        highDays.any((day) => day < 1 || day > 7)) {
      throw const FormatException('请检查年龄、身高、体重、体脂和热量');
    }
    if (this.plan.usesDayGroups && highDays.isEmpty) {
      throw const FormatException('请至少选一天');
    }
    for (final day in customDays.keys) {
      if (day < 1 || day > 7) throw const FormatException('请选择有效的星期');
      if (this.plan == IntakePlan.custom) forDay(day);
    }
  }

  final bool male;
  final int age;
  final double kg;
  final double cm;
  final double? bodyFat;
  final double? targetBodyFat;
  final Activity activity;
  final FitnessGoal goal;
  final Set<int> highDays;
  final double? manualCalories;
  final IntakePlan plan;
  final Map<int, IntakeOverride> customDays;

  double get restingCalories =>
      10 * kg + 6.25 * cm - 5 * age + (male ? 5 : -161);
  double get maintenanceCalories => restingCalories * activity.factor;
  double get baseCalories {
    final factor = switch (goal) {
      FitnessGoal.lose => 0.9,
      FitnessGoal.maintain => 1.0,
      FitnessGoal.gain => 1.05,
    };
    return manualCalories ??
        math.max(1200, (maintenanceCalories * factor).roundToDouble());
  }

  double get averageCalories => plan == IntakePlan.custom
      ? List.generate(
              7,
              (index) => forDay(index + 1).calories,
            ).reduce((sum, calories) => sum + calories) /
            7
      : baseCalories;

  DailyNutrition forDay(int weekday) {
    final average = baseCalories;
    final proteinPerKg = switch (goal) {
      FitnessGoal.lose => 1.8,
      FitnessGoal.maintain => 1.4,
      FitnessGoal.gain => 1.6,
    };
    final protein = math.min(kg * proteinPerKg, average * 0.35 / 4);
    final fat = average * 0.25 / 9;
    final baseline = DailyNutrition(
      average,
      protein,
      (average - 4 * protein - 9 * fat) / 4,
      fat,
      null,
    );
    if (plan == IntakePlan.custom) {
      final custom = customDays[weekday];
      if (custom == null) return baseline;
      try {
        return custom.resolve(baseline);
      } on FormatException catch (error) {
        throw FormatException('周${'一二三四五六日'[weekday - 1]}：${error.message}');
      }
    }
    if (!plan.usesDayGroups) return baseline;
    final high = highDays.contains(weekday);
    final highCount = highDays.length;
    final lowCount = 7 - highCount;
    // A reciprocal shift keeps weekly energy unchanged and leaves at least
    // 20% of the baseline energy for carbohydrates on every day.
    final lowShift = math.min(
      average * 0.08 * math.min(1.0, highCount / lowCount),
      math.min(
        math.min(average - 1200, (10000 - average) * highCount / lowCount),
        plan == IntakePlan.carbCycle
            ? average * 0.8 - 4 * protein - 9 * fat
            : average,
      ),
    );
    final highShift = lowShift * lowCount / highCount;
    final calories = average + (high ? highShift : -lowShift);
    if (plan == IntakePlan.trainingRest) {
      final ratio = calories / average;
      return DailyNutrition(
        calories,
        protein * ratio,
        baseline.carbs * ratio,
        fat * ratio,
        null,
        trainingDay: lowShift > 0 ? high : null,
      );
    }
    return DailyNutrition(
      calories,
      protein,
      (calories - 4 * protein - 9 * fat) / 4,
      fat,
      lowShift > 0 ? high : null,
    );
  }

  Map<String, Object?> toJson() => {
    'male': male,
    'age': age,
    'kg': kg,
    'cm': cm,
    'activity': activity.name,
    'goal': goal.name,
    'bodyFat': bodyFat,
    'targetBodyFat': targetBodyFat,
    'highDays': highDays.toList()..sort(),
    'manualCalories': manualCalories,
    'plan': plan.name,
    'customDays': {
      for (final entry in customDays.entries)
        '${entry.key}': entry.value.toJson(),
    },
  };

  factory NutritionProfile.fromJson(Map<String, dynamic> json) =>
      NutritionProfile(
        male: json['male'] as bool,
        age: json['age'] as int,
        kg: (json['kg'] as num).toDouble(),
        cm: (json['cm'] as num).toDouble(),
        activity: Activity.values.byName(json['activity'] as String),
        goal: FitnessGoal.values.byName(json['goal'] as String),
        bodyFat: (json['bodyFat'] as num?)?.toDouble(),
        targetBodyFat: (json['targetBodyFat'] as num?)?.toDouble(),
        highDays: (json['highDays'] as List? ?? []).cast<int>().toSet(),
        manualCalories: (json['manualCalories'] as num?)?.toDouble(),
        plan: json['plan'] == null
            ? null
            : IntakePlan.values.byName(json['plan'] as String),
        customDays: {
          for (final entry
              in (json['customDays'] as Map<String, dynamic>? ?? {}).entries)
            int.parse(entry.key): IntakeOverride.fromJson(
              entry.value as Map<String, dynamic>,
            ),
        },
      );
}

class IntakeOverride {
  const IntakeOverride({this.calories, this.protein, this.carbs, this.fat});

  final double? calories;
  final double? protein;
  final double? carbs;
  final double? fat;

  bool get isEmpty =>
      calories == null && protein == null && carbs == null && fat == null;

  DailyNutrition resolve(DailyNutrition base) {
    final macros = [protein, carbs, fat];
    if (macros.any((grams) => grams != null && !_inRange(grams, 0, 2500))) {
      throw const FormatException('请检查营养素克数');
    }
    const energyPerGram = [4, 4, 9];
    final defaults = [base.protein, base.carbs, base.fat];
    var assigned = 0.0;
    var unassignedBaseline = 0.0;
    for (var i = 0; i < macros.length; i++) {
      final grams = macros[i];
      if (grams == null) {
        unassignedBaseline += defaults[i] * energyPerGram[i];
      } else {
        assigned += grams * energyPerGram[i];
      }
    }
    final target =
        calories ?? (unassignedBaseline == 0 ? assigned : base.calories);
    if (!_inRange(target, 1200, 10000)) {
      throw const FormatException('热量须在 1200–10000 kcal 之间');
    }
    final remaining = target - assigned;
    if (unassignedBaseline == 0 ? remaining.abs() > 5 : remaining < 0) {
      throw const FormatException('热量与营养素克数不匹配');
    }
    final scale = unassignedBaseline == 0
        ? 0.0
        : remaining / unassignedBaseline;
    double grams(int i) => macros[i] ?? defaults[i] * scale;
    return DailyNutrition(target, grams(0), grams(1), grams(2), null);
  }

  Map<String, double?> toJson() => {
    'calories': calories,
    'protein': protein,
    'carbs': carbs,
    'fat': fat,
  };

  factory IntakeOverride.fromJson(Map<String, dynamic> json) => IntakeOverride(
    calories: (json['calories'] as num?)?.toDouble(),
    protein: (json['protein'] as num?)?.toDouble(),
    carbs: (json['carbs'] as num?)?.toDouble(),
    fat: (json['fat'] as num?)?.toDouble(),
  );
}

bool _inRange(double value, double min, double max) =>
    value.isFinite && value >= min && value <= max;

class IntakeTarget {
  IntakeTarget({
    this.calories,
    this.carbs = 50,
    this.protein = 25,
    this.fat = 25,
  }) {
    if (calories != null && !_inRange(calories!, 1200, 10000)) {
      throw const FormatException('热量须在 1200–10000 kcal 之间');
    }
    if (![carbs, protein, fat].every((ratio) => _inRange(ratio, 0, 100)) ||
        (carbs + protein + fat - 100).abs() > 0.021) {
      throw const FormatException('三项比例合计须为 100%');
    }
  }

  final double? calories;
  final double carbs;
  final double protein;
  final double fat;

  DailyNutrition resolve(double automaticCalories) {
    final kcal = calories ?? automaticCalories;
    final scale = kcal / (protein + carbs + fat);
    return DailyNutrition(
      kcal,
      protein * scale / 4,
      carbs * scale / 4,
      fat * scale / 9,
      null,
    );
  }

  Map<String, Object?> toJson() => {
    'calories': calories,
    'carbs': carbs,
    'protein': protein,
    'fat': fat,
  };

  factory IntakeTarget.fromJson(Map<String, dynamic> json) => IntakeTarget(
    calories: (json['calories'] as num?)?.toDouble(),
    carbs: (json['carbs'] as num).toDouble(),
    protein: (json['protein'] as num).toDouble(),
    fat: (json['fat'] as num).toDouble(),
  );

  factory IntakeTarget.fromDaily(
    DailyNutrition value, {
    bool autoCalories = false,
  }) {
    final energy = value.carbs * 4 + value.protein * 4 + value.fat * 9;
    return IntakeTarget(
      calories: autoCalories ? null : value.calories,
      carbs: 100 * value.carbs * 4 / energy,
      protein: 100 * value.protein * 4 / energy,
      fat: 100 * value.fat * 9 / energy,
    );
  }
}

class SavedIntakePlan {
  SavedIntakePlan({
    required this.id,
    required this.name,
    required List<IntakeTarget> targets,
  }) : targets = List.unmodifiable(targets) {
    if (id.isEmpty ||
        name.trim().isEmpty ||
        name.length > 60 ||
        (targets.length != 1 && targets.length != 7)) {
      throw const FormatException('摄入方案无效');
    }
  }

  final String id;
  final String name;
  final List<IntakeTarget> targets;
  bool get isWeekly => targets.length == 7;
  IntakeTarget targetOn(int weekday) =>
      isWeekly ? targets[weekday - 1] : targets.single;

  double averageCalories(double automaticCalories) =>
      targets.fold<double>(
        0,
        (total, target) => total + (target.calories ?? automaticCalories),
      ) /
      targets.length;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'targets': targets.map((target) => target.toJson()).toList(),
  };

  factory SavedIntakePlan.fromJson(Map<String, dynamic> json) =>
      SavedIntakePlan(
        id: json['id'] as String,
        name: json['name'] as String,
        targets: [
          for (final target in json['targets'] as List)
            IntakeTarget.fromJson(target as Map<String, dynamic>),
        ],
      );
}

class IntakePlans {
  IntakePlans({required List<SavedIntakePlan> plans, required this.activeId})
    : plans = List.unmodifiable(plans) {
    final ids = plans.map((plan) => plan.id).toSet();
    if (!ids.contains(activeId) || ids.length != plans.length) {
      throw const FormatException('启用的摄入方案无效');
    }
  }

  static const defaultId = 'default';
  final List<SavedIntakePlan> plans;
  final String activeId;
  SavedIntakePlan get active => plans.firstWhere((plan) => plan.id == activeId);

  IntakePlans save(SavedIntakePlan plan) => IntakePlans(
    plans: [
      for (final existing in plans) existing.id == plan.id ? plan : existing,
      if (!plans.any((existing) => existing.id == plan.id)) plan,
    ],
    activeId: activeId,
  );

  IntakePlans activate(String id) => IntakePlans(plans: plans, activeId: id);

  IntakePlans remove(String id) {
    if (plans.length <= 1) {
      throw const FormatException('至少保留一个摄入方案');
    }
    final remaining = plans.where((plan) => plan.id != id).toList();
    if (remaining.length == plans.length) return this;
    return IntakePlans(
      plans: remaining,
      activeId: activeId == id ? remaining.first.id : activeId,
    );
  }

  Map<String, Object?> toJson() => {
    'activeId': activeId,
    'plans': plans.map((plan) => plan.toJson()).toList(),
  };

  factory IntakePlans.fromJson(Map<String, dynamic> json) => IntakePlans(
    activeId: json['activeId'] as String,
    plans: [
      for (final plan in json['plans'] as List)
        SavedIntakePlan.fromJson(plan as Map<String, dynamic>),
    ],
  );

  factory IntakePlans.fromLegacy(NutritionProfile? profile) {
    final type = profile?.plan ?? IntakePlan.fixed;
    final plan = SavedIntakePlan(
      id: defaultId,
      name: type == IntakePlan.fixed ? '每日相同' : type.label,
      targets: [
        if (profile == null)
          IntakeTarget()
        else if (type == IntakePlan.fixed)
          IntakeTarget.fromDaily(
            profile.forDay(1),
            autoCalories: profile.manualCalories == null,
          )
        else
          for (var day = 1; day <= 7; day++)
            IntakeTarget.fromDaily(profile.forDay(day)),
      ],
    );
    return IntakePlans(plans: [plan], activeId: plan.id);
  }
}

class DailyNutrition {
  const DailyNutrition(
    this.calories,
    this.protein,
    this.carbs,
    this.fat,
    this.highCarb, {
    this.trainingDay,
  });
  final double calories;
  final double protein;
  final double carbs;
  final double fat;
  final bool? highCarb;
  final bool? trainingDay;

  double? macro(String key) => switch (key) {
    'protein' => protein,
    'carbs' => carbs,
    'fat' => fat,
    _ => null,
  };
}
