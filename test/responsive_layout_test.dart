import 'package:chatalorie/ai.dart';
import 'package:chatalorie/chat.dart';
import 'package:chatalorie/config_form.dart';
import 'package:chatalorie/editor.dart';
import 'package:chatalorie/intake_plans.dart';
import 'package:chatalorie/language.dart';
import 'package:chatalorie/main.dart';
import 'package:chatalorie/models.dart';
import 'package:chatalorie/nutrition.dart';
import 'package:chatalorie/onboarding.dart';
import 'package:chatalorie/settings_draft.dart';
import 'package:chatalorie/state.dart';
import 'package:chatalorie/store.dart';
import 'package:chatalorie/style.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';

void main() {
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
            onboardingProvider.overrideWith((ref) async => true),
          ],
          child: const ChatalorieApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      final composer = _composer();
      final narrow = tester.element(composer);
      expect(Theme.of(narrow).textTheme.bodyLarge?.fontSize, 14);
      expect(Theme.of(narrow).textTheme.bodyLarge?.height, 1.35);
      final scaler = MediaQuery.textScalerOf(narrow);

      tester.view.physicalSize = const Size(800, 640);
      await tester.pumpAndSettle();
      final wide = tester.element(composer);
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
      expect(menu.contains(anchor), isTrue);
      expect(find.text('照片'), findsOneWidget);
      await tester.tap(find.text('技能'));
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(_composer()).controller.text, '@');
      expect(find.text('记饮食'), findsOneWidget);
      expect(find.text('记训练'), findsOneWidget);
      expect(find.text('记体重'), findsOneWidget);
      await tester.tap(find.text('记饮食'));
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(_composer()).controller.text, '@记饮食 ');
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
      await tester.tap(find.text('DeepSeek'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('自定义 · OpenAI 兼容'));
      await tester.pumpAndSettle();
      expect(find.text('Base URL'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) => widget is TextField && !widget.readOnly,
        ),
        findsNWidgets(3),
      );
      expect(tester.takeException(), isNull);
    },
  );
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
