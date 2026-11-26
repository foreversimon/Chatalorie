import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'chat.dart';
import 'intake_plans.dart';
import 'language.dart';
import 'models.dart';
import 'onboarding.dart';
import 'records.dart';
import 'settings.dart';
import 'state.dart';
import 'style.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: ChatalorieApp()));
}

class ChatalorieApp extends ConsumerWidget {
  const ChatalorieApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final language = ref.watch(languageProvider).valueOrNull ?? AppLanguage.simplified;
    return AppLanguageScope(language: language, child: MaterialApp(
    title: 'Chatalorie',
    debugShowCheckedModeBanner: false,
    theme: appTheme(),
    locale: language.locale,
    supportedLocales: AppLanguage.values.map((language) => language.locale),
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    builder: (context, child) {
      final compact = MediaQuery.sizeOf(context).width < compactPhoneWidth;
      return compact ? Theme(data: appTheme(compact: true), child: child!) : child!;
    },
    home: const _Shell(),
    ));
  }
}

enum _Page {
  chat('对话', Icons.chat_bubble_outline_rounded),
  records('记录与趋势', Icons.insights_rounded),
  packs('数据包', Icons.inventory_2_outlined),
  profile('身体资料', Icons.person_outline),
  intake('摄入方案', Icons.restaurant_menu_outlined),
  settings('设置', Icons.tune_rounded);

  const _Page(this.title, this.icon);
  final String title;
  final IconData icon;
}

class _Shell extends ConsumerStatefulWidget {
  const _Shell();

  @override
  ConsumerState<_Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<_Shell> {
  _Page _page = _Page.chat;
  int _todayVisit = 0;
  final _scaffold = GlobalKey<ScaffoldState>();
  final _visited = <_Page>{_Page.chat};
  bool _onboardingOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        if (!await ref.read(onboardingProvider.future) && mounted) await _setup();
      } catch (_) {
        // The journal screen can still report and retry storage errors.
      }
    });
  }

  Future<void> _setup() async {
    if (_onboardingOpen) return;
    _onboardingOpen = true;
    try {
      await openOnboarding(context);
    } finally {
      _onboardingOpen = false;
    }
  }

  void _openThread(String id) {
    ref.read(threadProvider.notifier).state = id;
    _go(_Page.chat);
  }

  void _go(_Page page) {
    setState(() {
      _page = page;
      _visited.add(page);
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, viewport) {
    final wide = viewport.maxWidth >= 830;
    return Scaffold(
      key: _scaffold,
      drawer: wide ? null : Drawer(backgroundColor: panel, child: SafeArea(child: _Nav(
        current: _page, select: (value) { Navigator.pop(context); _go(value); },
        selectThread: (id) { Navigator.pop(context); _openThread(id); },
      ))),
      body: SafeArea(bottom: false, child: Row(children: [
        if (wide) ...[
          SizedBox(width: 210, child: _Nav(current: _page, select: _go, selectThread: _openThread)),
          const VerticalDivider(width: 1, thickness: 1),
        ],
        Expanded(child: Column(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            constraints: const BoxConstraints(minHeight: 57),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: border))),
            child: Row(children: [
              if (!wide) IconButton(tooltip: context.tr('打开侧栏'), onPressed: () => _scaffold.currentState?.openDrawer(),
                icon: const Icon(Icons.menu_rounded))
              else Padding(padding: const EdgeInsets.only(left: 7, right: 10), child: Icon(_page.icon, size: 19, color: muted)),
              Expanded(child: AppText(_page.title, style: Theme.of(context).textTheme.titleMedium)),
              if (_page == _Page.chat)
                TextButton.icon(onPressed: () {
                  _todayVisit++;
                  _go(_Page.records);
                }, icon: const Icon(Icons.today_outlined, size: 18),
                  label: const AppText('今日记录')),
            ]),
          ),
          Expanded(child: IndexedStack(index: _page.index, children: [
            ChatPage(onSetup: () {
              if (ref.read(onboardingProvider).valueOrNull == true) {
                _go(_Page.settings);
              } else {
                _setup();
              }
            }),
            _visited.contains(_Page.records) ? RecordsPage(key: ValueKey(_todayVisit)) : const SizedBox.shrink(),
            _visited.contains(_Page.packs) ? const PacksPage() : const SizedBox.shrink(),
            _visited.contains(_Page.profile) ? const BodyProfilePage() : const SizedBox.shrink(),
            _visited.contains(_Page.intake) ? const IntakePlansPage(showAppBar: false) : const SizedBox.shrink(),
            _visited.contains(_Page.settings) ? SettingsPage(onConnect: () => _go(_Page.chat)) : const SizedBox.shrink(),
          ])),
        ])),
      ])),
    );
  });
}

class _Nav extends ConsumerWidget {
  const _Nav({required this.current, required this.select, required this.selectThread});
  final _Page current;
  final ValueChanged<_Page> select;
  final ValueChanged<String> selectThread;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentThread = ref.watch(threadProvider);
    final history = ref.watch(journalProvider).valueOrNull?.conversations.entries;
    return Material(color: const Color(0xFF191B20), child: Padding(
    padding: const EdgeInsets.all(12),
    child: ListView(padding: EdgeInsets.zero, children: [
      Padding(padding: const EdgeInsets.fromLTRB(8, 12, 8, 24), child: Row(children: [
        Container(width: 33, height: 33, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(10)),
          child: const Icon(Icons.eco_rounded, color: Color(0xFF192411), size: 20)),
        const SizedBox(width: 9),
        Text('Chatalorie', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
      ])),
      for (final page in _Page.values)
        _link(context, page),
      const Divider(),
      Row(children: [
        const Expanded(child: Padding(padding: EdgeInsets.only(left: 12), child: AppText('对话历史'))),
        IconButton(tooltip: context.tr('新建对话'), onPressed: () => selectThread(newId()), icon: const Icon(Icons.add_comment_outlined, size: 19)),
      ]),
        if (history == null || history.isEmpty)
          const Padding(padding: EdgeInsets.all(12), child: AppText('暂无对话', style: TextStyle(color: muted))),
        if (history != null)
          for (final item in history)
            ListTile(dense: true, selected: current == _Page.chat && item.key == currentThread,
              selectedColor: accent, selectedTileColor: raised,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              title: Text(item.value, maxLines: 1, overflow: TextOverflow.ellipsis), onTap: () => selectThread(item.key)),
      const SizedBox(height: 8),
    ]),
    ));
  }

  Widget _link(BuildContext context, _Page page) {
    final active = current == page;
    return Padding(padding: const EdgeInsets.only(bottom: 5), child: ListTile(
      dense: true, selected: active, selectedColor: accent, selectedTileColor: raised,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
      leading: Icon(page.icon, size: 20, color: active ? accent : muted),
      title: AppText(page.title),
      onTap: () => select(page),
    ));
  }
}
