import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import 'chat_skills.dart';
import 'chat_voice.dart';
import 'editor.dart';
import 'home.dart';
import 'models.dart';
import 'motion.dart';
import 'nutrition.dart';
import 'onboarding.dart';
import 'packs.dart';
import 'records.dart';
import 'state.dart';
import 'language.dart';
import 'style.dart';
import 'voice_model.dart';

enum _AttachmentAction { camera, gallery }

const _maxPhotos = 9;

/// Full-screen chat route opened from the home page.
class ChatScreen extends ConsumerWidget {
  const ChatScreen({super.key, this.startCamera = false});
  final bool startCamera;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    body: ChatPage(
      startCamera: startCamera,
      onSetup: () {
        if (ref.read(onboardingProvider).valueOrNull == true) {
          openSettings(context);
        } else {
          openOnboarding(context);
        }
      },
    ),
  );
}

class _Photo {
  const _Photo(this.bytes, this.type);
  final Uint8List bytes;
  final String type;
  String get dataUrl => 'data:$type;base64,${base64Encode(bytes)}';
}

class ChatPage extends ConsumerStatefulWidget {
  const ChatPage({super.key, required this.onSetup, this.startCamera = false});
  final VoidCallback onSetup;
  final bool startCamera;

  @override
  ConsumerState<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends ConsumerState<ChatPage>
    with WidgetsBindingObserver {
  final _composer = TextEditingController();
  final _composerFocus = FocusNode();
  final _scroll = ScrollController();
  final _picker = ImagePicker();
  final _saving = <String>{};
  final _photos = <_Photo>[];
  late final _voice = ChatVoice(
    onResult: _onVoiceResult,
    onError: _voiceError,
    onFallback: () => _offlineVoice = true,
  );
  // Messages already on screen; only messages that arrive later animate in.
  final _seen = <String>{};
  String? _primedThread;
  bool _pickingPhoto = false;
  bool _previewingPhoto = false;
  bool _menuOpen = false;
  bool _voiceMode = false;
  bool _offlineVoice = false;
  bool _appPaused = false;
  String? _actionError;
  Timer? _voiceRestart;
  int _tab = 0;
  int _dragStartTab = 0;
  late final _pages = PageController(initialPage: _tab);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _voice.addListener(_voiceChanged);
    _recoverLostPhotos();
    if (widget.startCamera) {
      Future<void>.delayed(const Duration(milliseconds: 400), () {
        if (!mounted) return;
        if (_canTakePhoto) {
          _captureBurst();
        } else {
          _pickGallery();
        }
      });
    }
  }

  Future<void> _recoverLostPhotos() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final lost = await _picker.retrieveLostData();
      if (lost.isEmpty || !mounted) return;
      final files = lost.files ?? [?lost.file];
      for (final file in files) {
        if (_photos.length >= _maxPhotos) break;
        try {
          final photo = await _readPhoto(file);
          if (mounted) setState(() => _photos.add(photo));
        } catch (_) {}
      }
    } catch (_) {
      // Ignore missing plugin implementations in tests or unsupported platforms.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _voiceRestart?.cancel();
    _voice.dispose();
    _composer.dispose();
    _composerFocus.dispose();
    _scroll.dispose();
    _pages.dispose();
    super.dispose();
  }

  bool get _canTakePhoto => defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _appPaused = true;
      _pauseVoiceCapture();
    } else if (state == AppLifecycleState.resumed && _appPaused) {
      _appPaused = false;
      _scheduleVoice();
    }
  }

  void _voiceChanged() => setState(() {});

  void _setActionError(String? message) {
    if (mounted && _actionError != message) {
      setState(() => _actionError = message);
    }
  }

  bool get _canListen => mounted && _voiceMode && !_appPaused &&
      !_menuOpen && !_pickingPhoto && !_previewingPhoto && _tab == 0;

  void _startVoice() {
    setState(() {
      _voiceMode = true;
      _offlineVoice = false;
    });
    _composerFocus.unfocus();
    _listenForVoice();
  }

  void _listenForVoice() {
    if (!_canListen || _voice.active) return;
    _setActionError(null);
    _voice.start(switch (AppLanguage.of(context)) {
      AppLanguage.simplified => 'zh-CN',
      AppLanguage.traditional => 'zh-TW',
      AppLanguage.english => 'en-US',
    }, offlineOnly: _offlineVoice);
  }

  void _scheduleVoice() {
    if (!_canListen || _voice.active) return;
    _voiceRestart?.cancel();
    _voiceRestart = Timer(const Duration(milliseconds: 250), _listenForVoice);
  }

  void _pauseVoiceCapture() {
    _voiceRestart?.cancel();
    _voice.cancel();
  }

  void _exitVoice() {
    setState(() {
      _voiceMode = false;
      _actionError = null;
    });
    _pauseVoiceCapture();
  }

  void _onVoiceResult(String text) {
    if (!_canListen) return;
    _send(transcript: text);
    if (ref.read(configProvider).valueOrNull != null) _scheduleVoice();
  }

  void _voiceError(String code) {
    if (!_canListen) return;
    if (code == 'noSpeech') {
      _scheduleVoice();
      return;
    }
    if (code == 'offlineModelRequired') {
      _prepareVoiceModel();
      return;
    }
    _setActionError(switch (code) {
      'permission' => '请在系统设置中允许麦克风和语音识别',
      'offlineUnavailable' => '离线语音暂时不可用',
      _ => '系统语音识别暂时不可用',
    });
  }

  Future<void> _prepareVoiceModel() async {
    final thread = ref.read(threadProvider);
    final installed = await showVoiceModel(context);
    if (!installed || !_canListen || _voice.active ||
        ref.read(threadProvider) != thread ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    _offlineVoice = true;
    _scheduleVoice();
  }

  Future<void> _showAttachmentMenu(BuildContext buttonContext) async {
    final overlay =
        Navigator.of(
              buttonContext,
              rootNavigator: true,
            ).overlay!.context.findRenderObject()!
            as RenderBox;
    final button = buttonContext.findRenderObject()! as RenderBox;
    final anchor =
        button.localToGlobal(Offset.zero, ancestor: overlay) & button.size;
    final language = AppLanguage.of(context);
    final voiceMenu = _voiceMode;
    var showingSkills = false;
    setState(() => _menuOpen = true);
    if (voiceMenu) _pauseVoiceCapture();
    final selected = await showGeneralDialog<Object>(
      context: buttonContext,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(buttonContext)
          .modalBarrierDismissLabel,
      barrierColor: Colors.black38,
      transitionDuration: const Duration(milliseconds: 280),
      transitionBuilder: (context, animation, _, child) {
        final curve = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutBack,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.85, end: 1).animate(curve),
            alignment: Alignment.bottomLeft,
            child: child,
          ),
        );
      },
      pageBuilder: (dialogContext, _, _) => StatefulBuilder(
        builder: (context, setMenuState) => LayoutBuilder(
          builder: (context, constraints) {
            final width = (constraints.maxWidth - 24)
                .clamp(0.0, 248.0)
                .toDouble();
            final top = MediaQuery.paddingOf(context).top + 8;
            final bottom = (anchor.top - 14)
                .clamp(top, constraints.maxHeight)
                .toDouble();
            void select(Object action) => Navigator.pop(dialogContext, action);
            final canAddPhoto = _photos.length < _maxPhotos;
            final items = <(String, IconData, VoidCallback?)>[
              if (showingSkills) ...[
                (
                  '返回',
                  Icons.arrow_back_rounded,
                  () => setMenuState(() => showingSkills = false),
                ),
                for (final skill in ChatSkill.values)
                  (
                    skill.mentionIn(language),
                    _skillIcon(skill),
                    () => select(skill),
                  ),
              ] else ...[
                if (_canTakePhoto)
                  (
                    '拍照',
                    Icons.photo_camera_rounded,
                    canAddPhoto ? () => select(_AttachmentAction.camera) : null,
                  ),
                (
                  '相册',
                  Icons.photo_library_rounded,
                  canAddPhoto ? () => select(_AttachmentAction.gallery) : null,
                ),
                if (!voiceMenu)
                  (
                    '技能',
                    Icons.auto_awesome_rounded,
                    () => setMenuState(() => showingSkills = true),
                  ),
              ],
            ];
            return Stack(
              children: [
                Positioned(
                  left: anchor.left
                      .clamp(
                        12.0,
                        (constraints.maxWidth - width - 12).clamp(
                          12.0,
                          double.infinity,
                        ),
                      )
                      .toDouble(),
                  bottom: constraints.maxHeight - bottom,
                  width: width,
                  child: Material(
                    key: const ValueKey('chat-attachment-menu'),
                    color: raised,
                    elevation: 12,
                    shadowColor: Colors.black,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(26),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: bottom - top),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = 0; i < items.length; i++)
                              Reveal(
                                key: ValueKey((showingSkills, i)),
                                delay: Duration(milliseconds: 35 * i),
                                offset: 10,
                                duration: const Duration(milliseconds: 300),
                                child: _menuItem(
                                  items[i].$1,
                                  items[i].$2,
                                  items[i].$3,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
    try {
      if (!mounted || selected == null) return;
      switch (selected) {
        case _AttachmentAction.camera:
          // Let the dialog finish dismissing before opening the camera activity.
          await Future<void>.delayed(const Duration(milliseconds: 280));
          if (mounted) await _captureBurst();
        case _AttachmentAction.gallery:
          await Future<void>.delayed(const Duration(milliseconds: 240));
          if (mounted) await _pickGallery();
        case ChatSkill skill:
          _insertMention(skill);
      }
    } finally {
      if (mounted) {
        setState(() => _menuOpen = false);
        if (voiceMenu) _scheduleVoice();
      }
    }
  }

  void _send({String? transcript}) {
    final config = ref.read(configProvider).valueOrNull;
    final value = transcript ?? _composer.text.trim();
    final thread = ref.read(threadProvider);
    final running = ref.read(chatProvider);
    final interrupt = transcript != null && running.thread == thread;
    final blocked = running.busy && !interrupt;
    if (transcript != null && (config == null || blocked)) {
      final draft = _composer.text.trim();
      _composer.text = draft.isEmpty ? transcript : '$draft\n$transcript';
    }
    if (config == null) {
      widget.onSetup();
      return;
    }
    if ((value.isEmpty && _photos.isEmpty) || value == '@' || blocked) return;
    final images = [for (final photo in _photos) photo.dataUrl];
    if (transcript == null) _composer.clear();
    setState(() {
      _photos.clear();
      _actionError = null;
    });
    _scrollToBottom(animate: true);
    ref.read(chatProvider.notifier).send(
      value, config, thread: thread, imageDataUrls: images, interrupt: interrupt,
    );
  }

  Future<_Photo> _readPhoto(XFile file) async {
    if (await file.length() > 6 * 1024 * 1024) throw const FormatException('照片大于 6 MB，请选一张较小的照片');
    final data = await file.readAsBytes();
    final type = _imageType(data);
    if (type == null) throw const FormatException('请选择 JPEG、PNG 或 WebP 照片');
    return _Photo(data, type);
  }

  void _photoError(Object error, ImageSource source) {
    if (!mounted) return;
    _setActionError(switch (error) {
      FormatException(:final message) => message,
      PlatformException() => source == ImageSource.camera ? '无法打开相机，请检查权限或模拟器相机设置' : '无法打开相册',
      _ => '无法读取照片',
    });
  }

  /// Picks several photos from the gallery at once.
  Future<void> _pickGallery() async {
    if (_pickingPhoto) return;
    final remaining = _maxPhotos - _photos.length;
    if (remaining <= 0) return;
    _setActionError(null);
    final thread = ref.read(threadProvider);
    setState(() => _pickingPhoto = true);
    _pauseVoiceCapture();
    try {
      final files = remaining == 1
          ? [?await _picker.pickImage(source: ImageSource.gallery, maxWidth: 1440, maxHeight: 1440,
              imageQuality: 82, requestFullMetadata: false)]
          : await _picker.pickMultiImage(maxWidth: 1440, maxHeight: 1440, imageQuality: 82,
              requestFullMetadata: false, limit: remaining);
      Object? failure;
      for (final file in files.take(remaining)) {
        try {
          final photo = await _readPhoto(file);
          if (mounted && thread == ref.read(threadProvider) && _photos.length < _maxPhotos) {
            setState(() => _photos.add(photo));
          }
        } catch (error) {
          failure ??= error;
        }
      }
      if (failure != null) _photoError(failure, ImageSource.gallery);
    } catch (error) {
      _photoError(error, ImageSource.gallery);
    } finally {
      if (mounted) {
        setState(() => _pickingPhoto = false);
        _scheduleVoice();
      }
    }
  }

  /// Takes photos one after another until the user taps “完成”.
  Future<void> _captureBurst() async {
    if (_pickingPhoto || !_canTakePhoto) return;
    _setActionError(null);
    final thread = ref.read(threadProvider);
    setState(() => _pickingPhoto = true);
    _pauseVoiceCapture();
    try {
      var shot = 0;
      while (mounted && _photos.length < _maxPhotos && thread == ref.read(threadProvider)) {
        if (shot > 0) {
          // Give the modal sheet time to unmount and Android's Camera HAL time
          // to fully release the camera device before opening it again.
          await Future<void>.delayed(const Duration(milliseconds: 450));
          if (!mounted || thread != ref.read(threadProvider)) break;
        }
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) break;
        final file = await _picker.pickImage(
          source: ImageSource.camera,
          maxWidth: 1440,
          maxHeight: 1440,
          imageQuality: 82,
          requestFullMetadata: false,
        );
        if (file == null || !mounted || thread != ref.read(threadProvider)) break;
        shot++;
        try {
          final photo = await _readPhoto(file);
          if (!mounted || thread != ref.read(threadProvider)) break;
          setState(() => _photos.add(photo));
        } catch (error) {
          _photoError(error, ImageSource.camera);
        }
        if (_photos.length >= _maxPhotos) break;
        // Let the Activity finish resuming its Flutter surface before opening
        // the confirmation bottom sheet.
        await Future<void>.delayed(const Duration(milliseconds: 160));
        if (!mounted) break;
        if (await _askForMore() != true) break;
      }
    } catch (error) {
      _photoError(error, ImageSource.camera);
    } finally {
      if (mounted) {
        setState(() => _pickingPhoto = false);
        _scheduleVoice();
      }
    }
  }

  Future<bool?> _askForMore() => showModalBottomSheet<bool>(
    context: context,
    builder: (sheetContext) => StatefulBuilder(
      builder: (context, setSheetState) => SafeArea(child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: AppText('已拍 ${_photos.length} 张', style: Theme.of(context).textTheme.titleLarge)),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: accent.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(99)),
              child: Text('${_photos.length}/$_maxPhotos', style: numStyle(12, color: accent)),
            ),
          ]),
          const SizedBox(height: 4),
          AppText('可以继续拍下一道菜，最多 $_maxPhotos 张', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 14),
          if (_photos.isNotEmpty)
            SizedBox(height: 80, child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _photos.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) => Padding(
                key: ObjectKey(_photos[index]),
                padding: const EdgeInsets.only(top: 6),
                child: Stack(clipBehavior: Clip.none, children: [
                  ClipRRect(borderRadius: BorderRadius.circular(14),
                    child: Image.memory(
                      _photos[index].bytes,
                      width: 72,
                      height: 72,
                      cacheWidth: 160,
                      gaplessPlayback: true,
                      fit: BoxFit.cover,
                    )),
                  Positioned(right: -6, top: -6, child: Pressable(
                    semanticLabel: context.tr('移除照片'),
                    onTap: () {
                      setState(() => _photos.removeAt(index));
                      setSheetState(() {});
                    },
                    child: Container(
                      width: 22, height: 22,
                      decoration: BoxDecoration(color: canvas, shape: BoxShape.circle, border: Border.all(color: border)),
                      child: const Icon(Icons.close_rounded, size: 13, color: ink),
                    ),
                  )),
                ]),
              ),
            )),
          const SizedBox(height: 18),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(sheetContext, false),
              child: AppText(_photos.isEmpty ? '取消' : '完成 (${_photos.length})'))),
            const SizedBox(width: 10),
            Expanded(child: FilledButton.icon(
              onPressed: _photos.length >= _maxPhotos ? null : () => Navigator.pop(sheetContext, true),
              icon: const Icon(Icons.photo_camera_rounded, size: 19), label: const AppText('继续拍摄'))),
          ]),
        ]),
      )),
    ),
  );

  void _previewPhoto(int initialIndex) {
    _previewingPhoto = true;
    _pauseVoiceCapture();
    var current = initialIndex;
    final controller = PageController(initialPage: initialIndex);
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: context.tr('关闭'),
      barrierColor: Colors.black.withValues(alpha: 0.92),
      transitionDuration: const Duration(milliseconds: 240),
      transitionBuilder: (context, animation, _, child) => FadeTransition(opacity: animation, child: child),
      pageBuilder: (dialogContext, _, _) => StatefulBuilder(
        builder: (context, setDialogState) {
          if (_photos.isEmpty) return const SizedBox.shrink();
          current = current.clamp(0, _photos.length - 1);
          return Scaffold(
            backgroundColor: Colors.transparent,
            body: SafeArea(child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Row(children: [
                  CircleButton(icon: Icons.close_rounded, tooltip: '关闭',
                    onPressed: () => Navigator.pop(dialogContext)),
                  Expanded(child: Center(child: Text('${current + 1} / ${_photos.length}', style: numStyle(15)))),
                  CircleButton(
                    icon: Icons.delete_rounded, tooltip: '移除照片', foreground: rose,
                    onPressed: () {
                      setState(() => _photos.removeAt(current));
                      if (_photos.isEmpty) {
                        Navigator.pop(dialogContext);
                      } else {
                        setDialogState(() => current = current.clamp(0, _photos.length - 1));
                      }
                    },
                  ),
                ]),
              ),
              Expanded(child: PageView.builder(
                controller: controller,
                itemCount: _photos.length,
                onPageChanged: (index) => setDialogState(() => current = index),
                itemBuilder: (context, index) => InteractiveViewer(
                  minScale: 0.8, maxScale: 4,
                  child: Center(child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: ClipRRect(borderRadius: BorderRadius.circular(20),
                      child: Image.memory(_photos[index].bytes, fit: BoxFit.contain)),
                  )),
                ),
              )),
            ])),
          );
        },
      ),
    ).whenComplete(() {
      controller.dispose();
      _previewingPhoto = false;
      _scheduleVoice();
    });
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
    setState(() => _actionError = null);
    try {
      await ref.read(storeProvider).saveEntry(entry, messageId: messageId);
      if (!mounted) return;
      ref.invalidate(journalProvider);
    } catch (_) {
      _setActionError('保存失败，请重试');
    } finally {
      _saving.remove(entry.id);
      if (mounted) setState(() {});
    }
  }

  void _scrollToBottom({bool animate = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final target = _scroll.position.maxScrollExtent;
      if (target <= 0) return;
      if (animate) {
        _scroll.animateTo(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      } else {
        _scroll.jumpTo(target);
      }
    });
  }

  Future<void> _sample() async {
    _setActionError(null);
    try {
      await ref.read(chatProvider.notifier).sample(ref.read(threadProvider));
      _scrollToBottom(animate: true);
    } catch (_) {
      _setActionError('无法加载离线示例');
    }
  }

  void _switchTab(int tab, {bool animate = true}) {
    if (_tab != tab) {
      _pauseVoiceCapture();
      if (tab != 0) _composerFocus.unfocus();
      setState(() => _tab = tab);
      _scheduleVoice();
    }
    if (!_pages.hasClients) return;
    final current = _pages.page ?? _tab.toDouble();
    if ((current - tab).abs() < 0.001) return;
    if (animate) {
      _pages.animateToPage(
        tab,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    } else {
      _pages.jumpToPage(tab);
    }
  }

  void _onPageDragStart([DragStartDetails? details]) {
    _dragStartTab = _tab;
  }

  void _onPageDragUpdate(double delta) {
    if (!_pages.hasClients) return;
    final maxOffset = _pages.position.maxScrollExtent;
    final next = (_pages.offset - delta).clamp(
      0.0,
      maxOffset,
    );
    _pages.jumpTo(next);
  }

  void _onPageDragEnd(double velocity) {
    if (!_pages.hasClients) return;
    final page = _pages.page ?? _tab.toDouble();
    final int target;
    if (velocity < -300) {
      target = 1;
    } else if (velocity > 300) {
      target = 0;
    } else if (_dragStartTab == 0) {
      target = page >= 0.28 ? 1 : 0;
    } else {
      target = page <= 0.72 ? 0 : 1;
    }
    _switchTab(target);
  }

  void _openThread(String id) {
    ref.read(threadProvider.notifier).state = id;
    _switchTab(0);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(threadProvider, (previous, current) {
      _setActionError(null);
      _pauseVoiceCapture();
      _composer.clear();
      setState(_photos.clear);
      _scrollToBottom();
      _scheduleVoice();
    });
    ref.listen(chatProvider, (previous, current) {
      if (current.thread != ref.read(threadProvider)) return;
      if (!_scroll.hasClients) return;
      final distanceToBottom =
          _scroll.position.maxScrollExtent - _scroll.position.pixels;
      if (distanceToBottom < 120) _scrollToBottom();
    });
    final journal = ref.watch(journalProvider);
    final media = MediaQuery.of(context);
    final headerTopInset = media.padding.top + floatingHeaderHeight;
    return Stack(children: [
      Positioned.fill(
        child: MediaQuery(
          data: media.copyWith(
            padding: media.padding.copyWith(top: headerTopInset),
          ),
          child: RawGestureDetector(
            behavior: HitTestBehavior.translucent,
            gestures: {
              _DirectionalHorizontalDragRecognizer:
                  GestureRecognizerFactoryWithHandlers<
                    _DirectionalHorizontalDragRecognizer
                  >(
                    () => _DirectionalHorizontalDragRecognizer(
                      allowLeft: false,
                      allowRight: _tab == 1,
                    ),
                    (instance) {
                      instance
                        ..allowLeft = false
                        ..allowRight = _tab == 1
                        ..onStart = _onPageDragStart
                        ..onUpdate = (d) {
                          _onPageDragUpdate(d.primaryDelta ?? 0);
                        }
                        ..onEnd = (d) {
                          _onPageDragEnd(d.primaryVelocity ?? 0);
                        }
                        ..onCancel = () {
                          _switchTab(_tab);
                        };
                    },
                  ),
            },
            child: PageView(
              controller: _pages,
              physics: const NeverScrollableScrollPhysics(),
              onPageChanged: (tab) {
                if (_tab == tab) return;
                _pauseVoiceCapture();
                if (tab != 0) _composerFocus.unfocus();
                setState(() => _tab = tab);
                _scheduleVoice();
              },
              children: [
                KeyedSubtree(key: const ValueKey('chat'), child: _chat(context, journal, headerTopInset)),
                KeyedSubtree(key: const ValueKey('sessions'), child: _Sessions(journal: journal, open: _openThread)),
              ],
            ),
          ),
        ),
      ),
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: FloatingHeaderBackdrop(
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: Row(children: [
                if (Navigator.of(context).canPop())
                  CircleButton(
                    icon: Icons.arrow_back_rounded,
                    tooltip: '返回',
                    size: 40,
                    color: panel.withValues(alpha: 0.8),
                    onPressed: () => Navigator.of(context).maybePop(),
                  )
                else
                  const SizedBox(width: 40),
                Expanded(
                  child: Center(
                    child: PillTabs(
                      labels: const ['聊天', '会话'],
                      selected: _tab,
                      background: panel.withValues(alpha: 0.8),
                      onChanged: _switchTab,
                    ),
                  ),
                ),
                CircleButton.custom(
                  glyph: const CustomPaint(
                    key: ValueKey('new-chat-outline'),
                    size: Size.square(20),
                    painter: _NewChatPainter(),
                  ),
                  tooltip: '新建对话',
                  size: 40,
                  color: panel.withValues(alpha: 0.8),
                  onPressed: () => _openThread(newId()),
                ),
              ]),
            ),
          ),
        ),
      ),
    ]);
  }

  Widget _chat(BuildContext context, AsyncValue<Journal> journal, double headerTopInset) {
    final configState = ref.watch(configProvider);
    final config = configState.valueOrNull;
    final thread = ref.watch(threadProvider);
    final running = ref.watch(chatProvider);
    final chat = running.thread == thread ? running : const ChatStatus();
    final compact = MediaQuery.sizeOf(context).width < compactPhoneWidth;
    final gutter = compact ? 12.0 : 16.0;

    return LayoutBuilder(builder: (context, viewport) => Column(children: [
      Expanded(child: _LeftSwipeListener(
        onStart: _onPageDragStart,
        onUpdate: _onPageDragUpdate,
        onEnd: _onPageDragEnd,
        onCancel: () => _switchTab(_tab),
        child: journal.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, stackTrace) => Center(child: TextButton(onPressed: () => ref.invalidate(journalProvider), child: const AppText('本地记录读取失败，点击重试'),
        )),
        data: (data) {
          final messages = data.conversation(thread);
          if (_primedThread != thread) {
            _primedThread = thread;
            _seen.addAll(messages.map((message) => message.id));
            _scrollToBottom();
          }
          if (messages.isEmpty && !chat.busy && chat.error == null) {
            return ContentColumn(children: [
              _Welcome(configured: config != null, loading: configState.isLoading, setup: widget.onSetup,
                sample: _sample, fill: (value) {
                  _composer.text = value;
                  _composer.selection = TextSelection.collapsed(offset: value.length);
                  _composerFocus.requestFocus();
                }),
            ]);
          }
          return ListView.builder(
            controller: _scroll, padding: EdgeInsets.fromLTRB(gutter, headerTopInset + 12, gutter, 10),
            itemCount: messages.length + 1,
            itemBuilder: (context, index) {
              Widget row;
              if (index == messages.length) {
                row = AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.centerLeft,
                    children: [...previous, ?current],
                  ),
                  child: chat.error != null
                      ? Align(key: const ValueKey('error'), alignment: Alignment.centerLeft, child: Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(color: amber.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(16)),
                          child: AppText(chat.error!, style: const TextStyle(color: amber))))
                      : chat.busy
                          ? chat.text.isEmpty
                              ? const Align(key: ValueKey('typing'), alignment: Alignment.centerLeft, child: Padding(
                                  padding: EdgeInsets.fromLTRB(4, 6, 0, 20), child: TypingDots(color: accent)))
                              : _MessageView(key: const ValueKey('stream'), Message('stream', 'assistant', chat.text))
                          : const SizedBox.shrink(key: ValueKey('idle')),
                );
              } else {
                final message = messages[index];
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
                final fresh = _seen.add(message.id);
                row = Reveal(key: ValueKey('m-${message.id}'), enabled: fresh, offset: 18, child: row);
              }
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: SizedBox(width: double.infinity, child: row),
                ),
              );
            },
          );
        },
      ))),
      if (!_voiceMode)
      ValueListenableBuilder(valueListenable: _composer, builder: (context, value, _) {
        final active = _activeMention(value);
        final query = active?.group(1)!.toLowerCase();
        final matches = active == null || running.busy ? const <ChatSkill>[] : ChatSkill.values.where((skill) =>
            context.tr(skill.label).toLowerCase().contains(query!) ||
            skill.label.contains(query) || skill.asset.contains(query)).toList();
        return AnimatedSize(
          duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic,
          child: matches.isEmpty ? const SizedBox(width: double.infinity) : Padding(
            padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 6),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 760, maxHeight: viewport.maxHeight * 0.40),
              child: Surface(color: raised, padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6), child: ListView(
                padding: EdgeInsets.zero, shrinkWrap: true, children: [
                  const Padding(padding: EdgeInsets.fromLTRB(12, 4, 12, 4), child: AppText('技能', style: TextStyle(color: muted))),
                  for (final skill in matches) ListTile(
                    dense: true, leading: Icon(_skillIcon(skill), color: accent), title: AppText(skill.label),
                    onTap: () => _insertMention(skill),
                  ),
                ],
              )),
            ),
          ),
        );
      }),
      SafeArea(top: false, child: Padding(
        padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 10),
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (_actionError case final error?)
            Align(alignment: Alignment.centerLeft, child: InlineActionError(error)),
          if (config == null && !configState.isLoading)
            Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: widget.onSetup, icon: const Icon(Icons.key_rounded, size: 17),
              label: const AppText('配置 API Key'),
            )),
          AnimatedSize(
            duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic,
            child: _photos.isEmpty ? const SizedBox(width: double.infinity) : _PhotoStrip(
              photos: _photos,
              preview: _previewPhoto,
              remove: (index) => setState(() => _photos.removeAt(index)),
              addGallery: _pickingPhoto || _photos.length >= _maxPhotos ? null : _pickGallery,
              addCamera: _pickingPhoto || !_canTakePhoto || _photos.length >= _maxPhotos ? null : _captureBurst,
            ),
          ),
          if (_voiceMode)
            Row(
              key: const ValueKey('chat-voice-composer'),
              children: [
                Builder(
                  builder: (buttonContext) => CircleButton(
                    icon: Icons.add_rounded,
                    tooltip: '添加到对话',
                    onPressed: _pickingPhoto || _menuOpen
                        ? null
                        : () => _showAttachmentMenu(buttonContext),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ChatVoiceWave(
                    voice: _voice,
                    onResume: _canListen && !_voice.active ? _listenForVoice : null,
                  ),
                ),
                const SizedBox(width: 10),
                CircleButton(
                  icon: Icons.close_rounded,
                  tooltip: '取消语音输入',
                  onPressed: _exitVoice,
                ),
              ],
            )
          else TextFieldTapRegion(child: ListenableBuilder(
            listenable: _composerFocus,
            builder: (context, child) => AnimatedContainer(
              key: const ValueKey('chat-composer-frame'),
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              padding: _composerFocus.hasFocus
                  ? const EdgeInsets.fromLTRB(8, 4, 8, 6)
                  : const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: panel,
                borderRadius: BorderRadius.circular(_composerFocus.hasFocus ? 14 : 28),
                border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
              ),
              child: Stack(
                children: [
                  AnimatedPadding(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    padding: _composerFocus.hasFocus
                        ? const EdgeInsets.only(bottom: 42)
                        : const EdgeInsets.symmetric(horizontal: 42),
                    child: ConstrainedBox(
                      key: const ValueKey('chat-composer-input'),
                      constraints: const BoxConstraints(minHeight: 42),
                      child: child,
                    ),
                  ),
                  Positioned(
                    key: const ValueKey('chat-attach-button'),
                    left: 0,
                    bottom: 0,
                    width: 42,
                    height: 42,
                    child: Builder(
                      builder: (buttonContext) => IconButton(
                        tooltip: context.tr('添加到对话'),
                        style: IconButton.styleFrom(
                          backgroundColor: raised,
                          fixedSize: const Size(42, 42),
                        ),
                        icon: AnimatedRotation(
                          turns: _menuOpen ? 0.125 : 0,
                          duration: const Duration(milliseconds: 250),
                          curve: Curves.easeOutBack,
                          child: const Icon(Icons.add_rounded, size: 24),
                        ),
                        onPressed: _pickingPhoto || running.busy
                            ? null
                            : () => _showAttachmentMenu(buttonContext),
                      ),
                    ),
                  ),
                  Positioned(
                    key: const ValueKey('chat-send-button'),
                    right: 0,
                    bottom: 0,
                    width: 42,
                    height: 42,
                    child: ValueListenableBuilder(
                      valueListenable: _composer,
                      builder: (context, value, _) {
                        final text = value.text.trim();
                        final hasOnlyPhotos = text.isEmpty && _photos.isNotEmpty;
                        final voice = !chat.busy && !hasOnlyPhotos &&
                            (text.isEmpty || !_composerFocus.hasFocus);
                        final ready = chat.busy ||
                            (!running.busy && (voice
                                ? !_pickingPhoto
                                : config != null && text != '@'));
                        return AnimatedScale(
                          scale: ready ? 1 : 0.9,
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutBack,
                          child: IconButton.filled(
                            tooltip: context.tr(chat.busy ? '停止生成' : voice ? '语音输入' : '发送'),
                            style: IconButton.styleFrom(
                              backgroundColor: accent,
                              foregroundColor: onAccent,
                              disabledBackgroundColor: raised,
                              disabledForegroundColor: muted,
                              fixedSize: const Size(42, 42),
                            ),
                            onPressed: chat.busy
                                ? ref.read(chatProvider.notifier).stop
                                : ready
                                ? (voice ? _startVoice : _send)
                                : null,
                            icon: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 200),
                              transitionBuilder: (child, animation) =>
                                  ScaleTransition(scale: animation, child: child),
                              child: voice ? const ChatVoiceIcon(
                                key: ValueKey('chat-voice-icon'),
                              ) : Icon(
                                chat.busy
                                    ? Icons.stop_rounded
                                    : Icons.arrow_upward_rounded,
                                key: ValueKey(chat.busy),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.enter, control: true): _send,
                const SingleActivator(LogicalKeyboardKey.enter, meta: true): _send,
              },
              child: TextField(
                controller: _composer,
                focusNode: _composerFocus,
                minLines: 1,
                maxLines: viewport.maxHeight < 340
                    ? 2
                    : compact
                    ? 4
                    : 5,
                inputFormatters: [LengthLimitingTextInputFormatter(5000)],
                textCapitalization: TextCapitalization.sentences,
                textAlignVertical: TextAlignVertical.center,
                decoration: const InputDecoration(
                  hint: AppText(
                    '记饮食、训练、体重，或直接提问…',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Color(0xFF68756E)),
                  ),
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
              ),
            ),
          )),
        ])),
      )),
    ]));
  }

  Future<void> _confirmSettings(String messageId) async {
    if (!_saving.add(messageId)) return;
    setState(() => _actionError = null);
    try {
      await ref.read(storeProvider).confirmSettingsDraft(messageId);
      if (mounted) ref.invalidate(journalProvider);
    } on FormatException catch (error) {
      _setActionError(error.message);
    } catch (_) {
      _setActionError('无法保存修改');
    } finally {
      if (mounted) setState(() => _saving.remove(messageId));
    }
  }
}

class _NewChatPainter extends CustomPainter {
  const _NewChatPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final box = Path()
      ..moveTo(12, 4)
      ..lineTo(5, 4)
      ..quadraticBezierTo(3, 4, 3, 6)
      ..lineTo(3, 19)
      ..quadraticBezierTo(3, 21, 5, 21)
      ..lineTo(18, 21)
      ..quadraticBezierTo(20, 21, 20, 19)
      ..lineTo(20, 12);
    final pen = Path()
      ..moveTo(9, 15)
      ..lineTo(10, 11.5)
      ..lineTo(18.5, 3)
      ..quadraticBezierTo(19.5, 2, 20.5, 3)
      ..lineTo(21, 3.5)
      ..quadraticBezierTo(22, 4.5, 21, 5.5)
      ..lineTo(12.5, 14)
      ..close();
    canvas.drawPath(box, stroke);
    canvas.drawPath(pen, stroke);
    canvas.drawLine(const Offset(17, 4.5), const Offset(19.5, 7), stroke);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _NewChatPainter oldDelegate) => false;
}

class _PhotoStrip extends StatelessWidget {
  const _PhotoStrip({required this.photos, required this.preview, required this.remove,
    required this.addGallery, required this.addCamera});
  final List<_Photo> photos;
  final ValueChanged<int> preview;
  final ValueChanged<int> remove;
  final VoidCallback? addGallery;
  final VoidCallback? addCamera;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: SizedBox(height: 76, child: ListView(
      scrollDirection: Axis.horizontal,
      children: [
        for (var index = 0; index < photos.length; index++)
          Padding(
            key: ObjectKey(photos[index]),
            padding: const EdgeInsets.only(right: 8, top: 6),
            child: Stack(clipBehavior: Clip.none, children: [
              Pressable(
                scale: 0.94,
                onTap: () => preview(index),
                child: ClipRRect(borderRadius: BorderRadius.circular(16),
                  child: Image.memory(
                    photos[index].bytes,
                    width: 64,
                    height: 64,
                    cacheWidth: 160,
                    gaplessPlayback: true,
                    fit: BoxFit.cover,
                  )),
              ),
              Positioned(left: 4, bottom: 4, child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                child: Text('${index + 1}', style: numStyle(10, color: ink, weight: FontWeight.w600)),
              )),
              Positioned(right: -6, top: -6, child: Pressable(
                semanticLabel: context.tr('移除照片'),
                onTap: () => remove(index),
                child: Container(
                  width: 22, height: 22,
                  decoration: BoxDecoration(color: canvas, shape: BoxShape.circle, border: Border.all(color: border)),
                  child: const Icon(Icons.close_rounded, size: 14, color: ink),
                ),
              )),
            ]),
          ),
        if (addCamera != null)
          Padding(padding: const EdgeInsets.only(right: 8, top: 6), child: Pressable(onTap: addCamera,
            semanticLabel: context.tr('继续拍摄'),
            child: Container(
              width: 64, height: 64,
              decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(16),
                border: Border.all(color: border)),
              child: const Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.photo_camera_outlined, size: 20, color: accent),
                SizedBox(height: 2),
                AppText('连拍', style: TextStyle(fontSize: 11, color: muted)),
              ]),
            ),
          )),
        if (addGallery != null)
          Padding(padding: const EdgeInsets.only(top: 6), child: Pressable(onTap: addGallery, semanticLabel: context.tr('添加照片'),
            child: Container(
              width: 64, height: 64,
              decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(16),
                border: Border.all(color: border)),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Icon(Icons.add_photo_alternate_outlined, size: 20, color: muted),
                Text('${photos.length}/$_maxPhotos', style: numStyle(11, color: muted, weight: FontWeight.w500)),
              ]),
            ),
          )),
      ],
    )),
  );
}

class _Sessions extends ConsumerStatefulWidget {
  const _Sessions({required this.journal, required this.open});
  final AsyncValue<Journal> journal;
  final ValueChanged<String> open;

  @override
  ConsumerState<_Sessions> createState() => _SessionsState();
}

class _SessionsState extends ConsumerState<_Sessions> {
  String? _revealed;
  String? _draggingThread;
  String? _error;
  double _dragWidth = 0;

  bool _isBusy(String thread) {
    final status = ref.read(chatProvider);
    return status.busy && status.thread == thread;
  }

  Future<void> _rename(String thread, String title) async {
    var draft = title;
    final edited = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final valid =
              draft.trim().isNotEmpty &&
              draft.trim().length <= maxConversationTitleLength;
          void save() => Navigator.pop(context, draft.trim());
          return AlertDialog(
            title: const AppText('编辑标题'),
            content: TextFormField(
              initialValue: title,
              autofocus: true,
              maxLength: maxConversationTitleLength,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(labelText: context.tr('会话标题')),
              onChanged: (value) => setDialogState(() => draft = value),
              onFieldSubmitted: (_) {
                if (valid) save();
              },
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const AppText('取消'),
              ),
              FilledButton(
                onPressed: valid ? save : null,
                child: const AppText('确认保存'),
              ),
            ],
          );
        },
      ),
    );
    if (edited == null || !mounted || _isBusy(thread)) return;
    setState(() => _error = null);
    try {
      await ref.read(storeProvider).renameConversation(thread, edited);
      if (!mounted) return;
      ref.invalidate(journalProvider);
      setState(() => _revealed = null);
    } catch (_) {
      if (mounted) setState(() => _error = '无法保存修改');
    }
  }

  Future<void> _delete(String thread) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const AppText('删除会话？'),
        content: const AppText('聊天消息和未确认卡片将被删除。你仍可在记录页查看已保存的日志。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const AppText('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: rose),
            child: const AppText('删除'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted || _isBusy(thread)) return;
    setState(() => _error = null);
    try {
      await ref.read(storeProvider).clearChat(thread);
      if (!mounted) return;
      if (ref.read(threadProvider) == thread) {
        ref.read(threadProvider.notifier).state = newId();
      }
      ref.invalidate(journalProvider);
      setState(() => _revealed = null);
    } catch (_) {
      if (mounted) setState(() => _error = '删除失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(threadProvider);
    final running = ref.watch(chatProvider);
    final history =
        widget.journal.valueOrNull?.conversations.entries.toList() ?? const [];
    return ContentColumn(
      children: [
        Reveal(
          child: FilledButton.icon(
            onPressed: () => widget.open(newId()),
            icon: const Icon(Icons.add_rounded),
            label: const AppText('新建对话'),
          ),
        ),
        if (_error case final error?) InlineActionError(error),
        const SizedBox(height: 14),
        if (history.isEmpty)
          const Reveal(
            delay: Duration(milliseconds: 80),
            child: Surface(
              child: Column(
                children: [
                  Icon(Icons.forum_outlined, size: 36, color: muted),
                  SizedBox(height: 8),
                  AppText('暂无对话', style: TextStyle(color: muted)),
                ],
              ),
            ),
          ),
        for (var index = 0; index < history.length; index++)
          Reveal(
            key: ValueKey(history[index].key),
            delay: Duration(milliseconds: 40 * index.clamp(0, 12)),
            offset: 14,
            child: _sessionRow(history[index], current, running),
          ),
      ],
    );
  }

  Widget _sessionRow(
    MapEntry<String, String> session,
    String current,
    ChatStatus running,
  ) {
    final thread = session.key;
    final title =
        widget.journal.valueOrNull?.conversationTitles[thread] ??
        context.tr(session.value);
    final selected = thread == current;
    final revealed = _revealed == thread;
    final enabled = !running.busy || running.thread != thread;
    final dragging = _draggingThread == thread;
    const actionWidth = 112.0;
    void setRevealed(bool value) =>
        setState(() => _revealed = value ? thread : null);
    Widget action(
      String label,
      IconData icon,
      Color foreground,
      Color fill,
      VoidCallback onPressed,
    ) => Expanded(
          child: SizedBox.expand(
            child: Tooltip(
              message: context.tr(label),
              child: Material(
                color: fill,
                borderRadius: BorderRadius.circular(18),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: enabled ? onPressed : null,
                  child: Center(
                    child: Icon(
                      icon,
                      size: 19,
                      color: enabled
                          ? foreground
                          : foreground.withValues(alpha: 0.4),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

    final card = AnimatedContainer(
      key: ValueKey('session-card-$thread'),
      duration: const Duration(milliseconds: 180),
      constraints: const BoxConstraints(minHeight: 60),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: selected
            ? Color.alphaBlend(accent.withValues(alpha: 0.08), panel)
            : panel,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          const Icon(
            Icons.chevron_right_rounded,
            color: muted,
          ),
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: {
          _DirectionalHorizontalDragRecognizer:
              GestureRecognizerFactoryWithHandlers<
                _DirectionalHorizontalDragRecognizer
              >(
                () => _DirectionalHorizontalDragRecognizer(
                  allowLeft: true,
                  allowRight: revealed,
                ),
                (instance) {
                  instance
                    ..allowLeft = true
                    ..allowRight = revealed
                    ..onStart = (_) {
                      setState(() {
                        _draggingThread = thread;
                        _dragWidth = revealed ? actionWidth : 0;
                        if (!revealed) _revealed = null;
                      });
                    }
                    ..onUpdate = (details) {
                      setState(() {
                        final next = _dragWidth - (details.primaryDelta ?? 0);
                        if (next <= 0) {
                          _dragWidth = 0;
                        } else if (next <= actionWidth) {
                          _dragWidth = next;
                        } else {
                          _dragWidth =
                              actionWidth +
                              ((next - actionWidth) * 0.25).clamp(0.0, 18.0);
                        }
                      });
                    }
                    ..onEnd = (details) {
                      final velocity = details.primaryVelocity ?? 0;
                      final open =
                          velocity < -250 ||
                          (velocity <= 250 && _dragWidth >= actionWidth * 0.38);
                      setState(() {
                        _draggingThread = null;
                        _revealed = open ? thread : null;
                      });
                    }
                    ..onCancel = () {
                      setState(() => _draggingThread = null);
                    };
                },
              ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => revealed ? setRevealed(false) : widget.open(thread),
          onLongPress: () => setRevealed(!revealed),
          child: TweenAnimationBuilder<double>(
            tween: Tween(
              end: dragging
                  ? _dragWidth
                  : revealed
                  ? actionWidth
                  : 0.0,
            ),
            duration: dragging
                ? Duration.zero
                : const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            builder: (context, offset, foreground) {
              final progress = (offset / actionWidth).clamp(0.0, 1.0);
              return ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Stack(
                  children: [
                    Positioned(
                      right: 0,
                      top: 0,
                      bottom: 0,
                      width: actionWidth,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: IgnorePointer(
                          ignoring: dragging || !revealed,
                          child: Opacity(
                            opacity: progress <= 0.01
                                ? 0
                                : (progress * 1.35).clamp(0.0, 1.0),
                            child: Transform.translate(
                              offset: Offset((1 - progress) * 18, 0),
                              child: Transform.scale(
                                scale: 0.88 + 0.12 * progress,
                                alignment: Alignment.centerRight,
                                child: Row(
                                  key: ValueKey('session-actions-$thread'),
                                  children: [
                                    action(
                                      '编辑标题',
                                      Icons.edit_outlined,
                                      ink,
                                      raised,
                                      () => _rename(thread, title),
                                    ),
                                    const SizedBox(width: 8),
                                    action(
                                      '删除会话',
                                      Icons.delete_outline_rounded,
                                      rose,
                                      rose.withValues(alpha: 0.18),
                                      () => _delete(thread),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Transform.translate(
                      offset: Offset(-offset, 0),
                      child: foreground,
                    ),
                  ],
                ),
              );
            },
            child: card,
          ),
        ),
      ),
    );
  }
}

class _LeftSwipeListener extends StatefulWidget {
  const _LeftSwipeListener({
    required this.onStart,
    required this.onUpdate,
    required this.onEnd,
    required this.onCancel,
    required this.child,
  });

  final VoidCallback onStart;
  final ValueChanged<double> onUpdate;
  final ValueChanged<double> onEnd;
  final VoidCallback onCancel;
  final Widget child;

  @override
  State<_LeftSwipeListener> createState() => _LeftSwipeListenerState();
}

class _LeftSwipeListenerState extends State<_LeftSwipeListener> {
  int? _pointer;
  double _dx = 0;
  double _dy = 0;
  bool _tracking = false;
  bool _ignored = false;
  VelocityTracker? _velocity;

  void _reset() {
    _pointer = null;
    _dx = 0;
    _dy = 0;
    _tracking = false;
    _ignored = false;
    _velocity = null;
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (event) {
      if (_pointer != null) return;
      _pointer = event.pointer;
      _dx = 0;
      _dy = 0;
      _tracking = false;
      _ignored = false;
      _velocity = VelocityTracker.withKind(event.kind);
      _velocity!.addPosition(event.timeStamp, event.position);
    },
    onPointerMove: (event) {
      if (event.pointer != _pointer || _ignored) return;
      _velocity?.addPosition(event.timeStamp, event.position);
      if (_tracking) {
        widget.onUpdate(event.delta.dx);
        return;
      }
      _dx += event.delta.dx;
      _dy += event.delta.dy;
      if (_dy.abs() >= kTouchSlop && _dy.abs() >= _dx.abs()) {
        _ignored = true;
        return;
      }
      if (_dx >= 8) {
        _ignored = true;
        return;
      }
      if (_dx <= -kTouchSlop && _dx.abs() > _dy.abs() * 1.2) {
        _tracking = true;
        widget.onStart();
        widget.onUpdate(_dx);
      }
    },
    onPointerUp: (event) {
      if (event.pointer != _pointer) return;
      final wasTracking = _tracking;
      final vx = _velocity?.getVelocity().pixelsPerSecond.dx ?? 0;
      _reset();
      if (wasTracking) widget.onEnd(vx);
    },
    onPointerCancel: (event) {
      if (event.pointer != _pointer) return;
      final wasTracking = _tracking;
      _reset();
      if (wasTracking) widget.onCancel();
    },
    child: widget.child,
  );
}

class _DirectionalHorizontalDragRecognizer
    extends HorizontalDragGestureRecognizer {
  _DirectionalHorizontalDragRecognizer({
    this.allowLeft = true,
    this.allowRight = true,
  });

  bool allowLeft;
  bool allowRight;
  double _dx = 0;
  double _dy = 0;
  bool _decided = false;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _dx = 0;
    _dy = 0;
    _decided = false;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (!_decided && event is PointerMoveEvent) {
      _dx += event.delta.dx;
      _dy += event.delta.dy;
      if (_dy.abs() > _dx.abs() && _dy.abs() >= 8) {
        _decided = true;
        resolve(GestureDisposition.rejected);
        return;
      }
      if (_dx.abs() >= 6) {
        if ((_dx < 0 && !allowLeft) || (_dx > 0 && !allowRight)) {
          _decided = true;
          resolve(GestureDisposition.rejected);
          return;
        }
        _decided = true;
      }
    }
    super.handleEvent(event);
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
  ChatSkill.diet => Icons.rice_bowl_rounded,
  ChatSkill.workout => Icons.fitness_center_rounded,
  ChatSkill.weight => Icons.monitor_weight_rounded,
};

Widget _menuItem(String label, IconData icon, VoidCallback? onPressed) => TextButton(
  onPressed: onPressed,
  style: TextButton.styleFrom(
    minimumSize: const Size(0, 54),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    alignment: Alignment.centerLeft,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    foregroundColor: ink,
  ),
  child: Row(children: [
    Container(width: 38, height: 38, decoration: const BoxDecoration(color: panel, shape: BoxShape.circle),
      child: Icon(icon, color: ink, size: 19)),
    const SizedBox(width: 14),
    Expanded(child: AppText(label, style: const TextStyle(fontSize: 15))),
  ]),
);

String? _imageType(Uint8List data) {
  if (data.length < 12) return null;
  if (data[0] == 0xff && data[1] == 0xd8 && data[2] == 0xff) return 'image/jpeg';
  if (data[0] == 0x89 && ascii.decode(data.sublist(1, 4), allowInvalid: true) == 'PNG') return 'image/png';
  if (ascii.decode(data.sublist(0, 4), allowInvalid: true) == 'RIFF' &&
      ascii.decode(data.sublist(8, 12), allowInvalid: true) == 'WEBP') {
    return 'image/webp';
  }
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
  Widget build(BuildContext context) {
    final body = Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.7);
    final suggestions = [
      ('记午餐', Icons.rice_bowl_rounded, '@记饮食 午餐吃了'),
      ('记训练', Icons.fitness_center_rounded, '@记训练 今天练了'),
      ('今天还剩多少热量', Icons.local_fire_department_rounded, '今天还剩多少热量？'),
      ('调整摄入方案', Icons.tune_rounded, '帮我调整一下摄入方案'),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 8),
      Container(
        width: 44, height: 44,
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFF2BE3A0), Color(0xFF119966)]),
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Icon(Icons.auto_awesome_rounded, color: onAccent, size: 22),
      ),
      const SizedBox(height: 16),
      AppText('你好！发送文字、食物照片，或用 @记饮食 / @记训练 / @记体重 生成草稿。'
        '也可以直接问我「今天还剩多少热量」或「调整我的摄入方案」。', style: body),
      const SizedBox(height: 20),
      if (!loading && !configured)
        Surface(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const AppText('先连接一个模型，就可以开始对话。', style: TextStyle(color: muted)),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(onPressed: setup, icon: const Icon(Icons.key_rounded, size: 18), label: const AppText('配置模型')),
            OutlinedButton(onPressed: sample, child: const AppText('查看示例')),
          ]),
        ]))
      else if (configured)
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (var i = 0; i < suggestions.length; i++)
            Reveal(delay: Duration(milliseconds: 120 + 60 * i), offset: 12, child: Pressable(
              onTap: () => fill(suggestions[i].$3),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: border)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(suggestions[i].$2, size: 16, color: accent),
                  const SizedBox(width: 6),
                  AppText(suggestions[i].$1),
                ]),
              ),
            )),
        ]),
    ]);
  }
}

class _MessageView extends StatelessWidget {
  const _MessageView(this.message, {super.key, this.card});
  final Message message;
  final Widget? card;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (message.role == 'user') {
      final photoTag = RegExp(r'［(已发送(?:\s*\d+\s*张)?照片)］');
      final match = photoTag.firstMatch(message.text);
      final cleanText = message.text.replaceAll(photoTag, '').trim();
      return Align(alignment: Alignment.centerRight, child: Container(
        constraints: const BoxConstraints(maxWidth: 530),
        margin: const EdgeInsets.only(left: 40, bottom: 16),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [const Color(0xFF1C4A3D), const Color(0xFF173A31).withValues(alpha: 0.95)]),
          borderRadius: const BorderRadius.only(topLeft: Radius.circular(20), topRight: Radius.circular(20),
            bottomLeft: Radius.circular(20), bottomRight: Radius.circular(6)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          if (cleanText.isNotEmpty) SelectionArea(child: Text(cleanText, style: theme.textTheme.bodyLarge)),
          if (match != null) ...[
            if (cleanText.isNotEmpty) const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(99)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.photo_library_rounded, size: 14, color: accent),
                const SizedBox(width: 5),
                AppText(match.group(1)!, style: theme.textTheme.bodySmall?.copyWith(color: ink)),
              ]),
            ),
          ],
        ]),
      ));
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 18, right: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (message.text.isNotEmpty)
          SelectionArea(
            child: MarkdownBody(
              data: message.text,
              selectable: false,
              styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(
              p: theme.textTheme.bodyLarge?.copyWith(height: 1.65),
              code: theme.textTheme.bodyMedium?.copyWith(backgroundColor: raised),
              codeblockDecoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(12)),
              blockquoteDecoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(12),
                border: const Border(left: BorderSide(color: accent, width: 3))),
            ),
            imageBuilder: (uri, title, alt) => !isExerciseImage(uri)
                ? Text(alt ?? '图片')
                : Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Image.network(
                      uri.toString(),
                      height: 180,
                      fit: BoxFit.contain,
                      semanticLabel: alt,
                      errorBuilder: (_, _, _) => const AppText('示范图加载失败'),
                    ),
                  ),
            ),
          ),
        if (message.text.isNotEmpty && card != null) const SizedBox(height: 12),
        if (card != null) card!,
      ]),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({super.key, required this.confirmed});
  final bool confirmed;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 300),
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
    decoration: BoxDecoration(
      color: (confirmed ? accent : amber).withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(confirmed ? Icons.check_circle_rounded : Icons.schedule_rounded, size: 13, color: confirmed ? accent : amber),
      const SizedBox(width: 4),
      AppText(confirmed ? '已确认' : '待确认',
        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: confirmed ? accent : amber, fontWeight: FontWeight.w600)),
    ]),
  );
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
      Row(children: [
        Icon(profile != null ? Icons.person_rounded : Icons.tune_rounded, size: 18, color: accent),
        const SizedBox(width: 8),
        Expanded(child: AppText(profile != null ? '修改身体资料' : '修改摄入方案',
          style: Theme.of(context).textTheme.titleMedium)),
      ]),
      const SizedBox(height: 10),
      if (profile != null)
        for (final field in labels.entries)
          if (draft.after[field.key] != draft.before?[field.key])
            Padding(padding: const EdgeInsets.only(bottom: 4),
              child: AppText('${field.value} · ${value(field.key, draft.after[field.key])}')),
      if (plan != null) ...[
        Text(plan.name, style: const TextStyle(fontWeight: FontWeight.w600)),
        for (var index = 0; index < plan.targets.length; index++)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: AppText(
              '${plan.isWeekly ? '周${'一二三四五六日'[index]}' : '每日相同'} · '
              '${plan.targets[index].calories?.round() ?? '自动'} kcal\n'
              '碳水 ${amount(plan.targets[index].carbs)}% · 蛋白质 ${amount(plan.targets[index].protein)}% · 脂肪 ${amount(plan.targets[index].fat)}%',
              style: const TextStyle(color: muted),
            ),
          ),
        if (draft.before?['activeId'] != plans?.activeId)
          const Padding(padding: EdgeInsets.only(top: 6), child: AppText('确认后启用此方案')),
      ],
      const SizedBox(height: 12),
      AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        child: message.confirmed
            ? const _StatusPill(key: ValueKey('done'), confirmed: true)
            : FilledButton(key: const ValueKey('confirm'), onPressed: saving ? null : confirm, child: const AppText('确认修改')),
      ),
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
      Container(
        width: 34, height: 34,
        decoration: BoxDecoration(color: entryColor(entry.kind).withValues(alpha: 0.16), borderRadius: BorderRadius.circular(11)),
        child: Icon(entryIcon(entry.kind), size: 18, color: entryColor(entry.kind)),
      ),
      const SizedBox(width: 10),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        AppText(entry.title, style: Theme.of(context).textTheme.titleMedium),
        Text(entry.day, style: Theme.of(context).textTheme.bodySmall),
      ])),
      const SizedBox(width: 6),
      _StatusPill(confirmed: confirmed),
    ]),
    const SizedBox(height: 14),
    EntryDetails(entry: entry),
    AnimatedSize(
      duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic,
      child: confirmed ? const SizedBox(width: double.infinity) : Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Row(children: [
          Expanded(child: FilledButton(onPressed: saving ? null : confirm, child: const AppText('确认记录'))),
          const SizedBox(width: 8),
          Expanded(child: OutlinedButton(onPressed: saving ? null : edit, child: const AppText('修改'))),
        ]),
      ),
    ),
  ]));
}
