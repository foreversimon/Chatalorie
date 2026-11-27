import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'models.dart';

enum PackCategory {
  food('食物与营养'), exercise('训练动作');

  const PackCategory(this.label);
  final String label;
}

class DataPack {
  const DataPack(this.id, this.category, this.name, this.details, this.url);
  final String id;
  final PackCategory category;
  final String name;
  final String details;
  final String url;
}

const dataPacks = [
  DataPack('usda', PackCategory.food, 'USDA Foundation Foods', '2025-12 · CC0 · 常见食材营养 · 约 0.5 MB',
      'https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_foundation_food_json_2025-12-18.zip'),
  DataPack('exercise', PackCategory.exercise, 'Free Exercise DB', 'Unlicense · 动作步骤、肌群与示范图',
      'https://raw.githubusercontent.com/yuhonas/free-exercise-db/main/dist/exercises.json'),
];

String packSearchName(String pack, String term) {
  const food = {
    '鸡胸': 'chicken breast', '鸡胸肉': 'chicken breast', '鸡蛋': 'egg',
    '米饭': 'rice', '白米饭': 'white rice', '燕麦': 'oat', '牛奶': 'milk',
    '苹果': 'apple', '香蕉': 'banana', '西兰花': 'broccoli',
  };
  const exercise = {
    '卧推': 'bench press', '哑铃卧推': 'dumbbell bench press',
    '杠铃卧推': 'barbell bench press', '深蹲': 'squat', '硬拉': 'deadlift',
    '划船': 'row', '哑铃划船': 'dumbbell row', '引体向上': 'pull up',
    '俯卧撑': 'push up', '弯举': 'curl',
  };
  final name = term.trim();
  return (pack == 'usda' ? food : exercise)[name] ?? name;
}

const _exerciseImageBase = 'https://raw.githubusercontent.com/yuhonas/free-exercise-db/main/exercises/';
final _exerciseImagePath = RegExp(r'^[^/\\]+/[0-9]+\.jpg$');

bool isExerciseImage(Uri uri) {
  final url = uri.toString();
  return url.startsWith(_exerciseImageBase) && !uri.hasQuery && !uri.hasFragment &&
      uri.pathSegments.length == 6 &&
      _exerciseImagePath.hasMatch(uri.pathSegments.skip(4).join('/')) &&
      !uri.pathSegments.skip(4).any((part) => part == '.' || part == '..');
}

Iterable<Uri> exerciseImages(Map<String, dynamic> row) sync* {
  final images = row['images'];
  if (images is! List) return;
  for (final path in images.whereType<String>().take(2)) {
    if (!_exerciseImagePath.hasMatch(path)) continue;
    final uri = Uri.parse(_exerciseImageBase).resolveUri(Uri(pathSegments: path.split('/')));
    if (isExerciseImage(uri)) yield uri;
  }
}

Future<List<Map<String, dynamic>>> downloadPack(Dio dio, DataPack pack, {CancelToken? cancelToken}) async {
  const limit = 5 * 1024 * 1024;
  final response = await dio.get<ResponseBody>(pack.url,
      options: Options(responseType: ResponseType.stream), cancelToken: cancelToken);
  final responseBody = response.data;
  if (responseBody == null) throw const FormatException('下载地址返回空内容');
  final bytes = BytesBuilder();
  await for (final chunk in responseBody.stream) {
    if (bytes.length + chunk.length > limit) throw const FormatException('数据包超过大小限制');
    bytes.add(chunk);
  }
  final payload = bytes.takeBytes();
  final rows = pack.id == 'usda' ? await compute(parseUsda, payload) : await compute(parseExercises, payload);
  if (rows.isEmpty) throw const FormatException('数据包中没有可导入的条目');
  return rows;
}

List<Map<String, dynamic>> parseUsda(Uint8List payload) {
  final archive = ZipDecoder().decodeBytes(payload, verify: true);
  const maxSize = 20 * 1024 * 1024;
  final candidates = archive.files.where((file) => file.isFile &&
      file.name.toLowerCase().endsWith('.json') && file.name.toLowerCase().contains('foundation'));
  if (candidates.length != 1 || candidates.single.size > maxSize) {
    throw const FormatException('USDA 压缩包格式无效');
  }
  final decoded = object(jsonDecode(utf8.decode(candidates.single.content)));
  final foods = decoded['FoundationFoods'];
  if (foods is! List || foods.length > 20000) throw const FormatException('USDA 食物列表格式无效');
  final rows = <Map<String, dynamic>>[];
  for (final food in foods.whereType<Map>()) {
    final name = food['description'];
    final nutrients = food['foodNutrients'];
    if (name is! String || name.trim().isEmpty || nutrients is! List) continue;
    final values = <int, num>{};
    for (final entry in nutrients.whereType<Map>()) {
      final id = entry['nutrient'] is Map ? entry['nutrient']['id'] : null;
      final value = entry['amount'];
      if (id is int && value is num && value.isFinite && value >= 0) values[id] = value;
    }
    final kcal = values[1008] ?? values[2048] ?? values[2047];
    if (kcal == null) continue;
    rows.add({
      'name': name, 'kcal': kcal, 'protein': values[1003], 'fat': values[1004],
      'carbs': values[1005], 'source': 'USDA FoodData Central · ${food['fdcId']}',
    });
  }
  return rows;
}

List<Map<String, dynamic>> parseExercises(Uint8List payload) {
  final decoded = jsonDecode(utf8.decode(payload));
  if (decoded is! List || decoded.length > 20000) throw const FormatException('动作列表格式无效');
  return [
    for (final entry in decoded.whereType<Map>())
      if (entry['name'] is String && (entry['name'] as String).trim().isNotEmpty)
        {
          'name': entry['name'],
          'equipment': entry['equipment'],
          'muscles': (entry['primaryMuscles'] as List? ?? []).whereType<String>().join('、'),
          'instructions': (entry['instructions'] as List? ?? []).whereType<String>().join('\n\n'),
          'images': (entry['images'] as List? ?? []).whereType<String>().take(2).toList(),
        },
  ];
}
