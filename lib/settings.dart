import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'ai.dart';
import 'chat_voice.dart';
import 'config_form.dart';
import 'language.dart';
import 'models.dart';
import 'packs.dart';
import 'state.dart';
import 'store.dart';
import 'style.dart';
import 'voice_model.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  String? _languageError;
  String? _backupError;

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(storeProvider);
    final language =
        ref.watch(languageProvider).valueOrNull ?? AppLanguage.simplified;
    return ContentColumn(
      children: [
        Surface(
          child: ConfigForm(existing: ref.watch(configProvider).valueOrNull),
        ),
        if (ChatVoice.supportsOffline) ...[
          const SizedBox(height: 14),
          Surface(
            padding: EdgeInsets.zero,
            child: ListTile(
              leading: Icon(Icons.graphic_eq_rounded, size: 19, color: muted.withValues(alpha: 0.9)),
              title: const AppText('离线语音'),
              trailing: Icon(Icons.chevron_right_rounded, size: 18, color: muted.withValues(alpha: 0.45)),
              onTap: () => showVoiceModel(context),
            ),
          ),
        ],
        const SizedBox(height: 14),
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionTitle(
                '语言',
                icon: Icons.translate_rounded,
              ),
              PillTabs(
                labels: [for (final item in AppLanguage.values) item.label],
                selected: AppLanguage.values.indexOf(language),
                expand: true,
                background: canvas,
                indicator: raised,
                onChanged: (index) async {
                  final value = AppLanguage.values[index];
                  if (value == language) return;
                  setState(() => _languageError = null);
                  try {
                    await store.setSetting('language', value.name);
                    if (context.mounted) ref.invalidate(languageProvider);
                  } catch (_) {
                    if (mounted) setState(() => _languageError = '无法保存语言');
                  }
                },
              ),
              if (_languageError case final error?) InlineActionError(error),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionTitle(
                '本地备份',
                icon: Icons.backup_outlined,
              ),
              const AppText(
                '所有饮食、训练、体重和对话记录均保存在本机，可随时导出或合并恢复。',
                style: TextStyle(color: muted, fontSize: 13),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        setState(() => _backupError = null);
                        try {
                          final dir = await getTemporaryDirectory();
                          final file = File(
                            path.join(
                              dir.path,
                              'Chatalorie-${dayKey(DateTime.now())}.json',
                            ),
                          );
                          await file.writeAsString(
                            await store.exportJson(),
                            flush: true,
                          );
                          if (!context.mounted) return;
                          final box = context.findRenderObject() as RenderBox?;
                          await Share.shareXFiles(
                            [XFile(file.path, mimeType: 'application/json')],
                            sharePositionOrigin: box != null && box.hasSize
                                ? box.localToGlobal(Offset.zero) & box.size
                                : null,
                          );
                        } catch (_) {
                          if (mounted) setState(() => _backupError = '无法导出备份');
                        }
                      },
                      icon: const Icon(Icons.ios_share_rounded, size: 18),
                      label: const AppText('导出 JSON'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _import,
                      icon: const Icon(Icons.file_open_rounded, size: 18),
                      label: const AppText('导入 JSON'),
                    ),
                  ),
                ],
              ),
              if (_backupError case final error?) InlineActionError(error),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Surface(
          padding: EdgeInsets.zero,
          child: ListTile(
            leading: Icon(Icons.description_outlined, size: 19, color: muted.withValues(alpha: 0.9)),
            title: const AppText('开源许可'),
            trailing: Icon(Icons.chevron_right_rounded, size: 18, color: muted.withValues(alpha: 0.45)),
            onTap: () =>
                showLicensePage(context: context, applicationName: 'Chatalorie'),
          ),
        ),
      ],
    );
  }

  Future<void> _import() async {
    setState(() => _backupError = null);
    final store = ref.read(storeProvider);
    try {
      final file = await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(
            label: 'JSON',
            extensions: ['json'],
            uniformTypeIdentifiers: ['public.json'],
          ),
        ],
      );
      if (file == null) return;
      if (await file.length() > 30 * 1024 * 1024) {
        throw const FormatException('备份文件超过 30 MB');
      }
      final backup = decodeBackup(await file.readAsString());
      if (!context.mounted) return;
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const AppText('导入备份'),
          content: AppText(
            '找到 ${backup.entries.length} 条日志和 ${backup.messages.length} 条消息。'
            '相同 ID 的记录将保留本机版本。每日目标将更新为 ${amount(backup.goal)} kcal。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const AppText('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const AppText('导入'),
            ),
          ],
        ),
      );
      if (accepted != true) return;
      await store.mergeBackup(backup);
      if (mounted) ref.invalidate(journalProvider);
    } catch (error) {
      if (mounted) {
        setState(
          () => _backupError = error is FormatException
              ? error.message
              : '无法导入备份',
        );
      }
    }
  }
}

class PacksPage extends ConsumerStatefulWidget {
  const PacksPage({super.key});
  @override
  ConsumerState<PacksPage> createState() => _PacksPageState();
}

class _PacksPageState extends ConsumerState<PacksPage> {
  String? _working;
  (String, String)? _failure;

  Future<void> _change(DataPack pack, {bool remove = false}) async {
    setState(() {
      _working = pack.id;
      _failure = null;
    });
    final store = ref.read(storeProvider);
    try {
      if (remove) {
        await store.removePack(pack.id);
      } else {
        final rows = await downloadPack(ref.read(dioProvider), pack);
        await store.replacePack(pack.id, rows);
      }
      if (mounted) ref.invalidate(packsProvider);
    } catch (error) {
      if (mounted) setState(() => _failure = (pack.id, apiError(error)));
    } finally {
      if (mounted) setState(() => _working = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final installed = ref.watch(packsProvider);
    final installedSet = installed.valueOrNull ?? const <String>{};
    return ContentColumn(
      children: [
        for (final category in PackCategory.values) ...[
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: SectionTitle(
              category.label,
              icon: category == PackCategory.food
                  ? Icons.restaurant_rounded
                  : Icons.fitness_center_rounded,
            ),
          ),
          for (final pack in dataPacks.where(
            (pack) => pack.category == category,
          ))
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Surface(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            pack.name,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(width: 8),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 240),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: installedSet.contains(pack.id)
                                ? accent.withValues(alpha: 0.16)
                                : raised,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: AppText(
                            installedSet.contains(pack.id) ? '已安装' : '未安装',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: installedSet.contains(pack.id)
                                  ? accent
                                  : muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(pack.details, style: const TextStyle(color: muted)),
                    if (_failure case (
                      final id,
                      final error,
                    ) when id == pack.id)
                      InlineActionError(error),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 240),
                      child: _working == pack.id
                          ? const Padding(
                              padding: EdgeInsets.only(top: 12),
                              child: LinearProgressIndicator(),
                            )
                          : const SizedBox(width: double.infinity),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        if (installedSet.contains(pack.id)) ...[
                          OutlinedButton.icon(
                            onPressed: _working != null
                                ? null
                                : () => showDialog<void>(
                                    context: context,
                                    builder: (_) => _SearchPack(
                                      pack: pack,
                                      store: ref.read(storeProvider),
                                    ),
                                  ),
                            icon: const Icon(Icons.search_rounded, size: 18),
                            label: const AppText('浏览数据'),
                          ),
                          if (pack.category == PackCategory.exercise)
                            TextButton(
                              onPressed: _working != null ? null : () => _change(pack),
                              child: const AppText('更新数据包'),
                            ),
                          TextButton.icon(
                            onPressed: _working != null || !installed.hasValue
                                ? null
                                : () => _change(pack, remove: true),
                            style: TextButton.styleFrom(foregroundColor: rose),
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                            ),
                            label: const AppText('卸载'),
                          ),
                        ] else
                          FilledButton.icon(
                            onPressed: _working != null || !installed.hasValue
                                ? null
                                : () => _change(pack),
                            icon: const Icon(Icons.download_rounded, size: 18),
                            label: const AppText('下载并安装'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
        if (installed.hasError)
          const AppText('无法读取数据包状态', style: TextStyle(color: amber)),
      ],
    );
  }
}

class _SearchPack extends StatefulWidget {
  const _SearchPack({required this.pack, required this.store});
  final DataPack pack;
  final JournalStore store;
  @override
  State<_SearchPack> createState() => _SearchPackState();
}

class _SearchPackState extends State<_SearchPack> {
  static const _pageSize = 20;
  late Future<List<Map<String, dynamic>>> _result;
  String _query = '';
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _load(0);
  }

  void _load(int page) {
    _page = page;
    _result = widget.store.searchPack(
      widget.pack.id, _query, limit: _pageSize + 1, offset: page * _pageSize,
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.pack.name),
    content: SizedBox(
      width: 460,
      height: 380,
      child: Column(
        children: [
          FloatingField(
            child: TextField(
              decoration: const InputDecoration(
                label: AppText('搜索英文或常见中文名称'),
                prefixIcon: Icon(Icons.search_rounded, size: 19, color: muted),
              ),
              onChanged: (text) => setState(() {
                _query = text;
                _load(0);
              }),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: FutureBuilder(
              future: _result,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return const Center(child: AppText('读取失败'));
                }
                final rows = snapshot.data!;
                if (rows.isEmpty) return const Center(child: AppText('没有结果'));
                return Column(
                  children: [
                    Expanded(
                      child: ListView(
                        key: ObjectKey(_result),
                        children: [
                          for (final row in rows.take(_pageSize))
                            if (widget.pack.category == PackCategory.food)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(row['name'] as String),
                                subtitle: Text(
                                  '${amount(row['kcal'] as num)} kcal / 100 g',
                                  style: const TextStyle(fontFeatures: numFeatures),
                                ),
                              )
                            else
                              ExpansionTile(
                                tilePadding: EdgeInsets.zero,
                                title: Text(row['name'] as String),
                                subtitle: Text(row['muscles'] as String),
                                children: [
                                  for (final image in exerciseImages(row))
                                    Image.network(
                                      image.toString(),
                                      height: 130,
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, _, _) => const AppText('示范图加载失败'),
                                    ),
                                  Text(row['instructions'] as String),
                                ],
                              ),
                        ],
                      ),
                    ),
                    if (_page > 0 || rows.length > _pageSize)
                      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        IconButton(tooltip: context.tr('上一页'), icon: const Icon(Icons.chevron_left),
                          onPressed: _page == 0 ? null : () => setState(() => _load(_page - 1))),
                        Text('${_page + 1}'),
                        IconButton(tooltip: context.tr('下一页'), icon: const Icon(Icons.chevron_right),
                          onPressed: rows.length <= _pageSize ? null : () => setState(() => _load(_page + 1))),
                      ]),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const AppText('关闭'),
      ),
    ],
  );
}
