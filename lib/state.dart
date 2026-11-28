import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ai.dart';
import 'chat_agent.dart';
import 'language.dart';
import 'models.dart';
import 'store.dart';

final storeProvider = Provider((ref) => JournalStore());
final dioProvider = Provider((ref) {
  final dio = createDio();
  ref.onDispose(() => dio.close(force: true));
  return dio;
});
final apiProvider = Provider((ref) => AiApi(
  ref.watch(dioProvider),
  onUsage: (model, usage) async {
    try {
      await ref.read(storeProvider).addUsage(model, usage);
      ref.invalidate(usageProvider);
    } catch (_) {
      // Usage statistics must never interrupt a chat turn.
    }
  },
));
final usageProvider = FutureProvider((ref) => ref.watch(storeProvider).readUsage());
final configProvider = FutureProvider((ref) => ref.watch(storeProvider).readConfig());
final journalProvider = FutureProvider((ref) => ref.watch(storeProvider).readJournal());
final packsProvider = FutureProvider((ref) => ref.watch(storeProvider).installedPacks());
final onboardingProvider = FutureProvider((ref) async =>
    await ref.watch(storeProvider).setting('onboardingComplete') == '1');
final threadProvider = StateProvider<String>((ref) => legacyThread);
final languageProvider = FutureProvider<AppLanguage>((ref) async {
  try {
    final saved = await ref.watch(storeProvider).setting('language');
    return AppLanguage.values.firstWhere((language) => language.name == saved,
      orElse: () => AppLanguage.simplified);
  } catch (_) {
    return AppLanguage.simplified;
  }
});

class ChatStatus {
  const ChatStatus({this.busy = false, this.text = '', this.error, this.thread});
  final bool busy;
  final String text;
  final String? error;
  final String? thread;
}

final chatProvider = NotifierProvider<ChatController, ChatStatus>(ChatController.new);

class ChatController extends Notifier<ChatStatus> {
  CancelToken? _cancel;
  Completer<void>? _turnDone;
  int _replacement = 0;

  @override
  ChatStatus build() {
    ref.onDispose(stop);
    return const ChatStatus();
  }

  void stop() {
    _replacement++;
    _cancel?.cancel();
  }

  Future<void> send(String text, AiConfig config, {
    required String thread,
    List<String> imageDataUrls = const [],
    bool interrupt = false,
  }) async {
    final input = text.trim();
    if (input.isEmpty && imageDataUrls.isEmpty) return;
    final now = DateTime.now();
    final previous = _turnDone;
    if (previous != null) {
      if (!interrupt || state.thread != thread) return;
      final replacement = ++_replacement;
      _cancel?.cancel();
      // Let the previous turn finish any journal write before reading history.
      await previous.future;
      if (replacement != _replacement) return;
    }
    final done = Completer<void>();
    _turnDone = done;
    final token = CancelToken();
    _cancel = token;
    state = ChatStatus(busy: true, thread: thread);
    final store = ref.read(storeProvider);
    try {
      final journal = await store.readJournal();
      final api = ref.read(apiProvider);
      final language = ref.read(languageProvider).valueOrNull ?? AppLanguage.simplified;
      final needsTitle = !journal.conversationTitles.containsKey(thread) &&
          !journal.conversation(thread).any((message) => message.role == 'user');
      if (needsTitle) {
        await store.renameConversation(thread, language.translate(input.isEmpty ? '照片记录' : '新对话'));
      }
      final loggedInput = imageDataUrls.isEmpty ? input : [if (input.isNotEmpty) input, imageDataUrls.length == 1 ? '［已发送照片］' : '［已发送 ${imageDataUrls.length} 张照片］'].join('\n');
      await store.addMessage(Message(newId(), 'user', loggedInput, thread: thread));
      ref.invalidate(journalProvider);
      if (needsTitle && input.isNotEmpty && !token.isCancelled) {
        final title = await Future.any<String?>([
          _generateTitle(api, config, input, language, token),
          token.whenCancel.then((_) => null),
        ]);
        if (title != null && !token.isCancelled) {
          await store.renameConversation(thread, title);
          ref.invalidate(journalProvider);
        }
      }
      if (token.isCancelled) return;
      final day = dayKey(now);
      final reply = await Future.any([
        runAgentTurn(
          api: api, store: store, journal: journal, config: config,
          thread: thread, day: day, text: input, imageDataUrls: imageDataUrls, token: token,
          replyLanguage: language.promptName,
          localHour: now.hour,
          onText: (delta) {
            if (!token.isCancelled) state = ChatStatus(busy: true, text: delta, thread: thread);
          },
        ),
        token.whenCancel.then((_) => null),
      ]);
      if (reply == null || token.isCancelled) return;
      final drafts = <Entry>[];
      for (final call in reply.drafts) {
        try {
          drafts.add(await _draftFromCall(store, call));
        } on FormatException {
          // One malformed proposal should not hide another complete proposal.
        }
      }
      if (token.isCancelled) return;
      final replyText = reply.text.trim();
      final dropped = reply.rejected || reply.drafts.length > drafts.length;
      if (drafts.isEmpty && reply.settingsDrafts.isEmpty) {
        await store.addMessage(Message(newId(), 'assistant', [
          if (replyText.isNotEmpty) replyText,
          if (dropped) '生成的记录字段不完整，请补充信息，或使用手动记录。',
        ].join('\n\n'), thread: thread));
      } else {
        for (final draft in reply.settingsDrafts) {
          if (token.isCancelled) return;
          await store.addMessage(Message(newId(), 'assistant', drafts.isEmpty ? replyText : '',
            settingsDraft: draft, thread: thread));
        }
        for (var index = 0; index < drafts.length; index++) {
          if (token.isCancelled) return;
          await store.addMessage(Message(newId(), 'assistant',
            index == 0
                ? [if (replyText.isNotEmpty) replyText, if (dropped) '部分记录需补充信息后重试。'].join('\n\n')
                : '',
            draft: drafts[index],
            thread: thread,
          ));
        }
      }
      state = const ChatStatus();
    } catch (error) {
      final message = imageDataUrls.isNotEmpty && error is DioException && const {400, 415, 422}.contains(error.response?.statusCode)
          ? '模型拒绝了照片请求。请在设置中选择支持看图的模型。'
          : apiError(error);
      state = token.isCancelled ? const ChatStatus() : ChatStatus(error: message, thread: thread);
    } finally {
      _cancel = null;
      _turnDone = null;
      done.complete();
      if (state.busy) state = const ChatStatus();
      ref.invalidate(journalProvider);
    }
  }

  Future<void> sample(String thread) async {
    final store = ref.read(storeProvider);
    final entry = Entry.fromJson({
      'id': newId(), 'kind': 'meal', 'day': dayKey(DateTime.now()),
      'data': {
        'meal': 'breakfast',
        'foods': [
          {'name': '燕麦', 'portion': '30 g', 'kcal': 114, 'protein': 4, 'carbs': 20, 'fat': 2,
            'source': '示例估算', 'estimated': true},
          {'name': '脱脂牛奶', 'portion': '250 ml', 'kcal': 85, 'protein': 8, 'carbs': 12, 'fat': 0,
            'source': '示例估算', 'estimated': true},
        ],
      },
    });
    await store.addMessage(Message(newId(), 'assistant', '这是一条离线演示。确认后会保存到当天的记录。',
        draft: entry, thread: thread));
    ref.invalidate(journalProvider);
  }
}

Future<String?> _generateTitle(AiApi api, AiConfig config, String input,
    AppLanguage language, CancelToken replyToken) async {
  final titleToken = CancelToken();
  replyToken.whenCancel.then((_) => titleToken.cancel());
  try {
    final response = await api.chat(config, [
      {
        'role': 'system',
        'content': 'Write only a short conversation title in ${language.promptName}. '
            'Summarize the topic of the first message in a few words. Do not answer the request, '
            'repeat the entire message, or include a prefix, quotes, or Markdown.',
      },
      {'role': 'user', 'content': String.fromCharCodes(input.runes.take(1200))},
    ], titleToken, (_) {}, useTools: false).timeout(const Duration(seconds: 5));
    final title = response.text.trim().split(RegExp(r'[\r\n]+')).first.trim();
    if (title.isEmpty || title == input) return null;
    return title.length <= maxConversationTitleLength
        ? title
        : title.substring(0, maxConversationTitleLength)
            .replaceFirst(RegExp(r'[\uD800-\uDBFF]$'), '').trimRight();
  } catch (_) {
    // A title failure should not prevent sending the actual question.
    return null;
  } finally {
    titleToken.cancel();
  }
}

Future<Entry> _draftFromCall(JournalStore store, Map<String, dynamic> call) async {
  final data = Map<String, dynamic>.of(call);
  if (call['kind'] == 'meal' && call['foods'] is List) {
    final foods = call['foods'] as List;
    if (foods.length > 30) throw const FormatException('食物条目过多');
    data['foods'] = await Future.wait(foods.map((raw) async {
      final food = object(raw);
      final matchedName = food['usdaName'];
      final source = food['usdaSource'];
      final grams = food['grams'];
      final exact = matchedName is String && grams is num && grams.isFinite && grams > 0 && grams <= 5000
          ? await store.findFood(matchedName, source: source is String ? source : null)
          : null;
      return {
        ...food,
        if (exact != null && grams is num)
          for (final key in ['kcal', 'protein', 'carbs', 'fat'])
            key: exact[key] is num ? (exact[key] as num) * grams / 100 : null,
        'source': exact == null ? 'AI 估算' : '${exact['source']} · AI 匹配',
        // The assistant's portion and food match still need confirmation.
        'estimated': true,
      };
    }));
  }
  return Entry.fromJson({'id': newId(), 'kind': call['kind'], 'day': call['day'], 'data': data});
}
