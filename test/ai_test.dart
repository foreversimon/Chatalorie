import 'dart:convert';

import 'package:chatalorie/ai.dart';
import 'package:flutter_test/flutter_test.dart';

String _event(Map<String, Object?> data) => 'data: ${jsonEncode(data)}\n\n';

String _delta(Map<String, Object?> delta, {String? reason}) => _event({
  'choices': [{'delta': delta, 'finish_reason': reason}],
});

Map<String, Object?> _call(int index, {String? name, required String arguments}) => {
  'index': index, 'function': {if (name != null) 'name': name, 'arguments': arguments},
};

Stream<List<int>> _bytes(String stream) => Stream.fromIterable(
  utf8.encode(stream).map((byte) => [byte]),
);

void main() {
  test('decodes UTF-8 split across packets and joins interleaved function arguments', () async {
    final chunks = _delta({'content': '准备记录'}) +
        _delta({'tool_calls': [
          _call(0, name: 'draft_record', arguments: '{"kind":"we'),
          _call(1, name: 'draft_record', arguments: '{"kind":"meal"}'),
        ]}) +
        _delta({'tool_calls': [_call(0, arguments: 'ight","kg":70}') ]}) +
        _delta({}, reason: 'tool_calls') +
        'data: [DONE]\n\n';
    final emitted = <String>[];
    final response = await readReply(_bytes(chunks), emitted.add);
    expect(emitted, ['准备记录']);
    expect(response.calls, [{'kind': 'weight', 'kg': 70}, {'kind': 'meal'}]);
  });

  test('an interrupted stream cannot create a draft', () async {
    final chunks = _delta({'tool_calls': [_call(0, name: 'draft_record', arguments: '{"kind":"weight"}')]});
    await expectLater(readReply(_bytes(chunks), (_) {}), throwsFormatException);
  });

  test('drops proposed writes when the provider reports a length limit', () async {
    final chunks = _delta({'content': '部分回答', 'tool_calls': [
      _call(0, name: 'draft_record', arguments: '{"kind":"weight"}'),
    ]}) + _delta({}, reason: 'length');
    final response = await readReply(_bytes(chunks), (_) {});
    expect(response.calls, isEmpty);
  });
}
