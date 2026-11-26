import 'dart:convert';

import 'chat_context.dart';
import 'models.dart';

const journalQueryTool = {
  'type': 'function',
  'function': {
    'name': 'query_journal',
    'description':
        'Read committed food, workout, and weight records. Dates are inclusive, at most 31 days. Omit both dates for the latest matching records. Meal is a meal category, not a clock time.',
    'parameters': {
      'type': 'object',
      'properties': {
        'start_day': {'type': 'string', 'description': 'YYYY-MM-DD, omit for latest records'},
        'end_day': {
          'type': 'string',
          'description': 'YYYY-MM-DD, defaults to start_day'
        },
        'kind': {
          'type': 'string',
          'enum': ['meal', 'workout', 'weight']
        },
        'meal': {
          'type': 'string',
          'enum': ['breakfast', 'lunch', 'dinner', 'snack']
        },
        'offset': {
          'type': 'integer',
          'description':
              'Start at 0. Use next_offset only if more details are needed.'
        },
        'limit': {'type': 'integer', 'description': 'Entries per page, 1–8; use 1 for the last matching entry.'},
      },
    },
  },
};

Map<String, Object?> queryJournal(Journal journal, Map<String, dynamic> args) {
  final start = args['start_day'];
  final end = args['end_day'] ?? start;
  if (start != null || end != null) {
    if (start is! String || end is! String || !validDay(start) || !validDay(end)) {
      return {'error': 'start_day 和 end_day 必须是 YYYY-MM-DD 的有效日期'};
    }
    final startUtc = DateTime.parse('${start}T00:00:00Z');
    final endUtc = DateTime.parse('${end}T00:00:00Z');
    if (endUtc.isBefore(startUtc) || endUtc.difference(startUtc).inDays > 30) {
      return {'error': '日期必须正序，每次最多查询 31 天（含首尾）'};
    }
  }
  final kind = args['kind'];
  final meal = args['meal'];
  final offset = args['offset'] ?? 0;
  final pageSize = args['limit'] ?? 8;
  if ((kind != null && !entryLabels.containsKey(kind)) ||
      (meal != null &&
          (!mealLabels.containsKey(meal) ||
              (kind != null && kind != 'meal'))) ||
      offset is! int ||
      offset < 0 || pageSize is! int || pageSize < 1 || pageSize > 8) {
    return {'error': '记录类型、餐次或分页参数无效'};
  }
  final entries = journal.entries
      .where(
        (entry) =>
            (start == null || entry.day.compareTo(start as String) >= 0) &&
            (end == null || entry.day.compareTo(end as String) <= 0) &&
            (kind == null || entry.kind == kind) &&
            (meal == null ||
                (entry.kind == 'meal' && entry.data['meal'] == meal)),
      )
      .toList();
  final totals = <String, Map<String, double>>{};
  if (start != null) {
    for (final entry in entries.where((entry) => entry.kind == 'meal')) {
      final row = totals.putIfAbsent(entry.day, () => {'kcal': 0});
      row['kcal'] = row['kcal']! + entry.calories;
    }
  }
  final result = <String, Object?>{
    if (start != null) 'start_day': start,
    if (end != null) 'end_day': end,
    'count': entries.length,
    if (start != null) 'daily_meal_totals': totals,
    if (start == end && start is String && kind != 'workout' && kind != 'weight')
      'daily_kcal_goal': journal.nutritionOn(start)?.calories ?? journal.goal,
  };
  final page = <Map<String, Object?>>[];
  var budget = 1650 - estimateTokens(jsonEncode(result));
  for (final entry in entries.skip(offset).take(pageSize)) {
    final foods = entry.foods;
    final row = <String, Object?>{
      'day': entry.day,
      'kind': entry.kind,
      if (entry.kind == 'meal') ...{
        'meal': entry.data['meal'],
        'kcal': entry.calories,
        'foods': [
          for (final food in foods.take(4))
            {
              'name': clipTokens(food['name'] as String, 45),
              'portion': clipTokens(food['portion'] as String, 35),
              for (final field in [
                'kcal',
                'protein',
                'carbs',
                'fat',
                'estimated'
              ])
                if (food.containsKey(field)) field: food[field],
            }
        ],
        if (foods.length > 4) 'foods_truncated': true,
      } else
        ...entry.data,
    };
    final cost = estimateTokens(jsonEncode(row));
    if (page.isNotEmpty && budget < cost) break;
    page.add(row);
    budget -= cost;
  }
  result['entries'] = page;
  if (offset + page.length < entries.length)
    result['next_offset'] = offset + page.length;
  return result;
}
