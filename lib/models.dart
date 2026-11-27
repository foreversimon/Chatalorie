import 'dart:math';

import 'nutrition.dart';
import 'settings_draft.dart';

const entryLabels = {'meal': '饮食', 'workout': '训练', 'weight': '体重'};
const mealLabels = {
  'breakfast': '早餐',
  'lunch': '午餐',
  'dinner': '晚餐',
  'snack': '加餐',
};
const weightModes = {'total': '总负重', 'perHand': '单手重量', 'bodyweight': '自重'};

String dayKey(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';

bool validDay(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return false;
  final date = DateTime.tryParse(value);
  return date != null && dayKey(date) == value;
}

String newId() {
  final random = Random.secure();
  return List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

Map<String, dynamic> object(Object? value) {
  if (value is! Map) throw const FormatException('需要 JSON 对象');
  return Map<String, dynamic>.from(value);
}

String requiredText(Object? value, String label, {int max = 120}) {
  if (value is! String || value.trim().isEmpty || value.trim().length > max) {
    throw FormatException('$label格式不正确');
  }
  return value.trim();
}

double number(Object? value, String label, {double min = 0, double max = 10000}) {
  final parsed = value is num ? value.toDouble() : double.tryParse(value?.toString() ?? '');
  if (parsed == null || !parsed.isFinite || parsed < min || parsed > max) {
    throw FormatException('$label应在 $min 至 $max 之间');
  }
  return parsed;
}

String amount(num value) => value.toStringAsFixed(value.roundToDouble() == value ? 0 : 1);

Map<String, double> macroEnergyPercentages(Iterable<Map<String, dynamic>> foods) {
  const kcalPerGram = {'protein': 4, 'carbs': 4, 'fat': 9};
  final energy = {for (final key in kcalPerGram.keys) key: 0.0};
  for (final food in foods) {
    for (final factor in kcalPerGram.entries) {
      final grams = food[factor.key];
      if (grams is! num) return const {};
      energy[factor.key] = energy[factor.key]! + grams * factor.value;
    }
  }
  final total = energy.values.fold(0.0, (sum, kcal) => sum + kcal);
  if (total <= 0) return const {};
  return energy.map((key, kcal) => MapEntry(key, 100 * kcal / total));
}

class Entry {
  Entry({required this.id, required this.kind, required this.day, required this.data});

  final String id;
  final String kind;
  final String day;
  final Map<String, dynamic> data;

  List<Map<String, dynamic>> get foods => (data['foods'] as List? ?? []).map(object).toList();
  double get calories => foods.fold(0.0, (sum, item) => sum + (item['kcal'] as num));
  double macro(String key) => foods.fold(0.0, (sum, item) => sum + ((item[key] as num?) ?? 0));
  bool get isEstimate => foods.any((food) => food['estimated'] == true);
  double get kg => (data['kg'] as num).toDouble();
  double get volume => data['mode'] == 'bodyweight'
      ? 0
      : kg * (data['sets'] as int) * (data['reps'] as int) * (data['mode'] == 'perHand' ? 2 : 1);
  String get title => switch (kind) {
        'meal' => mealLabels[data['meal']]!,
        'workout' => data['exercise'] as String,
        _ => '${amount(kg)} kg',
      };

  Map<String, dynamic> toJson() => {'id': id, 'kind': kind, 'day': day, 'data': data};

  factory Entry.fromJson(Map<String, dynamic> json) {
    final id = requiredText(json['id'], '记录 ID');
    final kind = requiredText(json['kind'], '类型');
    final day = requiredText(json['day'], '日期');
    final data = object(json['data']);
    if (!validDay(day)) throw const FormatException('日期格式应为 YYYY-MM-DD');
    return Entry(id: id, kind: kind, day: day, data: switch (kind) {
      'meal' => _meal(data),
      'workout' => _workout(data),
      'weight' => {'kg': number(data['kg'], '体重', min: 1, max: 700)},
      _ => throw const FormatException('未知记录类型'),
    });
  }

  static Map<String, dynamic> _meal(Map<String, dynamic> data) {
    final meal = data['meal'];
    final foods = data['foods'];
    if (!mealLabels.containsKey(meal) || foods is! List || foods.isEmpty || foods.length > 30) {
      throw const FormatException('餐次或食物明细无效');
    }
    return {'meal': meal, 'foods': foods.map((item) {
      final food = object(item);
      final source = requiredText(food['source'], '热量来源');
      return {
        'name': requiredText(food['name'], '食物名称'),
        'portion': requiredText(food['portion'], '份量'),
        'kcal': number(food['kcal'], '热量'),
        for (final key in ['protein', 'carbs', 'fat'])
          if (food[key] != null && food[key] != '') key: number(food[key], key, max: 2000),
        'source': source,
        'estimated': food['estimated'] != false,
      };
    }).toList()};
  }

  static Map<String, dynamic> _workout(Map<String, dynamic> data) {
    final mode = data['mode'];
    if (!weightModes.containsKey(mode)) throw const FormatException('请选择重量口径');
    final sets = number(data['sets'], '组数', min: 1, max: 100);
    final reps = number(data['reps'], '每组次数', min: 1, max: 1000);
    if (sets % 1 != 0 || reps % 1 != 0) throw const FormatException('组数和次数必须是整数');
    return {
      'exercise': requiredText(data['exercise'], '动作'),
      'sets': sets.toInt(),
      'reps': reps.toInt(),
      'kg': mode == 'bodyweight' ? 0.0 : number(data['kg'], '负重', min: 0, max: 2000),
      'mode': mode,
    };
  }
}

const legacyThread = 'legacy';
const maxConversationTitleLength = 40;

class Message {
  const Message(this.id, this.role, this.text, {this.draft, this.settingsDraft, this.confirmed = false, this.thread = legacyThread});
  final String id;
  final String role;
  final String text;
  final Entry? draft;
  final SettingsDraft? settingsDraft;
  final bool confirmed;
  final String thread;

  Map<String, dynamic> toJson() => {
    'id': id, 'role': role, 'text': text, 'draft': draft?.toJson(), 'confirmed': confirmed, 'thread': thread,
    if (settingsDraft != null) 'settingsDraft': settingsDraft!.toJson(),
  };

  factory Message.fromJson(Map<String, dynamic> data) {
    final role = data['role'];
    final text = data['text'];
    if ((role != 'user' && role != 'assistant') || text is! String || text.length > 50000) {
      throw const FormatException('消息格式无效');
    }
    return Message(requiredText(data['id'], '消息 ID'), role as String, text,
        draft: data['draft'] == null ? null : Entry.fromJson(object(data['draft'])),
        settingsDraft: data['settingsDraft'] == null ? null : SettingsDraft.fromJson(object(data['settingsDraft'])),
        confirmed: data['confirmed'] == true,
        thread: data['thread'] == null ? legacyThread : requiredText(data['thread'], '对话 ID'));
  }
}

class Journal {
  const Journal({this.entries = const [], this.messages = const [], this.conversationTitles = const {}, this.legacyGoal = 2000, this.nutrition, this.intakePlans});
  final List<Entry> entries;
  final List<Message> messages;
  final Map<String, String> conversationTitles;
  final double legacyGoal;
  final NutritionProfile? nutrition;
  final IntakePlans? intakePlans;

  double get automaticCalories => nutrition?.baseCalories ?? legacyGoal;
  IntakePlans get availableIntakePlans => intakePlans ?? IntakePlans.fromLegacy(nutrition);
  double get goal => intakePlans?.active.averageCalories(automaticCalories) ??
      nutrition?.averageCalories ?? legacyGoal;
  DailyNutrition? nutritionOn(String day) {
    final weekday = DateTime.parse(day).weekday;
    return intakePlans?.active.targetOn(weekday).resolve(automaticCalories) ??
      nutrition?.forDay(weekday) ?? IntakeTarget().resolve(automaticCalories);
  }
  List<Message> conversation(String thread) => messages.where((message) => message.thread == thread).toList();

  Map<String, String> get conversations {
    final firstMessages = <String, String>{};
    for (final message in messages.where((message) => message.role == 'user')) {
      firstMessages.putIfAbsent(message.thread, () => message.text.trim().replaceAll(RegExp(r'\s+'), ' '));
    }
    final recent = <String, String>{};
    for (final message in messages.reversed) {
      recent.putIfAbsent(message.thread, () =>
          conversationTitles[message.thread] ?? firstMessages[message.thread] ?? '离线示例');
    }
    return recent;
  }

  List<Entry> on(String day) => entries.where((entry) => entry.day == day).toList();
  double kcalOn(String day) => on(day).fold(0.0, (sum, entry) => sum + entry.calories);
}

class Preset {
  const Preset(this.id, this.label, this.url);
  final String id;
  final String label;
  final String url;
}

const presets = [
  Preset('openai', 'OpenAI', 'https://api.openai.com/v1'),
  Preset('deepseek', 'DeepSeek', 'https://api.deepseek.com'),
  Preset('gemini', 'Google Gemini', 'https://generativelanguage.googleapis.com/v1beta/openai'),
  Preset('qwen', '通义千问 · 中国内地', 'https://dashscope.aliyuncs.com/compatible-mode/v1'),
  Preset('qwenIntl', '通义千问 · 国际', 'https://dashscope-intl.aliyuncs.com/compatible-mode/v1'),
  Preset('custom', '自定义 · OpenAI 兼容', ''),
];

class AiConfig {
  const AiConfig(this.provider, this.url, this.model, this.key, this.tools);
  final String provider;
  final String url;
  final String model;
  final String key;
  final bool tools;

  static String normalizeUrl(String input) {
    final uri = Uri.tryParse(input.trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) {
      throw const FormatException('请输入 HTTPS Base URL，例如 https://example.com/v1');
    }
    return uri.toString().replaceFirst(RegExp(r'/+$'), '');
  }
}
