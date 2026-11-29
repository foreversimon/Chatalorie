import 'dart:convert';

import 'package:chatalorie/ai.dart';
import 'package:chatalorie/models.dart';
import 'package:dio/dio.dart';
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
  test('chat and connection test use the configured reasoning effort', () async {
    final requests = <Map<String, dynamic>>[];
    final dio = Dio()..interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) {
        requests.add(options.data as Map<String, dynamic>);
        handler.resolve(Response(
          requestOptions: options,
          data: options.responseType == ResponseType.stream
              ? ResponseBody.fromString(_delta({'content': 'OK'}, reason: 'stop'), 200)
              : {'choices': [{}]},
        ));
      },
    ));
    final api = AiApi(dio);
    final presets = [
      const AiConfig('deepseek', 'https://example.invalid', 'model', 'key', true),
      const AiConfig('deepseek', 'https://example.invalid', 'model', 'key', true,
          reasoningEffort: ReasoningEffort.max),
      const AiConfig('custom', 'https://example.invalid', 'model', 'key', true),
      const AiConfig('custom', 'https://example.invalid', 'model', 'key', true,
          reasoningEffort: ReasoningEffort.medium),
    ];
    for (final config in presets) {
      await api.test(config);
      await api.chat(config, [], CancelToken(), (_) {});
    }
    for (final offset in [0, 1]) {
      expect(requests[offset]['thinking'], {'type': 'disabled'});
      expect(requests[offset], isNot(contains('reasoning_effort')));
      expect(requests[offset + 2]['thinking'], {'type': 'enabled'});
      expect(requests[offset + 2]['reasoning_effort'], 'max');
      expect(requests[offset + 4], isNot(contains('thinking')));
      expect(requests[offset + 4], isNot(contains('reasoning_effort')));
      expect(requests[offset + 6], isNot(contains('thinking')));
      expect(requests[offset + 6]['reasoning_effort'], 'medium');
    }
  });

  test('keeps streamed reasoning separate from visible text', () async {
    final stream = [
      _delta({'reasoning_content': '准备'}),
      _delta({'reasoning_content': '查询'}),
      _delta({'content': '回复'}, reason: 'stop'),
    ].join();
    final emitted = <String>[];
    final reply = await readReply(_bytes(stream), emitted.add);
    expect(reply.reasoningContent, '准备查询');
    expect(emitted, ['回复']);
    expect(reply.text, '回复');
  });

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

  test('reports usage from the final stream chunk with cached input', () async {
    final chunks = _delta({'content': 'OK'}, reason: 'stop') +
        _event({'choices': [], 'usage': {
          'prompt_tokens': 1200, 'completion_tokens': 80, 'total_tokens': 1280,
          'prompt_tokens_details': {'cached_tokens': 1024},
        }}) +
        'data: [DONE]\n\n';
    final usages = <TokenUsage>[];
    await readReply(_bytes(chunks), (_) {}, onUsage: usages.add);
    expect(usages, hasLength(1));
    expect(usages.single.input, 1200);
    expect(usages.single.cached, 1024);
    expect(usages.single.uncached, 176);
    expect(usages.single.output, 80);
    expect(usages.single.requests, 1);
  });

  test('reads DeepSeek cache hit and miss fields', () {
    final usage = TokenUsage.fromApi({
      'prompt_cache_hit_tokens': 300, 'prompt_cache_miss_tokens': 700, 'completion_tokens': 50,
    })!;
    expect(usage.input, 1000);
    expect(usage.cached, 300);
    expect(usage.uncached, 700);
    expect(usage.total, 1050);
    expect(TokenUsage.fromApi(null), isNull);
    expect(TokenUsage.fromApi({'prompt_tokens': 0}), isNull);
  });

  test('formats token counts', () {
    expect(compactTokens(950), '950');
    expect(compactTokens(1234), '1.23K');
    expect(compactTokens(12345), '12.3K');
    expect(compactTokens(2000000), '2M');
    expect(groupedTokens(1234567), '1,234,567');
  });
}
