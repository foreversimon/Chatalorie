import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chatalorie/ai.dart';
import 'package:chatalorie/chat.dart';
import 'package:chatalorie/chat_voice.dart';
import 'package:chatalorie/config_form.dart';
import 'package:chatalorie/editor.dart';
import 'package:chatalorie/intake_plans.dart';
import 'package:chatalorie/language.dart';
import 'package:chatalorie/main.dart';
import 'package:chatalorie/models.dart';
import 'package:chatalorie/nutrition.dart';
import 'package:chatalorie/onboarding.dart';
import 'package:chatalorie/offline_voice.dart';
import 'package:chatalorie/records.dart';
import 'package:chatalorie/settings.dart';
import 'package:chatalorie/settings_draft.dart';
import 'package:chatalorie/state.dart';
import 'package:chatalorie/store.dart';
import 'package:chatalorie/style.dart';
import 'package:chatalorie/voice_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';

void main() {
  testWidgets('assistant replies render official exercise images inline', (tester) async {
    const imageUrl = 'https://raw.githubusercontent.com/yuhonas/free-exercise-db/main/exercises/Air_Bike/0.jpg';
    await tester.pumpWidget(ProviderScope(
      overrides: [
        configProvider.overrideWith((ref) async => null),
        journalProvider.overrideWith((ref) async => const Journal(messages: [
          Message('demo', 'assistant', '![动作示范](<$imageUrl>)'),
        ])),
      ],
      child: MaterialApp(home: Scaffold(body: ChatPage(onSetup: () {}))),
    ));
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate((widget) =>
        widget is Image && widget.image is NetworkImage &&
        (widget.image as NetworkImage).url == imageUrl), findsOneWidget);
  });

  testWidgets('installed data pack opens with browsable results', (tester) async {
    final store = _BrowsePackStore();
    await tester.pumpWidget(ProviderScope(
      overrides: [storeProvider.overrideWithValue(store)],
      child: const MaterialApp(home: Scaffold(body: PacksPage())),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('浏览数据'));
    await tester.pumpAndSettle();
    expect(store.terms, ['']);
    expect(find.text('Rice, white'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '白米饭');
    await tester.pumpAndSettle();
    expect(store.terms, ['', '白米饭']);
  });

  testWidgets('meal card shows per-food grams and complete totals', (tester) async {
    final entry = Entry.fromJson({
      'id': 'meal', 'kind': 'meal', 'day': '2026-11-27',
      'data': {
        'meal': 'breakfast',
        'foods': [
          {'name': '燕麦', 'portion': '30 g', 'kcal': 114, 'protein': 4,
            'carbs': 20, 'fat': 2, 'source': 'AI 估算'},
          {'name': '脱脂牛奶', 'portion': '250 ml', 'kcal': 85, 'protein': 8,
            'fat': 0, 'source': 'AI 估算'},
        ],
      },
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Center(child: SizedBox(
        width: 220,
        child: EntryDetails(entry: entry),
      ))),
    ));
    expect(find.text('蛋白质 4 g'), findsOneWidget);
    expect(find.text('碳水 20 g'), findsOneWidget);
    expect(find.text('脂肪 0 g'), findsOneWidget);
    expect(find.text('蛋白质 12 g'), findsOneWidget);
    expect(find.text('碳水 —'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'records calendar defaults to a week and can expand to the month',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            journalProvider.overrideWith((ref) async => const Journal()),
          ],
          child: MaterialApp(
            theme: appTheme(),
            home: const Scaffold(body: RecordsPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final today = DateTime.now();
      DateTime shift(int days) =>
          DateTime(today.year, today.month, today.day + days);
      Finder dateCell(DateTime date) =>
          find.byKey(ValueKey('record-date-${dayKey(date)}'));
      final cells = find.byWidgetPredicate((widget) {
        final key = widget.key;
        return key is ValueKey<String> && key.value.startsWith('record-date-');
      });
      final toggle = find.byKey(const ValueKey('record-calendar-toggle'));
      final card = find.byKey(const ValueKey('record-calendar-card'));
      expect(
        tester.widget<InkWell>(card).splashFactory,
        NoSplash.splashFactory,
      );
      final calendarSurface = find.ancestor(
        of: card,
        matching: find.byType(Surface),
      );
      Color? calendarColor() => tester.widget<Surface>(calendarSurface).color;
      expect(calendarColor(), panel);
      expect(find.byIcon(Icons.expand_more_rounded), findsNothing);
      expect(cells, findsNWidgets(7));
      expect(
        tester.getTopLeft(toggle).dx,
        closeTo(tester.getTopLeft(find.text('周一')).dx, 0.5),
      );
      final monday = 1 - today.weekday;
      expect(dateCell(shift(monday)), findsOneWidget);
      expect(dateCell(shift(monday + 6)), findsOneWidget);
      expect(
        tester.getCenter(find.byTooltip('下一周')).dx,
        closeTo(tester.getCenter(dateCell(shift(monday + 6))).dx, 0.5),
      );
      await tester.tapAt(tester.getTopLeft(card) + const Offset(28, 8));
      await tester.pump();
      final pressedColor = calendarColor();
      expect(pressedColor, isNot(panel));
      await tester.pump(const Duration(milliseconds: 100));
      expect(calendarColor(), isNot(pressedColor));
      expect(calendarColor(), isNot(panel));
      await tester.pumpAndSettle();
      expect(calendarColor(), panel);
      expect(cells.evaluate().length, greaterThan(7));
      await tester.tap(find.text('周三'));
      await tester.pumpAndSettle();
      expect(cells, findsNWidgets(7));
      await tester.tap(find.byTooltip('上一周'));
      await tester.pumpAndSettle();
      expect(cells, findsNWidgets(7));
      expect(dateCell(shift(monday - 7)), findsOneWidget);
      expect(dateCell(today), findsNothing);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(cells.evaluate().length, greaterThan(7));
      expect(find.byTooltip('上个月'), findsOneWidget);
      await tester.tap(find.byTooltip('下个月'));
      await tester.pumpAndSettle();
      final viewedMonth = DateTime(shift(-7).year, shift(-7).month + 1);
      expect(dateCell(viewedMonth), findsOneWidget);
      await tester.tap(dateCell(viewedMonth));
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(cells, findsNWidgets(7));
      expect(dateCell(viewedMonth), findsOneWidget);

      await tester.tap(find.text('今天'));
      await tester.pumpAndSettle();
      expect(dateCell(today), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('chat names a new session and supports swipe rename and delete', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final store = _SessionStore();
    final api = _SessionApi(store);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          storeProvider.overrideWithValue(store),
          apiProvider.overrideWithValue(api),
          configProvider.overrideWith(
            (ref) async => const AiConfig(
              'test',
              'https://example.com',
              'model',
              'key',
              true,
            ),
          ),
        ],
        child: MaterialApp(
          theme: appTheme(),
          home: Scaffold(body: ChatPage(onSetup: () {})),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final frame = find.byKey(const ValueKey('chat-composer-frame'));
    final input = find.byKey(const ValueKey('chat-composer-input'));
    final attach = find.byTooltip('添加到对话');
    final send = find.byTooltip('发送');
    BorderRadiusGeometry? radius() =>
        (tester.widget<AnimatedContainer>(frame).decoration as BoxDecoration)
            .borderRadius;
    expect(radius(), BorderRadius.circular(28));
    final collapsedHeight = tester.getSize(frame).height;
    final collapsedInputWidth = tester.getSize(input).width;
    final collapsedFrame = tester.getRect(frame);
    final attachRect = tester.getRect(attach);
    expect(
      attachRect.top - collapsedFrame.top,
      closeTo(collapsedFrame.bottom - attachRect.bottom, 0.5),
    );
    expect(
      tester.getRect(input).left,
      greaterThan(tester.getCenter(attach).dx),
    );
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 65));
    final midHeight = tester.getSize(frame).height;
    final midInputWidth = tester.getSize(input).width;
    expect(midHeight, greaterThan(collapsedHeight));
    expect(midInputWidth, greaterThan(collapsedInputWidth));
    await tester.pumpAndSettle();
    expect(tester.getSize(frame).height, greaterThan(midHeight));
    expect(tester.getSize(input).width, greaterThan(midInputWidth));
    expect(radius(), BorderRadius.circular(14));
    expect(
      tester.getRect(input).bottom,
      lessThanOrEqualTo(tester.getRect(attach).top),
    );
    expect(tester.getCenter(attach).dy, closeTo(tester.getCenter(find.byTooltip('语音输入')).dy, 1));
    await tester.enterText(find.byType(TextField), '练完腿以后怎么安排晚餐？');
    await tester.pumpAndSettle();
    final sendButton = find.descendant(
      of: find.byKey(const ValueKey('chat-send-button')),
      matching: find.byType(IconButton),
    );
    expect(
      tester.widget<IconButton>(sendButton).style?.backgroundColor?.resolve({}),
      accent,
    );
    await tester.tap(send);
    await tester.pump();
    final stream = find.byKey(const ValueKey('stream'));
    expect(stream, findsOneWidget);
    final streamLeft = tester.getTopLeft(stream).dx;
    expect(streamLeft, 12);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(tester.getTopLeft(stream).dx, streamLeft);
    expect(find.text('可以安排一餐'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(api.requestsWithTools, [false, true]);
    expect(find.text('可以安排一餐均衡的晚餐。'), findsOneWidget);
    expect(find.text('清空对话'), findsNothing);
    expect(
      tester.getTopLeft(find.text('练完腿以后怎么安排晚餐？')).dy,
      lessThan(160),
    );
    expect(
      tester.getTopLeft(find.text('练完腿以后怎么安排晚餐？')).dy,
      lessThan(tester.getTopLeft(find.text('可以安排一餐均衡的晚餐。')).dy),
    );

    // Swiping right on chat page does nothing (cannot overscroll right).
    await tester.drag(find.text('可以安排一餐均衡的晚餐。'), const Offset(200, 0));
    await tester.pumpAndSettle();
    expect(find.text('练完腿以后怎么安排晚餐？'), findsOneWidget);

    // Swipe left directly on assistant reply text to navigate to sessions page.
    await tester.drag(find.text('可以安排一餐均衡的晚餐。'), const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(find.text('练完腿以后怎么安排晚餐？'), findsNothing);
    expect(find.byIcon(Icons.chat_bubble_outline_rounded), findsNothing);
    expect(find.byKey(const ValueKey('new-chat-outline')), findsOneWidget);
    final title = find.text('训练后晚餐');
    expect(tester.widget<Text>(title).maxLines, 1);
    expect(tester.widget<Text>(title).overflow, TextOverflow.ellipsis);
    final selectedCard = tester.widget<AnimatedContainer>(
      find.ancestor(of: title, matching: find.byType(AnimatedContainer)),
    );
    final selectedDecoration = selectedCard.decoration as BoxDecoration;
    expect(selectedDecoration.border, isNull);
    expect(selectedDecoration.color, isNot(panel));

    // Swiping right on a closed session item navigates back to chat page.
    await tester.drag(title, const Offset(200, 0));
    await tester.pumpAndSettle();
    expect(find.text('练完腿以后怎么安排晚餐？'), findsOneWidget);

    // Tap sessions tab to return to sessions page.
    await tester.tap(find.text('会话'));
    await tester.pumpAndSettle();
    expect(title, findsOneWidget);

    final titleLeft = tester.getTopLeft(title).dx;
    final swipe = await tester.startGesture(tester.getCenter(title));
    await swipe.moveBy(const Offset(-25, 0));
    await swipe.moveBy(const Offset(-35, 0));
    await tester.pump();
    final midTitleLeft = tester.getTopLeft(title).dx;
    expect(midTitleLeft, lessThan(titleLeft));
    await swipe.moveBy(const Offset(-75, 0));
    await swipe.up();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(title).dx, closeTo(titleLeft - 112, 1.0));
    expect(
      tester.getCenter(find.byTooltip('编辑标题')).dx,
      greaterThan(tester.getCenter(title).dx),
    );
    await tester.tap(find.byTooltip('编辑标题'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '练腿日饮食');
    await tester.tap(find.text('确认保存'));
    await tester.pumpAndSettle();
    expect(find.text('练腿日饮食'), findsOneWidget);
    final backup = decodeBackup(await store.exportJson());
    expect(backup.conversations[legacyThread], '练腿日饮食');

    await tester.drag(find.text('练腿日饮食'), const Offset(-130, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('删除会话'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(find.text('暂无对话'), findsOneWidget);
    expect(store.messages, isEmpty);
    expect(store.titles, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('voice keeps listening, attaches photos and interrupts a reply', (
    tester,
  ) async {
    const channel = MethodChannel('chatalorie/chat_voice');
    const codec = StandardMethodCodec();
    final messenger = tester.binding.defaultBinaryMessenger;
    late int session;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'start') session = call.arguments['session'] as int;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final fixture = Directory.systemTemp.createTempSync('chat-voice-photo');
    addTearDown(() => fixture.deleteSync(recursive: true));
    final photo = File('${fixture.path}/photo.png')..writeAsBytesSync(base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==',
    ));
    const picker = MethodChannel('plugins.flutter.io/image_picker');
    messenger.setMockMethodCallHandler(picker, (call) async =>
        call.method == 'pickMultiImage' ? [photo.path] : null);
    addTearDown(() => messenger.setMockMethodCallHandler(picker, null));

    Future<void> event(String type, [Map<String, Object> fields = const {}, int? id]) async {
      await messenger.handlePlatformMessage(
        channel.name,
        codec.encodeMethodCall(MethodCall('event', {
          'session': id ?? session,
          'type': type,
          ...fields,
        })),
        (_) {},
      );
      await tester.pump();
    }

    final store = _SessionStore();
    final api = _VoiceSessionApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          storeProvider.overrideWithValue(store),
          apiProvider.overrideWithValue(api),
          configProvider.overrideWith(
            (ref) async => const AiConfig('test', 'https://example.com', 'model', 'key', true),
          ),
        ],
        child: MaterialApp(theme: appTheme(), home: Scaffold(body: ChatPage(onSetup: () {}))),
      ),
    );
    await tester.pumpAndSettle();

    final input = find.byType(TextField);
    await tester.enterText(input, '保留的草稿');
    await tester.pumpAndSettle();
    expect(find.byTooltip('发送'), findsOneWidget);
    tester.widget<TextField>(input).focusNode!.unfocus();
    await tester.pumpAndSettle();

    final voice = find.byTooltip('语音输入');
    final voiceButton = tester.widget<IconButton>(
      find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == '语音输入',
      ),
    );
    expect(voiceButton.style?.backgroundColor?.resolve({}), accent);
    await tester.tap(voice);
    await tester.pump();
    expect(input, findsNothing);
    expect(find.byKey(const ValueKey('chat-voice-composer')), findsOneWidget);
    await event('ready', {'clientEndpoint': true});
    await event('partial', {'text': '今天练腿'});
    await event('level', {'level': 0.7});
    await tester.pump(const Duration(milliseconds: 960));
    expect(calls, contains('finish'));
    expect(api.turns, isEmpty);
    await event('result', {'text': '今天练腿'});
    final firstSession = session;
    await tester.pump(const Duration(milliseconds: 300));
    await event('result', {'text': '重复回调'}, firstSession);
    expect(find.text('今天练腿'), findsOneWidget);
    expect(api.turns, hasLength(1));
    expect(api.firstToken!.isCancelled, isFalse);
    expect(session, isNot(firstSession));

    final composer = find.byKey(const ValueKey('chat-voice-composer'));
    await tester.tap(find.byTooltip('添加到对话'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('chat-attachment-menu')), findsOneWidget);
    expect(composer, findsOneWidget);
    expect(find.text('拍照'), findsOneWidget);
    await tester.tap(find.text('相册'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final thumbnail = find.byType(Image);
    for (var attempt = 0; attempt < 10 && thumbnail.evaluate().isEmpty; attempt++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump(const Duration(milliseconds: 500));
    expect(thumbnail, findsOneWidget);
    expect(tester.getBottomLeft(thumbnail).dy, lessThan(tester.getTopLeft(composer).dy));
    expect(api.firstToken!.isCancelled, isFalse);

    await event('ready');
    await event('partial', {'text': '看看这张照片'});
    expect(api.firstToken!.isCancelled, isFalse);
    await event('processing');
    await event('result', {'text': '看看这张照片'});
    expect(api.firstToken!.isCancelled, isTrue);
    expect(api.turns, hasLength(2));
    final content = api.turns.last.last['content'] as List;
    expect(content.first, {'type': 'text', 'text': '看看这张照片'});
    expect(content.last['type'], 'image_url');
    api.firstReply.complete(const AiReply('旧回答不应该显示', []));
    await tester.pump(const Duration(milliseconds: 300));
    expect(composer, findsOneWidget);
    expect(find.text('旧回答不应该显示'), findsNothing);
    expect(find.text('重复回调'), findsNothing);

    await tester.tap(find.byTooltip('取消语音输入'));
    await tester.pump();
    await event('result', {'text': '取消后的回调'});
    await tester.pumpAndSettle();
    expect(find.text('取消后的回调'), findsNothing);
    expect(composer, findsNothing);
    expect(tester.widget<TextField>(input).controller!.text, '保留的草稿');
    expect(api.turns, hasLength(2));
  });

  testWidgets('unavailable system speech switches to offline only once', (
    tester,
  ) async {
    const channel = MethodChannel('chatalorie/chat_voice');
    const codec = StandardMethodCodec();
    final messenger = tester.binding.defaultBinaryMessenger;
    late int session;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      session = call.arguments['session'] as int;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    Future<void> event(String type, [Map<String, Object> fields = const {}]) async {
      await messenger.handlePlatformMessage(
        channel.name,
        codec.encodeMethodCall(MethodCall('event', {
          'session': session,
          'type': type,
          ...fields,
        })),
        (_) {},
      );
      await tester.pump();
    }

    final results = <String>[];
    final errors = <String>[];
    late _TestOfflineVoice offline;
    final voice = ChatVoice(
      onResult: results.add,
      onError: errors.add,
      installedModel: () async => (model: 'model', tokens: 'tokens', vad: 'vad'),
      offlineVoice: (onReady, onEvent) =>
          offline = _TestOfflineVoice(onReady: onReady, onEvent: onEvent),
    );
    addTearDown(voice.dispose);

    await voice.start('zh-CN');
    await event('error', {'code': 'unavailable'});
    expect(calls, ['start', 'cancel', 'startOffline']);
    await event('result', {'text': '迟到的系统结果'});
    await event('offlineReady');
    await event('audio', {'pcm': Uint8List.fromList([0, 0])});
    expect(offline.acceptedFrames, 1);
    offline.onEvent('speech', null);
    offline.onEvent('processing', null);
    expect(voice.stage, ChatVoiceStage.transcribing);
    offline.onEvent('result', '三组深蹲');
    offline.onEvent('result', '重复结果');
    expect(results, ['三组深蹲']);
    expect(errors, isEmpty);

    await voice.start('zh-CN');
    await event('error', {'code': 'permission'});
    expect(errors, ['permission']);
    expect(calls.where((call) => call == 'startOffline'), hasLength(1));
  });

  testWidgets('chat settings proposals require tapping the confirmation card', (
    tester,
  ) async {
    final store = _DraftStore();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          storeProvider.overrideWithValue(store),
          configProvider.overrideWith((ref) async => null),
        ],
        child: MaterialApp(
          theme: appTheme(),
          home: Scaffold(body: ChatPage(onSetup: () {})),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('修改身体资料'), findsOneWidget);
    expect(store.confirmations, 0);
    await tester.tap(find.text('确认修改'));
    await tester.pumpAndSettle();
    expect(store.confirmations, 1);
    expect(find.text('已确认'), findsOneWidget);
    expect(find.text('确认修改'), findsNothing);
  });
  testWidgets(
    'model dropdown lists models and the connection test shows a resettable check',
    (tester) async {
      final api = _ConnectionApi();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiProvider.overrideWithValue(api)],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ConfigForm(
                  existing: const AiConfig(
                    'deepseek',
                    'https://api.deepseek.com',
                    'old-model',
                    'key',
                    true,
                  ),
                  onConnect: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byTooltip('选择模型'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('listed-model'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('测试连接'));
      await tester.pumpAndSettle();
      expect(api.tested, 'listed-model');
      expect(find.byIcon(Icons.check), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'manual');
      await tester.pumpAndSettle();
      expect(find.text('测试连接'), findsOneWidget);
    },
  );

  testWidgets('English and Traditional Chinese localize the settings labels', (
    tester,
  ) async {
    for (final (language, expected) in [
      (AppLanguage.english, 'Model connection'),
      (AppLanguage.traditional, '模型連線'),
    ]) {
      await tester.pumpWidget(
        AppLanguageScope(
          language: language,
          child: MaterialApp(home: Scaffold(body: const AppText('模型连接'))),
        ),
      );
      expect(find.text(expected), findsOneWidget);
    }
  });
  testWidgets('intake plans page enables exactly one named plan', (
    tester,
  ) async {
    final store = _PlanStore();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [storeProvider.overrideWithValue(store)],
        child: MaterialApp(theme: appTheme(), home: const IntakePlansPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('已启用'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, '启用'));
    await tester.pumpAndSettle();
    expect(store.plans.active.name, '训练周');
    expect(find.text('已启用'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, '启用'), findsOneWidget);
  });
  testWidgets('custom plan edits calories and shows grams on a narrow screen', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);

    final plan = SavedIntakePlan(
      id: 'weekly',
      name: '我的计划',
      targets: List.generate(7, (_) => IntakeTarget()),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(compact: true),
        home: IntakePlanEditor(
          initial: plan,
          defaults: IntakeTarget(),
          automaticCalories: 2000,
          onSave: (_) async {},
        ),
      ),
    );
    expect(find.text('我的计划'), findsOneWidget);
    final monday = find.byKey(const ValueKey('intake-day-1'));
    await tester.tap(find.descendant(of: monday, matching: find.text('周一')));
    await tester.pumpAndSettle();
    final calories = find
        .descendant(of: monday, matching: find.byType(TextField))
        .first;
    await tester.enterText(calories, '2400');
    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    await tester.pumpAndSettle();

    expect(find.text('碳水 300 g'), findsOneWidget);
    expect(find.text('蛋白质 150 g'), findsOneWidget);
    expect(find.text('脂肪 67 g'), findsOneWidget);
    expect(
      tester.getRect(find.text('热量')).bottom,
      lessThan(tester.getRect(calories).center.dy),
    );
    expect(
      tester.widget<TextField>(calories).decoration?.label,
      isA<AppText>(),
    );
    final floatingLabel = find.text('热量');
    final frame = find.ancestor(
      of: floatingLabel,
      matching: find.byType(FloatingField),
    );
    expect(
      tester.getTopLeft(floatingLabel).dy,
      greaterThanOrEqualTo(tester.getTopLeft(frame).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'narrow nutrition editor reserves the floating body-fat label painting area',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(300, 620);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: appTheme(compact: true),
            home: Scaffold(
              body: ContentColumn(
                children: [
                  Surface(
                    child: NutritionForm(
                      initial: NutritionProfile(
                        male: true,
                        age: 29,
                        kg: 70,
                        cm: 173,
                        activity: Activity.active,
                        goal: FitnessGoal.maintain,
                        bodyFat: 20,
                      ),
                      onSaved: () {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final section = find.text('体脂（选填）');
      await tester.ensureVisible(section);
      await tester.tap(section);
      await tester.pumpAndSettle();
      final label = find.text('当前体脂');
      final field = find.byWidgetPredicate(
        (widget) => widget is TextField && widget.controller?.text == '20.0',
      );
      await tester.ensureVisible(field);
      await tester.tap(field);
      tester.view.viewInsets = const FakeViewPadding(bottom: 230);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(label).bottom,
        lessThan(tester.getRect(field).center.dy),
      );
      expect(tester.widget<TextField>(field).decoration?.label, isA<AppText>());
      final floatingLabel = label;
      final frame = find.ancestor(
        of: floatingLabel,
        matching: find.byType(FloatingField),
      );
      expect(
        tester.getTopLeft(floatingLabel).dy,
        greaterThanOrEqualTo(tester.getTopLeft(frame).dy),
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'app switches typography by viewport width without changing text scaling',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            configProvider.overrideWith((ref) async => null),
            journalProvider.overrideWith((ref) async => const Journal()),
            packsProvider.overrideWith((ref) async => <String>{}),
            onboardingProvider.overrideWith((ref) async => true),
          ],
          child: const ChatalorieApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Chatalorie'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('home-chat')));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      final composer = _composer();
      final narrow = tester.element(composer);
      expect(tester.widget<EditableText>(composer).style.fontFamily, appFontFamily);
      expect(Theme.of(narrow).textTheme.bodyLarge?.fontSize, 14);
      expect(Theme.of(narrow).textTheme.bodyLarge?.height, 1.35);
      final scaler = MediaQuery.textScalerOf(narrow);

      tester.view.physicalSize = const Size(800, 640);
      await tester.pumpAndSettle();
      final wide = tester.element(composer);
      expect(Theme.of(wide).textTheme.bodyLarge?.fontFamily, appFontFamily);
      expect(Theme.of(wide).textTheme.bodyLarge?.fontSize, 16);
      expect(MediaQuery.textScalerOf(wide), scaler);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a narrow editor keeps its save button above the keyboard', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);

    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => editEntry(context),
                child: const Text('打开编辑'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开编辑'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('添加饮食'), findsOneWidget);

    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, '确认保存');
    expect(tester.getRect(save).bottom, lessThanOrEqualTo(380));
    expect(tester.getSize(save).width, greaterThan(260));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'compact chat opens a skill picker and inserts the selected mention',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            configProvider.overrideWith(
              (ref) async => const AiConfig(
                'test',
                'https://example.com',
                'model',
                'key',
                true,
              ),
            ),
            journalProvider.overrideWith(
              (ref) async => const Journal(
                messages: [Message('check', 'assistant', '今天的记录已保存。')],
              ),
            ),
          ],
          child: MaterialApp(
            theme: appTheme(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: Scaffold(body: ChatPage(onSetup: () {})),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('引用记录'), findsNothing);
      final plus = find.byTooltip('添加到对话');
      final anchor = tester.getCenter(plus);
      await tester.tap(plus);
      await tester.pumpAndSettle();
      final menu = tester.getRect(
        find.byKey(const ValueKey('chat-attachment-menu')),
      );
      expect(menu.width, greaterThanOrEqualTo(200));
      expect(menu.bottom, lessThanOrEqualTo(anchor.dy));
      expect(find.text('相册'), findsOneWidget);
      expect(find.text('连拍'), findsNothing);
      expect(find.text('多选'), findsNothing);
      expect(find.text('@记饮食'), findsNothing);
      await tester.tap(find.text('技能'));
      await tester.pumpAndSettle();
      expect(find.text('@记饮食'), findsOneWidget);
      expect(find.text('@记训练'), findsOneWidget);
      expect(find.text('@记体重'), findsOneWidget);
      await tester.tap(find.text('返回'));
      await tester.pumpAndSettle();
      expect(find.text('相册'), findsOneWidget);
      await tester.tap(find.text('技能'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('@记饮食'));
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(_composer()).controller.text, '@记饮食 ');
      // Typing @ also opens the inline skill picker.
      await tester.enterText(find.byType(TextField), '@');
      await tester.pumpAndSettle();
      expect(find.text('记训练'), findsOneWidget);
      await tester.tap(find.text('记训练'));
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(_composer()).controller.text, '@记训练 ');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'provider selection reveals the custom endpoint form on a narrow screen',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: appTheme(compact: true),
            home: Scaffold(
              body: ContentColumn(
                children: [Surface(child: ConfigForm(onConnect: () {}))],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Base URL'), findsNothing);
      expect(find.byType(SwitchListTile), findsNothing);
      expect(find.text('思考强度'), findsOneWidget);
      await tester.tap(find.text('低'));
      await tester.pumpAndSettle();
      expect(find.text('中'), findsNothing);
      await tester.tap(find.text('最高'));
      await tester.pumpAndSettle();
      expect(find.text('最高'), findsOneWidget);
      await tester.tap(find.text('DeepSeek'));
      await tester.pumpAndSettle();
      expect(find.text('OpenAI'), findsNothing);
      expect(find.text('Google Gemini'), findsNothing);
      expect(find.text('通义千问 · 中国内地'), findsNothing);
      expect(find.text('通义千问 · 国际'), findsNothing);
      await tester.tap(find.text('自定义 · OpenAI 兼容'));
      await tester.pumpAndSettle();
      expect(find.text('Base URL'), findsOneWidget);
      expect(find.text('低'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) => widget is TextField && !widget.readOnly,
        ),
        findsNWidgets(3),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'removed legacy provider falls back to custom endpoint with saved URL',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ConfigForm(
                  existing: const AiConfig(
                    'openai',
                    'https://api.openai.com/v1',
                    'gpt-4.1',
                    'key',
                    true,
                  ),
                  onConnect: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('自定义 · OpenAI 兼容'), findsOneWidget);
      expect(find.text('Base URL'), findsOneWidget);
      expect(find.text('https://api.openai.com/v1'), findsOneWidget);
      expect(find.text('模型默认'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'home dashboard renders hero cards and navigates to records and plans',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final store = _PlanStore();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            storeProvider.overrideWithValue(store),
            configProvider.overrideWith((ref) async => null),
            packsProvider.overrideWith((ref) async => <String>{}),
            onboardingProvider.overrideWith((ref) async => true),
          ],
          child: const ChatalorieApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-chat')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-trend')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-usage')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-plans')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-profile')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-packs')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('home-plans')));
      await tester.pump(const Duration(milliseconds: 120));
      // Mid-transition expand route is active without overflow.
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(find.text('三大营养素比例'), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
      final sliders = find.byType(Slider);
      expect(sliders, findsNWidgets(3));

      // Tapping and dragging sliders keeps macro ratios summing to 100%.
      await tester.ensureVisible(sliders.first);
      await tester.pumpAndSettle();
      await tester.tap(sliders.first);
      await tester.pumpAndSettle();
      await tester.drag(sliders.first, const Offset(60, 0));
      await tester.pumpAndSettle();
      await tester.drag(sliders.at(1), const Offset(-40, 0));
      await tester.pumpAndSettle();
      expect(find.text('100%'), findsOneWidget);

      // Popping back collapses cleanly to HomePage.
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-chat')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('home trend shares a zero baseline and uses each day’s target', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final today = DateTime.now();
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    final missing = DateTime(today.year, today.month, today.day - 2);
    double goalFor(DateTime day) => 1500 + day.weekday * 100.0;
    Entry meal(DateTime day, int kcal) => Entry.fromJson({
      'id': dayKey(day),
      'kind': 'meal',
      'day': dayKey(day),
      'data': {
        'meal': 'lunch',
        'foods': [
          {
            'name': '米饭',
            'portion': '1 份',
            'kcal': kcal,
            'protein': 101,
            'carbs': 101,
            'fat': 101,
            'source': '手动输入',
          },
        ],
      },
    });

    final plan = SavedIntakePlan(
      id: 'weekly-trend',
      name: '训练周',
      targets: List.generate(
        7,
        (i) => IntakeTarget(calories: 1600 + i * 100.0),
      ),
    );
    final journal = Journal(
      entries: [meal(yesterday, 246), meal(today, 5231)],
      intakePlans: IntakePlans.fromLegacy(null).save(plan).activate(plan.id),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          journalProvider.overrideWith((ref) async => journal),
          packsProvider.overrideWith((ref) async => <String>{}),
          onboardingProvider.overrideWith((ref) async => true),
          languageProvider.overrideWith((ref) async => AppLanguage.simplified),
        ],
        child: const ChatalorieApp(),
      ),
    );
    await tester.pumpAndSettle();

    Finder bar(DateTime day) =>
        find.byKey(ValueKey('trend-intake-${dayKey(day)}'));
    Finder target(DateTime day) {
      final date = dayKey(day).substring(5).replaceAll('-', '/');
      return find.byTooltip('$date 当日目标 ${goalFor(day).round()} kcal');
    }

    final baseline = tester.getRect(find.byKey(const ValueKey('trend-plot')));
    final lowBar = tester.getRect(bar(yesterday));
    final highBar = tester.getRect(bar(today));
    expect(lowBar.bottom, baseline.bottom);
    expect(highBar.bottom, baseline.bottom);
    expect(highBar.height / lowBar.height, closeTo(5231 / 246, 0.001));
    expect(bar(missing), findsNothing);
    expect(target(missing), findsOneWidget);
    Offset marker(DateTime day) =>
        tester.getCenter(find.byKey(ValueKey('trend-target-${dayKey(day)}')));
    final todayTarget = marker(today);
    final yesterdayTarget = marker(yesterday);
    expect(todayTarget.dx, closeTo(highBar.center.dx, 0.001));
    expect(
      baseline.bottom - todayTarget.dy,
      closeTo(highBar.height * goalFor(today) / 5231, 0.001),
    );
    expect(todayTarget.dy, isNot(yesterdayTarget.dy));
    expect(find.text('今日目标 ${goalFor(today).round()}'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_outward_rounded), findsNothing);
    expect(find.text('23.5%'), findsNothing);
    expect(find.text('52.9%'), findsNothing);
    final macroLabels = ['P 101g', 'C 101g', 'F 101g'];
    for (final label in macroLabels) {
      expect(find.text(label), findsOneWidget);
    }
    final macroBar = find.byKey(const ValueKey('home-pcf-bar'));
    final segments = find.descendant(
      of: macroBar,
      matching: find.byType(ColoredBox),
    );
    expect(
      tester
          .widgetList<ColoredBox>(segments)
          .skip(1)
          .map((segment) => segment.color),
      [proteinColor, carbsColor, fatColor],
    );
    expect(
      tester.getSize(segments.at(3)).width / tester.getSize(macroBar).width,
      closeTo(9 / 17, 0.001),
    );
    expect(find.textContaining('超出'), findsNothing);
    expect(find.text('当日目标'), findsNothing);
    final mainCalories = find.descendant(
      of: find.byKey(const ValueKey('home-chat')),
      matching: find.text('5231'),
    );
    expect(tester.widget<Text>(mainCalories).style?.color, amber);

    await tester.ensureVisible(find.byKey(const ValueKey('home-trend')));
    await tester.tap(find.byKey(const ValueKey('home-trend')));
    await tester.pumpAndSettle();
    expect(find.text('23.5%'), findsNWidgets(2));
    expect(find.text('52.9%'), findsOneWidget);
    expect(find.text('超出 ${5231 - goalFor(today).round()}'), findsOneWidget);
    expect(target(today), findsOneWidget);
    final recordsPlot = tester.getRect(
      find.byKey(const ValueKey('trend-plot')),
    );
    final recordsBar = tester.getRect(bar(today));
    expect(recordsBar.bottom, recordsPlot.bottom);
    expect(
      recordsPlot.bottom - marker(today).dy,
      closeTo(recordsBar.height * goalFor(today) / 5231, 0.001),
    );
    final macroFills = find.descendant(
      of: find.byType(MacroBar),
      matching: find.byType(DecoratedBox),
    );
    expect(macroFills, findsNWidgets(3));
    expect(tester.getSize(macroFills.first).height, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('app recovers cleanly from an initial 0x0 Android viewport', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size.zero;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          configProvider.overrideWith((ref) async => null),
          journalProvider.overrideWith((ref) async => const Journal()),
          packsProvider.overrideWith((ref) async => <String>{}),
          onboardingProvider.overrideWith((ref) async => true),
        ],
        child: const ChatalorieApp(),
      ),
    );
    await tester.pump();
    tester.view.physicalSize = const Size(411, 915);
    await tester.pumpAndSettle();
    expect(find.text('Chatalorie'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('home usage tile opens usage page with cached/uncached/output breakdown and clear', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final today = DateTime.now();
    final threeDaysAgo = DateTime(today.year, today.month, today.day - 3);
    final fortyDaysAgo = DateTime(today.year, today.month, today.day - 40);
    final store = _UsageStore([
      UsageRecord(
        dayKey(today),
        'deepseek-chat',
        const TokenUsage(input: 1200, cached: 800, output: 300, requests: 2),
      ),
      UsageRecord(
        dayKey(threeDaysAgo),
        'gpt-4o-mini',
        const TokenUsage(input: 2000, cached: 500, output: 500, requests: 3),
      ),
      UsageRecord(
        dayKey(fortyDaysAgo),
        'claude-sonnet',
        const TokenUsage(input: 4000, cached: 1000, output: 1000, requests: 1),
      ),
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          storeProvider.overrideWithValue(store),
          configProvider.overrideWith((ref) async => null),
          journalProvider.overrideWith((ref) async => const Journal()),
          packsProvider.overrideWith((ref) async => <String>{}),
          onboardingProvider.overrideWith((ref) async => true),
          languageProvider.overrideWith((ref) async => AppLanguage.simplified),
        ],
        child: const ChatalorieApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('home-records')), findsNothing);
    expect(find.byKey(const ValueKey('home-usage')), findsOneWidget);
    expect(find.text('1.5K tokens'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('home-usage')));
    await tester.pumpAndSettle();

    // Default period is 7 days: 1500 + 2500 = 4,000 tokens.
    expect(find.byKey(const ValueKey('usage-total')), findsOneWidget);
    expect(find.text('4,000'), findsOneWidget);
    expect(find.text('输入 · 缓存命中'), findsOneWidget);
    expect(find.text('输入 · 未缓存'), findsOneWidget);
    expect(find.text('输出'), findsOneWidget);
    expect(find.text('输入合计'), findsOneWidget);
    expect(find.byKey(const ValueKey('usage-model-deepseek-chat')), findsOneWidget);
    expect(find.byKey(const ValueKey('usage-model-gpt-4o-mini')), findsOneWidget);
    expect(find.byKey(const ValueKey('usage-model-claude-sonnet')), findsNothing);

    // Switch to 今日 -> 1,500 tokens.
    await tester.tap(find.text('今日'));
    await tester.pumpAndSettle();
    expect(find.text('1,500'), findsOneWidget);
    expect(find.byKey(const ValueKey('usage-model-gpt-4o-mini')), findsNothing);

    // Switch to 全部 -> 4,000 + 5,000 = 9,000 tokens.
    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle();
    expect(find.text('9,000'), findsOneWidget);
    expect(find.byKey(const ValueKey('usage-model-claude-sonnet')), findsOneWidget);

    // Clear usage stats.
    await tester.ensureVisible(find.byKey(const ValueKey('usage-clear')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('usage-clear')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();

    expect(store.records, isEmpty);
    expect(find.text('这段时间还没有用量'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings page opens GitHub repository link', (tester) async {
    final opened = <Uri>[];
    var shouldOpen = true;
    String? copiedText;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedText = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          configProvider.overrideWith((ref) async => null),
          languageProvider.overrideWith((ref) async => AppLanguage.simplified),
        ],
        child: MaterialApp(
          theme: appTheme(),
          home: Scaffold(
            body: SettingsPage(
              openUrl: (uri) async {
                opened.add(uri);
                return shouldOpen;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final repoTile = find.text('GitHub 仓库');
    await tester.scrollUntilVisible(
      repoTile,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(repoTile, findsOneWidget);

    await tester.tap(repoTile);
    await tester.pumpAndSettle();

    expect(opened, [Uri.parse('https://github.com/foreversimon/Chatalorie')]);

    shouldOpen = false;
    await tester.tap(repoTile);
    await tester.pumpAndSettle();

    expect(copiedText, 'https://github.com/foreversimon/Chatalorie');
    expect(find.text('无法打开浏览器，已复制链接'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _UsageStore extends JournalStore {
  _UsageStore(List<UsageRecord> initial) : records = List.of(initial);
  final List<UsageRecord> records;

  @override
  Future<List<UsageRecord>> readUsage() async => List.of(records);

  @override
  Future<void> clearUsage() async => records.clear();
}

class _BrowsePackStore extends JournalStore {
  final terms = <String>[];

  @override
  Future<Set<String>> installedPacks() async => {'usda'};

  @override
  Future<List<Map<String, dynamic>>> searchPack(String pack, String term,
      {int limit = 20, int offset = 0}) async {
    terms.add(term);
    return [{'name': 'Rice, white', 'kcal': 130.0}];
  }
}

class _TestOfflineVoice extends OfflineVoice {
  _TestOfflineVoice({required super.onReady, required super.onEvent});

  int acceptedFrames = 0;

  @override
  Future<void> start(VoiceModelFiles files) async => onReady();

  @override
  void accept(Uint8List pcm) => acceptedFrames++;
}

class _SessionStore extends JournalStore {
  final messages = <Message>[];
  final titles = <String, String>{};

  @override
  Future<String?> setting(String key) async => null;

  @override
  Future<Journal> readJournal() async =>
      Journal(messages: List.of(messages), conversationTitles: Map.of(titles));

  @override
  Future<void> addMessage(Message message) async => messages.add(message);

  @override
  Future<void> renameConversation(String thread, String title) async {
    titles[thread] = title;
  }

  @override
  Future<void> clearChat(String thread) async {
    messages.removeWhere((message) => message.thread == thread);
    titles.remove(thread);
  }
}

class _VoiceSessionApi extends AiApi {
  _VoiceSessionApi() : super(Dio());

  final turns = <List<Map<String, Object?>>>[];
  final firstReply = Completer<AiReply>();
  CancelToken? firstToken;

  @override
  Future<AiReply> chat(
    AiConfig config,
    List<Map<String, Object?>> messages,
    CancelToken token,
    void Function(String) onText, {
    bool useTools = true,
  }) async {
    if (!useTools) return const AiReply('训练问题', []);
    turns.add(List.of(messages));
    if (turns.length == 1) {
      firstToken = token;
      return firstReply.future;
    }
    return const AiReply('新的回答', []);
  }
}

class _SessionApi extends AiApi {
  _SessionApi(this.store) : super(Dio());
  final _SessionStore store;
  final requestsWithTools = <bool>[];

  @override
  Future<AiReply> chat(
    AiConfig config,
    List<Map<String, Object?>> messages,
    CancelToken token,
    void Function(String) onText, {
    bool useTools = true,
  }) async {
    requestsWithTools.add(useTools);
    if (!useTools) return const AiReply('训练后晚餐', []);
    expect(store.titles[legacyThread], '训练后晚餐');
    onText('可以');
    await Future<void>.delayed(const Duration(milliseconds: 400));
    onText('可以安排一餐');
    await Future<void>.delayed(const Duration(milliseconds: 400));
    return const AiReply('可以安排一餐均衡的晚餐。', []);
  }
}

class _PlanStore extends JournalStore {
  IntakePlans plans = IntakePlans.fromLegacy(null).save(
    SavedIntakePlan(
      id: 'training',
      name: '训练周',
      targets: [IntakeTarget(calories: 2400)],
    ),
  );

  @override
  Future<Journal> readJournal() async => Journal(intakePlans: plans);

  @override
  Future<void> updateIntakePlans(
    IntakePlans Function(IntakePlans) update,
  ) async {
    plans = update(plans);
  }
}

class _ConnectionApi extends AiApi {
  _ConnectionApi() : super(Dio());
  String? tested;

  @override
  Future<List<String>> models(AiConfig config) async => ['listed-model'];

  @override
  Future<void> test(AiConfig config) async {
    tested = config.model;
  }
}

Finder _composer() => find.descendant(
  of: find.byType(TextField),
  matching: find.byType(EditableText),
);

class _DraftStore extends JournalStore {
  int confirmations = 0;
  final draft = SettingsDraft.profile(
    null,
    NutritionProfile(
      male: true,
      age: 29,
      kg: 68,
      cm: 173,
      activity: Activity.active,
      goal: FitnessGoal.maintain,
    ),
  );

  @override
  Future<Journal> readJournal() async => Journal(
    messages: [
      Message(
        'profile-draft',
        'assistant',
        '',
        settingsDraft: draft,
        confirmed: confirmations > 0,
      ),
    ],
  );

  @override
  Future<void> confirmSettingsDraft(String messageId) async {
    expect(messageId, 'profile-draft');
    confirmations++;
  }
}
