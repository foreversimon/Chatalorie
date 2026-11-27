import 'dart:convert';

import 'package:chatalorie/ai.dart';
import 'package:chatalorie/chat_agent.dart';
import 'package:chatalorie/chat_context.dart';
import 'package:chatalorie/journal_query.dart';
import 'package:chatalorie/models.dart';
import 'package:chatalorie/nutrition.dart';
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
  _AgentApi() : super(Dio());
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
    if (requests.length == 1) {
      return const AiReply('', [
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
}
