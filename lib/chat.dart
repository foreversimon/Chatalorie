import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import 'chat_skills.dart';
import 'editor.dart';
import 'models.dart';
import 'nutrition.dart';
import 'records.dart';
import 'state.dart';
import 'language.dart';
import 'style.dart';

enum _AttachmentAction { camera, gallery, skill }

class ChatPage extends ConsumerStatefulWidget {
  const ChatPage({super.key, required this.onSetup});
  final VoidCallback onSetup;

  @override
  ConsumerState<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends ConsumerState<ChatPage> {
  final _composer = TextEditingController();
  final _composerFocus = FocusNode();
  final _scroll = ScrollController();
  final _saving = <String>{};
  Uint8List? _photo;
  String? _photoType;
  bool _pickingPhoto = false;

  @override
  void dispose() {
    _composer.dispose();
    _composerFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _showAttachmentMenu(BuildContext buttonContext) async {
    final overlay = Navigator.of(buttonContext, rootNavigator: true).overlay!
        .context.findRenderObject()! as RenderBox;
    final button = buttonContext.findRenderObject()! as RenderBox;
    final anchor = button.localToGlobal(Offset.zero, ancestor: overlay) & button.size;
    final canTakePhoto = defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    final selected = await showDialog<_AttachmentAction>(
      context: buttonContext,
      useSafeArea: false,
      requestFocus: false,
      barrierColor: Colors.transparent,
      builder: (dialogContext) => LayoutBuilder(builder: (context, constraints) {
        final width = (constraints.maxWidth - 16).clamp(0.0, 236.0).toDouble();
        final top = MediaQuery.paddingOf(context).top + 8;
        final bottom = anchor.bottom.clamp(top, constraints.maxHeight).toDouble();
        void select(_AttachmentAction action) => Navigator.pop(dialogContext, action);
        return Stack(children: [
          Positioned(
            left: anchor.left.clamp(8.0, (constraints.maxWidth - width - 8).clamp(8.0, double.infinity)).toDouble(),
            bottom: constraints.maxHeight - bottom,
            width: width,
            child: Material(
              key: const ValueKey('chat-attachment-menu'),
              color: raised,
              elevation: 8,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22),
                side: const BorderSide(color: border)),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: bottom - top),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (canTakePhoto)
                      _menuItem('拍照', Icons.photo_camera_outlined, () => select(_AttachmentAction.camera)),
                    _menuItem('照片', Icons.photo_library_outlined, () => select(_AttachmentAction.gallery)),
                    _menuItem('技能', Icons.auto_awesome_outlined, () => select(_AttachmentAction.skill)),
                  ]),
                ),
              ),
            ),
          ),
        ]);
      }),
    );
    if (!mounted || selected == null) return;
    switch (selected) {
      case _AttachmentAction.camera:
        await _pickPhoto(ImageSource.camera);
      case _AttachmentAction.gallery:
        await _pickPhoto(ImageSource.gallery);
      case _AttachmentAction.skill:
        _insertMention();
    }
  }

  void _send() {
    final config = ref.read(configProvider).valueOrNull;
    final value = _composer.text.trim();
    if (config == null) {
      widget.onSetup();
      return;
    }
    final photo = _photo;
    if ((value.isEmpty && photo == null) || value == '@' || ref.read(chatProvider).busy) return;
    final imageDataUrl = photo == null ? null : 'data:$_photoType;base64,${base64Encode(photo)}';
    _composer.clear();
    setState(() => _photo = null);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    ref.read(chatProvider.notifier).send(value, config, thread: ref.read(threadProvider), imageDataUrl: imageDataUrl);
  }

  Future<void> _pickPhoto(ImageSource source) async {
    if (_pickingPhoto) return;
    final thread = ref.read(threadProvider);
    setState(() => _pickingPhoto = true);
    try {
      final file = await ImagePicker().pickImage(source: source, maxWidth: 1440, maxHeight: 1440, imageQuality: 82, requestFullMetadata: false);
      if (file == null) return;
      if (await file.length() > 6 * 1024 * 1024) throw const FormatException('照片大于 6 MB，请选一张较小的照片');
      final data = await file.readAsBytes();
      final type = _imageType(data);
      if (type == null) throw const FormatException('请选择 JPEG、PNG 或 WebP 照片');
      if (mounted && thread == ref.read(threadProvider)) setState(() { _photo = data; _photoType = type; });
    } on FormatException catch (error) {
      if (mounted) notify(context, error.message);
    } on PlatformException {
      if (mounted) notify(context, source == ImageSource.camera ? '无法打开相机，请检查权限或模拟器相机设置' : '无法打开相册');
    } catch (_) {
      if (mounted) notify(context, '无法读取照片');
    } finally {
      if (mounted) setState(() => _pickingPhoto = false);
    }
  }

  void _insertMention([ChatSkill? skill]) {
    final value = _composer.value;
    final active = _activeMention(value);
    final selection = value.selection;
    final start = active?.start ?? (selection.isValid ? selection.start : value.text.length);
    final end = active?.end ?? (selection.isValid ? selection.end : value.text.length);
    final prefix = start == 0 || RegExp(r'\s').hasMatch(value.text[start - 1]) ? '' : ' ';
    final mention = skill == null ? '@' : '${skill.mentionIn(AppLanguage.of(context))} ';
    _composer.value = TextEditingValue(
      text: value.text.replaceRange(start, end, '$prefix$mention'),
      selection: TextSelection.collapsed(offset: start + prefix.length + mention.length),
    );
    _composerFocus.requestFocus();
  }

  Future<void> _persist(Entry entry, {String? messageId}) async {
    if (!_saving.add(entry.id)) return;
    setState(() {});
    try {
      await ref.read(storeProvider).saveEntry(entry, messageId: messageId);
      if (!mounted) return;
      ref.invalidate(journalProvider);
      notify(context, '已保存到 ${entry.day}');
    } catch (_) {
      if (mounted) notify(context, '保存失败，请重试');
    } finally {
      _saving.remove(entry.id);
      if (mounted) setState(() {});
    }
  }

  Future<void> _clear() async {
    final thread = ref.read(threadProvider);
    final accepted = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const AppText('清空对话？'),
      content: const AppText('聊天消息和未确认卡片将被删除。你仍可在记录页查看已保存的日志。'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const AppText('取消')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const AppText('清空')),
      ],
    ));
    if (accepted != true || !mounted || ref.read(chatProvider).busy) return;
    try {
      await ref.read(storeProvider).clearChat(thread);
      if (mounted) ref.invalidate(journalProvider);
    } catch (_) {
      if (mounted) notify(context, '清空失败');
    }
  }

  Future<void> _sample() async {
    try {
      await ref.read(chatProvider.notifier).sample(ref.read(threadProvider));
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } catch (_) {
      if (mounted) notify(context, '无法加载离线示例');
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(threadProvider, (previous, current) {
      _composer.clear();
      setState(() => _photo = null);
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });
    final configState = ref.watch(configProvider);
    final config = configState.valueOrNull;
    final journal = ref.watch(journalProvider);
    final thread = ref.watch(threadProvider);
    final running = ref.watch(chatProvider);
    final chat = running.thread == thread ? running : const ChatStatus();
    final compact = MediaQuery.sizeOf(context).width < compactPhoneWidth;
    final gutter = compact ? 10.0 : 16.0;

    return LayoutBuilder(builder: (context, viewport) => Column(children: [
      Expanded(child: journal.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, stackTrace) => Center(child: TextButton(onPressed: () => ref.invalidate(journalProvider), child: const AppText('本地记录读取失败，点击重试'),
        )),
        data: (data) {
          final messages = data.conversation(thread);
          if (messages.isEmpty && !chat.busy && chat.error == null) {
            return ContentColumn(children: [
              const SizedBox(height: 25),
              _Welcome(configured: config != null, loading: configState.isLoading, setup: widget.onSetup,
                sample: _sample, fill: (value) { _composer.text = value; }),
              const SizedBox(height: 18),
              DaySummary(journal: data, day: dayKey(DateTime.now())),
            ]);
          }
          return ListView.builder(
            controller: _scroll, reverse: true, padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 10),
            itemCount: messages.length + 2,
            itemBuilder: (context, index) {
              Widget row;
              if (index == 0) {
                row = chat.error != null
                    ? Align(alignment: Alignment.centerLeft, child: AppText(chat.error!, style: const TextStyle(color: amber)))
                    : chat.busy
                        ? _MessageView(Message('stream', 'assistant', chat.text.isEmpty ? '正在生成…' : chat.text))
                        : const SizedBox.shrink();
              } else if (index > messages.length) {
                row = Align(alignment: Alignment.centerRight, child: PopupMenuButton<String>(
                  tooltip: context.tr('对话选项'), enabled: !chat.busy, onSelected: (_) => _clear(),
                  itemBuilder: (_) => const [PopupMenuItem(value: 'clear', child: AppText('清空对话'))],
                ));
              } else {
                final message = messages[messages.length - index];
                final draft = message.draft;
                row = _MessageView(message, card: message.settingsDraft != null
                  ? _SettingsCard(message, saving: _saving.contains(message.id), confirm: () => _confirmSettings(message.id))
                  : draft == null ? null : _RecordCard(
                  entry: draft,
                  confirmed: message.confirmed,
                  saving: _saving.contains(draft.id),
                  confirm: () => _persist(draft, messageId: message.id),
                  edit: () async {
                    final edited = await editEntry(context, entry: draft);
                    if (mounted && edited != null) await _persist(edited, messageId: message.id);
                  },
                ));
              }
              return Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: row));
            },
          );
        },
      )),
      ValueListenableBuilder(valueListenable: _composer, builder: (context, value, _) {
        final active = _activeMention(value);
        if (active == null || running.busy) return const SizedBox.shrink();
        final query = active.group(1)!.toLowerCase();
        final matches = ChatSkill.values.where((skill) =>
            context.tr(skill.label).toLowerCase().contains(query) ||
            skill.label.contains(query) || skill.asset.contains(query)).toList();
        if (matches.isEmpty) return const SizedBox.shrink();
        return Padding(padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 4), child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 760, maxHeight: viewport.maxHeight * 0.40),
          child: Surface(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4), child: ListView(
            padding: EdgeInsets.zero, shrinkWrap: true, children: [
              const Padding(padding: EdgeInsets.fromLTRB(12, 5, 12, 3), child: AppText('技能', style: TextStyle(color: muted))),
              for (final skill in matches) ListTile(
                dense: true, leading: Icon(_skillIcon(skill), color: accent), title: AppText(skill.label),
                onTap: () => _insertMention(skill),
              ),
            ],
          )),
        ));
      }),
      SafeArea(top: false, child: Padding(
        padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 8),
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: Surface(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (config == null && !configState.isLoading)
              Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: widget.onSetup, icon: const Icon(Icons.key_outlined, size: 17),
                label: const AppText('配置 API Key'),
              )),
            if (_photo case final photo?)
              Align(alignment: Alignment.centerLeft, child: Row(mainAxisSize: MainAxisSize.min, children: [
                ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.memory(photo, width: 48, height: 44, fit: BoxFit.cover)),
                IconButton(tooltip: context.tr('移除照片'), onPressed: () => setState(() => _photo = null), icon: const Icon(Icons.close)),
              ])),
            CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.enter, control: true): _send,
                const SingleActivator(LogicalKeyboardKey.enter, meta: true): _send,
              },
              child: TextField(
                controller: _composer,
                focusNode: _composerFocus,
                minLines: 1,
                maxLines: viewport.maxHeight < 340 ? 2 : compact ? 3 : 4,
                inputFormatters: [LengthLimitingTextInputFormatter(5000)],
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  hint: AppText('记录饮食、训练，或提问…'),
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                ),
              ),
            ),
            Row(children: [
              Builder(builder: (buttonContext) => IconButton(
                tooltip: context.tr('添加到对话'),
                icon: const Icon(Icons.add, size: 25),
                onPressed: _pickingPhoto || running.busy ? null : () => _showAttachmentMenu(buttonContext),
              )),
              const Spacer(),
              ValueListenableBuilder(valueListenable: _composer, builder: (context, value, _) {
                return IconButton.filled(
                  tooltip: context.tr(chat.busy ? '停止生成' : '发送'),
                  onPressed: chat.busy ? ref.read(chatProvider.notifier).stop
                      : running.busy || config == null || (value.text.trim().isEmpty && _photo == null) || value.text.trim() == '@' ? null : _send,
                  icon: Icon(chat.busy ? Icons.stop_rounded : Icons.arrow_upward_rounded),
                );
              }),
            ]),
          ]),
        )),
      )),
    ]));
  }

  Future<void> _confirmSettings(String messageId) async {
    if (!_saving.add(messageId)) return;
    setState(() {});
    try {
      await ref.read(storeProvider).confirmSettingsDraft(messageId);
      if (mounted) ref.invalidate(journalProvider);
    } on FormatException catch (error) {
      if (mounted) notify(context, error.message);
    } catch (_) {
      if (mounted) notify(context, '无法保存修改');
    } finally {
      if (mounted) setState(() => _saving.remove(messageId));
    }
  }
}

RegExpMatch? _activeMention(TextEditingValue value) {
  if (!value.selection.isCollapsed || !value.selection.isValid) return null;
  final prefix = value.text.substring(0, value.selection.extentOffset);
  final match = RegExp(r'@([^\s@]*)$').firstMatch(prefix);
  if (match == null || (match.start > 0 && !RegExp(r'\s').hasMatch(prefix[match.start - 1]))) return null;
  return match;
}

IconData _skillIcon(ChatSkill skill) => switch (skill) {
  ChatSkill.diet => Icons.restaurant_rounded,
  ChatSkill.workout => Icons.fitness_center_rounded,
  ChatSkill.weight => Icons.monitor_weight_outlined,
};

Widget _menuItem(String label, IconData icon, VoidCallback onPressed) => TextButton.icon(
  onPressed: onPressed,
  style: TextButton.styleFrom(
    minimumSize: const Size(0, 50),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    alignment: Alignment.centerLeft,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    foregroundColor: ink,
    overlayColor: accent,
  ),
  icon: CircleAvatar(radius: 16, backgroundColor: panel, child: Icon(icon, color: accent, size: 18)),
  label: AppText(label),
);

String? _imageType(Uint8List data) {
  if (data.length < 12) return null;
  if (data[0] == 0xff && data[1] == 0xd8 && data[2] == 0xff) return 'image/jpeg';
  if (data[0] == 0x89 && ascii.decode(data.sublist(1, 4), allowInvalid: true) == 'PNG') return 'image/png';
  if (ascii.decode(data.sublist(0, 4), allowInvalid: true) == 'RIFF' &&
      ascii.decode(data.sublist(8, 12), allowInvalid: true) == 'WEBP') return 'image/webp';
  return null;
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.configured, required this.loading, required this.setup,
    required this.sample, required this.fill});
  final bool configured;
  final bool loading;
  final VoidCallback setup;
  final VoidCallback sample;
  final ValueChanged<String> fill;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    const Icon(Icons.eco_outlined, color: accent, size: 30),
    const SizedBox(height: 12),
    AppText('今天怎么吃，怎么练？', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
    const SizedBox(height: 20),
    if (!loading && !configured)
      Surface(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(onPressed: setup, icon: const Icon(Icons.key_outlined, size: 18), label: const AppText('配置模型')),
          TextButton(onPressed: sample, child: const AppText('查看示例')),
        ]),
      ]))
    else if (configured)
      Wrap(spacing: 9, runSpacing: 8, children: [
        OutlinedButton(child: const AppText('记午餐'), onPressed: () => fill('帮我记午餐：')),
        OutlinedButton(child: const AppText('记训练'), onPressed: () => fill('我今天练了')),
        OutlinedButton(child: const AppText('问营养'), onPressed: () => fill('怎么估算外食的热量？')),
      ]),
  ]);
}

class _MessageView extends StatelessWidget {
  const _MessageView(this.message, {this.card});
  final Message message;
  final Widget? card;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (message.role == 'user') {
      return Align(alignment: Alignment.centerRight, child: Container(
        constraints: const BoxConstraints(maxWidth: 530),
        margin: const EdgeInsets.only(left: 28, bottom: 17),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
        decoration: BoxDecoration(color: raised, borderRadius: BorderRadius.circular(17)),
        child: SelectableText(message.text, style: theme.textTheme.bodyLarge),
      ));
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (message.text.isNotEmpty)
          MarkdownBody(
            data: message.text,
            selectable: true,
            styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(p: theme.textTheme.bodyLarge),
            imageBuilder: (uri, title, alt) => Text(alt ?? '图片'),
          ),
        if (message.text.isNotEmpty && card != null) const SizedBox(height: 10),
        if (card != null) card!,
      ]),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard(this.message, {required this.saving, required this.confirm});
  final Message message;
  final bool saving;
  final VoidCallback confirm;

  @override
  Widget build(BuildContext context) {
    final draft = message.settingsDraft!;
    final profile = draft.kind == 'profile' ? draft.profile : null;
    final plans = profile == null ? draft.plans : null;
    final plan = plans?.plans.firstWhere((plan) => plan.id == draft.planId);
    const labels = {
      'male': '性别', 'age': '年龄', 'kg': '体重', 'cm': '身高', 'activity': '日常活动',
      'goal': '目标', 'bodyFat': '当前体脂', 'targetBodyFat': '目标体脂',
    };
    String value(String key, Object? raw) => switch (key) {
      'male' => raw == true ? '男性' : '女性',
      'activity' => profile!.activity.label,
      'goal' => profile!.goal.label,
      'kg' => '$raw kg',
      'cm' => '$raw cm',
      'bodyFat' || 'targetBodyFat' => raw == null ? '—' : '$raw%',
      _ => '$raw',
    };
    return Surface(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      AppText(profile != null ? '修改身体资料' : '修改摄入方案',
        style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      if (profile != null)
        for (final field in labels.entries)
          if (draft.after[field.key] != draft.before?[field.key])
            AppText('${field.value} · ${value(field.key, draft.after[field.key])}'),
      if (plan != null) ...[
        Text(plan.name),
        for (var index = 0; index < plan.targets.length; index++)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: AppText(
              '${plan.isWeekly ? '周${'一二三四五六日'[index]}' : '每日相同'} · '
              '${plan.targets[index].calories?.round() ?? '自动'} kcal\n'
              '碳水 ${amount(plan.targets[index].carbs)}% · 蛋白质 ${amount(plan.targets[index].protein)}% · 脂肪 ${amount(plan.targets[index].fat)}%',
            ),
          ),
        if (draft.before?['activeId'] != plans?.activeId)
          const AppText('确认后启用此方案'),
      ],
      const SizedBox(height: 10),
      if (message.confirmed)
        const AppText('已确认', style: TextStyle(color: accent))
      else
        FilledButton(onPressed: saving ? null : confirm, child: const AppText('确认修改')),
    ]));
  }
}

class _RecordCard extends StatelessWidget {
  const _RecordCard({required this.entry, required this.confirmed,
    required this.saving, required this.confirm, required this.edit});
  final Entry entry;
  final bool confirmed;
  final bool saving;
  final VoidCallback confirm;
  final VoidCallback edit;

  @override
  Widget build(BuildContext context) => Surface(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Row(children: [
      Expanded(child: AppText(entry.title, style: Theme.of(context).textTheme.titleMedium)),
      const SizedBox(width: 6),
      AppText(confirmed ? '已确认' : '待确认', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: confirmed ? accent : amber)),
    ]),
    const SizedBox(height: 3),
    Text(entry.day, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: muted)),
    const SizedBox(height: 12),
    EntryDetails(entry: entry),
    if (!confirmed) ...[
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton(onPressed: saving ? null : confirm, child: const AppText('确认记录')),
        OutlinedButton(onPressed: saving ? null : edit, child: const AppText('修改')),
      ]),
    ],
  ]));
}
