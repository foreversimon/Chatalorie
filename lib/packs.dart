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
  DataPack('exercise', PackCategory.exercise, 'Free Exercise DB', 'Unlicense · 英文动作文字与肌群',
      'https://raw.githubusercontent.com/yuhonas/free-exercise-db/main/dist/exercises.json'),
];

Future<List<Map<String, dynamic>>> downloadPack(Dio dio, DataPack pack) async {
  const limit = 5 * 1024 * 1024;
  final response = await dio.get<ResponseBody>(pack.url,
      options: Options(responseType: ResponseType.stream));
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
        },
  ];
}
