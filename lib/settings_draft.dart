import 'models.dart';
import 'nutrition.dart';

class SettingsDraft {
  SettingsDraft.profile(this.before, NutritionProfile value)
    : kind = 'profile',
      after = value.toJson(),
      planId = null;
  SettingsDraft.plan(this.before, IntakePlans value, this.planId)
    : kind = 'plan',
      after = value.toJson();

  final String kind;
  final Map<String, dynamic>? before;
  final Map<String, dynamic> after;
  final String? planId;
  NutritionProfile get profile => NutritionProfile.fromJson(after);
  IntakePlans get plans => IntakePlans.fromJson(after);

  Map<String, dynamic> toJson() => {
    'kind': kind,
    'before': before,
    'after': after,
    'planId': planId,
  };

  factory SettingsDraft.fromJson(Map<String, dynamic> json) {
    final kind = json['kind'];
    final before = json['before'];
    final after = object(json['after']);
    final id = json['planId'];
    if (kind == 'profile')
      return SettingsDraft.profile(
        before == null ? null : object(before),
        NutritionProfile.fromJson(after),
      );
    if (kind == 'plan' && id is String) {
      final plans = IntakePlans.fromJson(after);
      if (plans.plans.any((plan) => plan.id == id))
        return SettingsDraft.plan(object(before), plans, id);
    }
    throw const FormatException('修改草稿无效');
  }
}

SettingsDraft proposeSettings(Journal journal, Map<String, dynamic> arguments) {
  final values = object(arguments['changes']);
  if (arguments['kind'] == 'profile') {
    final before = journal.nutrition?.toJson();
    if (values.isEmpty ||
        values.keys.any(
          (key) => !const {
            'male',
            'age',
            'kg',
            'cm',
            'activity',
            'goal',
            'bodyFat',
            'targetBodyFat',
          }.contains(key),
        ))
      throw const FormatException('身体资料字段无效');
    final updated = NutritionProfile.fromJson({...?before, ...values});
    return SettingsDraft.profile(before, updated);
  }
  if (arguments['kind'] != 'plan' ||
      values.isEmpty ||
      values.keys.any(
        (key) => !const {'id', 'name', 'targets', 'activate'}.contains(key),
      ))
    throw const FormatException('摄入方案字段无效');
  final existing = journal.availableIntakePlans;
  final id = values['id'];
  final prior = existing.plans.where((plan) => plan.id == id).firstOrNull;
  if (id != null && prior == null) throw const FormatException('摄入方案不存在');
  if (values.containsKey('activate') && values['activate'] is! bool) {
    throw const FormatException('启用状态无效');
  }
  final rawTargets = values['targets'];
  final targets = rawTargets == null
      ? prior?.targets
      : [
          for (final value in rawTargets as List)
            IntakeTarget.fromJson(object(value)),
        ];
  if (targets == null) throw const FormatException('请输入摄入目标');
  final plan = SavedIntakePlan(
    id: prior?.id ?? newId(),
    name: requiredText(values['name'] ?? prior?.name, '方案名称', max: 60),
    targets: targets,
  );
  var updated = existing.save(plan);
  if (values['activate'] == true) updated = updated.activate(plan.id);
  return SettingsDraft.plan(existing.toJson(), updated, plan.id);
}
