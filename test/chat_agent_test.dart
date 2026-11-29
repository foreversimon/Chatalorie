import 'dart:convert';
import 'dart:typed_data';

import 'package:chatalorie/ai.dart';
import 'package:chatalorie/chat_agent.dart';
import 'package:chatalorie/chat_context.dart';
import 'package:chatalorie/journal_query.dart';
import 'package:chatalorie/models.dart';
import 'package:chatalorie/nutrition.dart';
import 'package:chatalorie/packs.dart';
import 'package:chatalorie/store.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

final meal = Entry(
  id: 'meal',
  kind: 'meal',
  day: '2026-11-25',
  data: {
    'meal': 'breakfast',
    'foods': [
      {'name': '燕麦', 'portion': '30 g', 'kcal': 114},
    ],
  },
);

class _AgentApi extends AiApi {
  _AgentApi({this.reply, this.firstReply}) : super(Dio());
  final AiReply? reply;
  final AiReply? firstReply;
  final requests = <List<Map<String, Object?>>>[];
  @override
  Future<AiReply> chat(
    AiConfig config,
    List<Map<String, Object?>> messages,
    CancelToken token,
    void Function(String) onText, {
    bool useTools = true,
  }) async {
    requests.add(List.of(messages));
    if (reply case final reply?) return reply;
    if (requests.length == 1) {
      return firstReply ?? const AiReply('', [
        AiToolCall('lookup-1', 'query_journal', '{"start_day":"2026-11-25"}'),
      ]);
    }
    return const AiReply('昨天的早餐是燕麦。', []);
  }
}

class _AgentStore extends JournalStore {
  @override
  Future<String?> setting(String key) async => null;
}

class _PackStore extends _AgentStore {
  _PackStore({required bool legacy}) : _rows = parseExercises(
    Uint8List.fromList(utf8.encode(payload)),
  ) {
    if (legacy) _rows.single.remove('images');
  }

  static const payload = '''[
    {"name":"Alternate Heel Touchers","equipment":"body only",
     "primaryMuscles":["abdominals"],"instructions":["Touch your right heel."],
     "images":["Alternate_Heel_Touchers/0.jpg","Alternate_Heel_Touchers/1.jpg"]}
  ]''';
  var upgrades = 0;
  List<Map<String, dynamic>> _rows;

  @override
  Future<void> replacePack(String id, List<Map<String, dynamic>> items,
      {bool upgradeLegacyExercise = false}) async {
    expect(id, 'exercise');
    expect(upgradeLegacyExercise, isTrue);
    upgrades++;
    _rows = items;
  }

  @override
  Future<List<Map<String, dynamic>>> searchPack(String pack, String term,
      {int limit = 20, int offset = 0}) async {
    expect(pack, 'exercise');
    expect(term, 'Alternate Heel Touchers');
    return _rows;
  }
}

class _SettingsApi extends AiApi {
  _SettingsApi(this.proposal) : super(Dio());
  final String proposal;
  var calls = 0;

  @override
  Future<AiReply> chat(
    AiConfig config,
    List<Map<String, Object?>> messages,
    CancelToken token,
    void Function(String) onText, {
    bool useTools = true,
  }) async {
    if (calls++ == 0) {
      return const AiReply('', [
        AiToolCall('settings-1', 'query_settings', '{"kind":"profile"}'),
      ]);
    }
    expect(messages.last['tool_call_id'], 'settings-1');
    return AiReply('', [AiToolCall('draft-1', 'draft_settings', proposal)]);
  }
}

void main() {
  for (final legacy in [false, true]) {
    test('agent attaches exercise photos automatically (legacy pack: $legacy)', () async {
    final store = _PackStore(legacy: legacy);
    final api = _AgentApi(firstReply: const AiReply('', [
      AiToolCall('exercise-lookup', 'search_data_pack',
        '{"pack":"exercise","query":"Alternate Heel Touchers"}'),
    ]));
    var downloads = 0;
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      downloads++;
      expect(options.uri.toString(), dataPacks.last.url);
      handler.resolve(Response(requestOptions: options,
        data: ResponseBody.fromString(_PackStore.payload, 200)));
    }));
    final reply = await runAgentTurn(
      api: api, store: store, journal: const Journal(),
      config: const AiConfig('custom', 'https://example.invalid', 'test', 'test', true),
      thread: 'test', day: '2026-11-27', text: 'Alternate Heel Touchers 怎么做？',
      token: CancelToken(), onText: (_) {},
    );
    final tool = api.requests.last.last;
    expect(tool['tool_call_id'], 'exercise-lookup');
    final match = (jsonDecode(tool['content'] as String)['matches'] as List).single as Map;
    expect(match['name'], 'Alternate Heel Touchers');
    expect(match['images_attached_by_app'], isTrue);
    final urls = [for (final index in [0, 1])
      'https://raw.githubusercontent.com/yuhonas/free-exercise-db/main/exercises/Alternate_Heel_Touchers/$index.jpg'];
    expect(match['image_urls'], urls);
    for (final url in urls) {
      expect(reply.text, contains('](<$url>)'));
    }
    expect(downloads, legacy ? 1 : 0);
    expect(store.upgrades, downloads);
    expect(isExerciseImage(Uri.parse('https://example.invalid/exercises/Dumbbell_Bench_Press/0.jpg')), isFalse);
    });
  }

  test(
    'agent settings edits produce reviewable drafts without persisting changes',
    () async {
      final journal = Journal(
        nutrition: NutritionProfile(
          male: true,
          age: 29,
          kg: 70,
          cm: 173,
          activity: Activity.active,
          goal: FitnessGoal.maintain,
        ),
      );
      for (final proposal in [
        '{"kind":"profile","changes":{"kg":68}}',
        '{"kind":"plan","changes":{"name":"训练计划","activate":true,"targets":[{"calories":2100,"carbs":50,"protein":25,"fat":25}]}}',
      ]) {
        final reply = await runAgentTurn(
          api: _SettingsApi(proposal),
          store: _AgentStore(),
          journal: journal,
          config: const AiConfig(
            'custom',
            'https://example.invalid',
            'test',
            'test',
            true,
          ),
          thread: 'test',
          day: '2026-11-26',
          text: '请修改设置',
          token: CancelToken(),
          onText: (_) {},
        );
        final draft = reply.settingsDrafts.single;
        if (draft.kind == 'profile') {
          expect(draft.profile.kg, 68);
          expect(draft.profile.age, 29);
        } else {
          expect(draft.plans.active.name, '训练计划');
          expect(draft.plans.active.targets.single.calories, 2100);
        }
        final roundtrip = Message.fromJson(
          Message('draft', 'assistant', '', settingsDraft: draft).toJson(),
        );
        expect(roundtrip.confirmed, isFalse);
        expect(roundtrip.settingsDraft?.kind, draft.kind);
        expect(journal.nutrition?.kg, 70);
        expect(journal.availableIntakePlans.plans.length, 1);
      }
    },
  );
  test(
    'journal query filters dates and meals and rejects ranges beyond 31 days',
    () {
      final journal = Journal(
        entries: [
          meal,
          Entry(id: 'w', kind: 'weight', day: '2026-11-26', data: {'kg': 70.0}),
        ],
      );
      final result = queryJournal(journal, {
        'start_day': '2026-11-25',
        'end_day': '2026-11-26',
        'meal': 'breakfast',
      });
      expect(result['count'], 1);
      expect(result['daily_meal_totals'], {
        '2026-11-25': {'kcal': 114.0},
      });
      expect(
        queryJournal(journal, {
          'start_day': '2026-11-25',
          'meal': 'lunch',
        })['count'],
        0,
      );
      expect(
        queryJournal(journal, {
          'start_day': '2026-01-01',
          'end_day': '2026-02-01',
        }).containsKey('error'),
        isTrue,
      );
      final latestWeight = queryJournal(journal, {
        'kind': 'weight',
        'limit': 1,
      });
      expect(latestWeight['entries'], [
        {'day': '2026-11-26', 'kind': 'weight', 'kg': 70.0},
      ]);
    },
  );

  test(
    'the agent returns query data on the matching tool ID and produces an answer',
    () async {
      final api = _AgentApi();
      final reply = await runAgentTurn(
        api: api,
        store: _AgentStore(),
        journal: Journal(entries: [meal]),
        config: const AiConfig(
          'custom',
          'https://example.invalid',
          'test',
          'test',
          true,
        ),
        thread: 'test',
        day: '2026-11-26',
        text: '昨天早餐吃了什么？',
        token: CancelToken(),
        onText: (_) {},
      );
      expect(reply.text, contains('燕麦'));
      expect(reply.drafts, isEmpty);
      final lookup = api.requests.last.last;
      expect(lookup['role'], 'tool');
      expect(lookup['tool_call_id'], 'lookup-1');
      expect(jsonDecode(lookup['content'] as String)['count'], 1);
    },
  );

  test('DeepSeek thinking replays reasoning for the tool follow-up', () async {
    final api = _AgentApi(firstReply: const AiReply('', [
      AiToolCall('lookup-1', 'query_journal', '{"start_day":"2026-11-25"}'),
    ], reasoningContent: '需要查询日记。'));
    await runAgentTurn(
      api: api,
      store: _AgentStore(),
      journal: Journal(entries: [meal], messages: const [
        Message('user', 'user', '记早餐', thread: 'test'),
        Message('reply', 'assistant', '早餐是燕麦。', thread: 'test'),
      ]),
      config: const AiConfig('deepseek', 'https://example.invalid', 'model', 'key', true,
          reasoningEffort: ReasoningEffort.low),
      thread: 'test',
      day: '2026-11-26',
      text: '昨天早餐吃了什么？',
      token: CancelToken(),
      onText: (_) {},
    );
    expect(api.requests.first.any((message) => message['role'] == 'assistant'), isFalse);
    expect(api.requests.first.any((message) =>
        message['role'] == 'system' && (message['content'] as String).contains('早餐是燕麦。')),
        isTrue);
    final toolRequest = api.requests.last;
    expect(toolRequest[toolRequest.length - 2]['reasoning_content'], '需要查询日记。');
    expect(toolRequest.last['tool_call_id'], 'lookup-1');
  });

  test(
    'large histories are compacted in stages, preserve recent turns and reuse checkpoints',
    () async {
      final history = [
        for (var i = 0; i < 30; i++)
          Message('$i', i.isEven ? 'user' : 'assistant', '历史内容' * 250),
      ];
      var calls = 0;
      Future<String> summarize(String previous, String transcript) async {
        calls++;
        return '$previous 第 $calls 段';
      }

      final prepared = await prepareContext(
        history,
        requestTokens: 2000,
        previous: null,
        summarize: summarize,
      );
      expect(calls, greaterThan(1));
      expect(prepared.recent.first['role'], 'user');
      expect(prepared.recent.last['role'], 'assistant');
      final initialCalls = calls;
      final resumed = await prepareContext(
        history,
        requestTokens: 2000,
        previous: prepared.checkpoint,
        summarize: summarize,
      );
      expect(calls, initialCalls);
      expect(resumed.recent, prepared.recent);
    },
  );

  test('agent sends multiple attached photos in one user message', () async {
    final api = _AgentApi();
    await runAgentTurn(
      api: api,
      store: _AgentStore(),
      journal: const Journal(),
      config: const AiConfig(
        'custom',
        'https://example.invalid',
        'test',
        'test',
        false,
      ),
      thread: 'photos',
      day: '2026-11-27',
      text: '',
      imageDataUrls: const [
        'data:image/jpeg;base64,AAA',
        'data:image/png;base64,BBB',
        'data:image/webp;base64,CCC',
      ],
      token: CancelToken(),
      onText: (_) {},
    );
    final userMsg = api.requests.first.last;
    final content = userMsg['content'] as List;
    expect(content.length, 4);
    expect((content[0] as Map)['text'], '请看看这些照片。');
    expect((content[1] as Map)['image_url'], {'url': 'data:image/jpeg;base64,AAA'});
    expect((content[2] as Map)['image_url'], {'url': 'data:image/png;base64,BBB'});
    expect((content[3] as Map)['image_url'], {'url': 'data:image/webp;base64,CCC'});
  });

  test('uncaptioned food photos default to the local date and meal', () async {
    for (final (hour, expectedMeal) in [
      (4, 'snack'), (5, 'breakfast'), (11, 'lunch'), (14, 'snack'),
      (17, 'dinner'), (21, 'snack'),
    ]) {
      final api = _AgentApi(reply: const AiReply('', [
        AiToolCall('meal-1', 'draft_record', '{"kind":"meal","day":"2026-11-26"}'),
      ]));
      final reply = await runAgentTurn(
        api: api,
        store: _AgentStore(),
        journal: const Journal(),
        config: const AiConfig('custom', 'https://example.invalid', 'test', 'test', true),
        thread: 'photos',
        day: '2026-11-27',
        localHour: hour,
        text: '',
        imageDataUrls: const ['data:image/jpeg;base64,AAA'],
        token: CancelToken(),
        onText: (_) {},
      );
      expect(api.requests.single.first['content'], contains('（$expectedMeal）'));
      expect(reply.drafts.single['day'], '2026-11-27');
      expect(reply.drafts.single['meal'], expectedMeal);
    }
  });
}
