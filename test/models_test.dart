import 'package:chatalorie/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('retains unknown macros and validates the calendar date', () {
    final json = {
      'id': 'entry', 'kind': 'meal', 'day': '2026-11-26',
      'data': {'meal': 'lunch', 'foods': [
        {'name': '米饭', 'portion': '300 g', 'kcal': '350', 'source': '手动输入'},
        {'name': '鸡腿', 'portion': '1 个', 'kcal': 200, 'protein': 25, 'source': 'AI 估算'},
      ]},
    };
    final entry = Entry.fromJson(json);
    expect(entry.calories, 550);
    expect(entry.macro('protein'), 25);
    expect(entry.foods.first.containsKey('protein'), isFalse);
    expect(() => Entry.fromJson({...json, 'day': '2026-02-30'}), throwsFormatException);
  });

  test('uses per-hand load and rejects fractional repetitions', () {
    final json = {
      'id': 'workout', 'kind': 'workout', 'day': '2026-11-26',
      'data': {'exercise': '哑铃卧推', 'mode': 'perHand', 'sets': 3, 'reps': 10, 'kg': 12},
    };
    final entry = Entry.fromJson(json);
    expect(entry.volume, 720);
    expect(() => Entry.fromJson({...json, 'data': {...object(json['data']), 'reps': 10.5}}),
      throwsFormatException);
  });

  test('custom gateways keep their base path and reject credential-bearing URLs', () {
    expect(AiConfig.normalizeUrl(' https://example.com/proxy/v1/ '), 'https://example.com/proxy/v1');
    expect(() => AiConfig.normalizeUrl('https://user:secret@example.com/v1'), throwsFormatException);
  });
}
