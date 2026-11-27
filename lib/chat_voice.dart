import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'language.dart';
import 'offline_voice.dart';
import 'style.dart';
import 'voice_model.dart';

enum ChatVoiceStage { idle, starting, listening, transcribing }

class ChatVoice extends ChangeNotifier {
  ChatVoice({
    required this.onResult,
    required this.onError,
    this.onFallback,
    Future<VoiceModelFiles?> Function()? installedModel,
    OfflineVoice Function(void Function(), void Function(String, Object?))?
    offlineVoice,
  }) : _installedModel = installedModel ?? VoiceModel.instance.installed,
       _offlineVoice =
           offlineVoice ??
           ((onReady, onEvent) =>
               OfflineVoice(onReady: onReady, onEvent: onEvent));

  static bool get supportsOffline =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static const _channel = MethodChannel('chatalorie/chat_voice');
  static final _events = StreamController<Object?>.broadcast();
  static int _nextSession = 0;

  final ValueChanged<String> onResult;
  final ValueChanged<String> onError;
  final VoidCallback? onFallback;
  final Future<VoiceModelFiles?> Function() _installedModel;
  final OfflineVoice Function(void Function(), void Function(String, Object?))
  _offlineVoice;
  final level = ValueNotifier<double>(0);
  ChatVoiceStage stage = ChatVoiceStage.idle;
  bool get active => stage != ChatVoiceStage.idle;

  StreamSubscription<Object?>? _subscription;
  Timer? _deadline;
  Timer? _silence;
  int? _session;
  OfflineVoice? _offline;
  bool _usingOffline = false;
  bool _announceOffline = false;
  bool _detectSilence = false;
  String _partial = '';
  double _noiseFloor = 0.08;

  Future<void> start(String locale, {bool offlineOnly = false}) async {
    if (active) return;
    final session = ++_nextSession;
    _session = session;
    _detectSilence = false;
    _partial = '';
    _noiseFloor = 0.08;
    _setStage(ChatVoiceStage.starting);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'event') _events.add(call.arguments);
    });
    _subscription = _events.stream.listen((event) => _receive(session, event));
    if (offlineOnly) {
      await _startOffline(session, announce: false);
      return;
    }
    _deadline = Timer(
      const Duration(seconds: 60),
      () => _systemError(session, 'unavailable'),
    );
    try {
      await _channel.invokeMethod<void>('start', {
        'session': session,
        'locale': locale,
      });
    } on PlatformException catch (error) {
      _systemError(session, error.code);
    } on MissingPluginException {
      _fail(session, 'unavailable');
    }
  }

  void _receive(int session, Object? event) {
    if (_session != session || event is! Map || event['session'] != session) {
      return;
    }
    if (_usingOffline) {
      switch (event['type']) {
        case 'offlineReady':
          _setStage(ChatVoiceStage.listening);
          if (_announceOffline) {
            _announceOffline = false;
            onFallback?.call();
          }
          _deadline?.cancel();
          _deadline = Timer(
            const Duration(seconds: 35),
            () => _offline?.finish(),
          );
          _waitForSpeech(session);
        case 'audio':
          if (stage == ChatVoiceStage.listening && event['pcm'] is Uint8List) {
            _offline?.accept(event['pcm'] as Uint8List);
          }
        case 'offlineError':
          _fail(session, event['code'] as String? ?? 'offlineUnavailable');
      }
      return;
    }
    switch (event['type']) {
      case 'ready':
        _silence?.cancel();
        _detectSilence = event['clientEndpoint'] == true;
        _setStage(ChatVoiceStage.listening);
        _deadline?.cancel();
        _deadline = Timer(const Duration(seconds: 45), () => _finish(session));
        _waitForSpeech(session);
      case 'level':
        final sample = event['level'];
        if (stage != ChatVoiceStage.listening || sample is! num) return;
        final amplitude = sample.clamp(0, 1).toDouble();
        level.value = amplitude;
        if (!_detectSilence) return;
        final sounding = amplitude > math.max(0.18, _noiseFloor + 0.12);
        if (_partial.isEmpty && !sounding) {
          _noiseFloor = _noiseFloor * 0.96 + amplitude * 0.04;
        }
        if (_partial.isNotEmpty && sounding) _waitForSilence(session);
      case 'speech':
        _silence?.cancel();
      case 'partial':
        final words = event['text'];
        final text = words is String ? words.trim() : '';
        if (text.isEmpty || text == _partial) return;
        _partial = text;
        _silence?.cancel();
        if (_detectSilence && stage == ChatVoiceStage.listening) {
          _waitForSilence(session);
        }
      case 'processing':
        _awaitResult(session);
      case 'result':
        _result(session, event['text']);
      case 'error':
        _systemError(session, event['code'] as String? ?? 'unavailable');
    }
  }

  void _waitForSpeech(int session) {
    _silence?.cancel();
    _silence = Timer(
      const Duration(seconds: 8),
      () => _fail(session, 'noSpeech'),
    );
  }

  void _result(int session, Object? words) {
    final text = words is String ? words.trim() : '';
    if (text.isEmpty) {
      _fail(session, 'noSpeech');
    } else {
      cancel();
      onResult(text);
    }
  }

  void _systemError(int session, String code) {
    if (_session != session || _usingOffline) return;
    if (supportsOffline &&
        (code == 'unavailable' || code == 'speechPermission')) {
      unawaited(_startOffline(session, announce: true));
    } else {
      _fail(session, code);
    }
  }

  Future<void> _startOffline(int session, {required bool announce}) async {
    _usingOffline = true;
    _announceOffline = announce;
    _deadline?.cancel();
    _silence?.cancel();
    level.value = 0;
    _setStage(ChatVoiceStage.starting);
    try {
      await _invoke('cancel', session);
      final files = await _installedModel();
      if (_session != session) return;
      if (files == null) {
        _fail(session, 'offlineModelRequired');
        return;
      }
      final offline = _offlineVoice(() => unawaited(_captureOffline(session)), (
        type,
        data,
      ) {
        if (_session != session) return;
        switch (type) {
          case 'level':
            if (stage == ChatVoiceStage.listening && data is num) {
              level.value = data.toDouble();
            }
          case 'speech':
            _silence?.cancel();
          case 'processing':
            unawaited(_invoke('cancel', session));
            _awaitResult(session);
          case 'result':
            _result(session, data);
          case 'error':
            _fail(session, data as String? ?? 'offlineUnavailable');
        }
      });
      _offline = offline;
      _deadline = Timer(
        const Duration(seconds: 60),
        () => _fail(session, 'offlineUnavailable'),
      );
      await offline.start(files);
    } catch (_) {
      _fail(session, 'offlineUnavailable');
    }
  }

  Future<void> _captureOffline(int session) async {
    if (_session != session) return;
    try {
      await _channel.invokeMethod<void>('startOffline', {'session': session});
    } on PlatformException catch (error) {
      _fail(session, error.code);
    } on MissingPluginException {
      _fail(session, 'offlineUnavailable');
    }
  }

  void _waitForSilence(int session) {
    _silence?.cancel();
    _silence = Timer(const Duration(milliseconds: 950), () => _finish(session));
  }

  void _finish(int session) {
    if (_partial.isEmpty) {
      _fail(session, 'noSpeech');
      return;
    }
    _awaitResult(session);
    unawaited(_invoke('finish', session));
  }

  void _awaitResult(int session) {
    _silence?.cancel();
    _deadline?.cancel();
    level.value = 0;
    _setStage(ChatVoiceStage.transcribing);
    _deadline = Timer(
      Duration(seconds: _usingOffline ? 30 : 10),
      () => _usingOffline
          ? _fail(session, 'offlineUnavailable')
          : _systemError(session, 'unavailable'),
    );
  }

  void _fail(int session, String code) {
    if (_session != session) return;
    cancel();
    onError(code);
  }

  Future<void> _invoke(String method, int session) async {
    try {
      await _channel.invokeMethod<void>(method, {'session': session});
    } on PlatformException {
      if (method == 'finish') _systemError(session, 'unavailable');
    } on MissingPluginException {
      if (method == 'finish') _systemError(session, 'unavailable');
    }
  }

  void _setStage(ChatVoiceStage value) {
    if (stage == value) return;
    stage = value;
    notifyListeners();
  }

  void cancel() {
    _clear();
    _setStage(ChatVoiceStage.idle);
  }

  void _clear() {
    final session = _session;
    _session = null;
    _offline?.close();
    _offline = null;
    _usingOffline = false;
    if (session != null) unawaited(_invoke('cancel', session));
    _deadline?.cancel();
    _silence?.cancel();
    unawaited(_subscription?.cancel());
    _subscription = null;
    level.value = 0;
  }

  @override
  void dispose() {
    _clear();
    level.dispose();
    super.dispose();
  }
}

class ChatVoiceIcon extends StatelessWidget {
  const ChatVoiceIcon({super.key});

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(22),
    painter: _VoiceIconPainter(IconTheme.of(context).color ?? onAccent),
  );
}

class _VoiceIconPainter extends CustomPainter {
  const _VoiceIconPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final bars = Paint()
      ..color = color
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round;
    const heights = [4.0, 8.0, 13.0, 8.0, 4.0];
    final center = size.center(Offset.zero);
    for (var index = 0; index < heights.length; index++) {
      final x = center.dx + (index - 2) * 4;
      final halfHeight = heights[index] / 2;
      canvas.drawLine(
        Offset(x, center.dy - halfHeight),
        Offset(x, center.dy + halfHeight),
        bars,
      );
    }
  }

  @override
  bool shouldRepaint(_VoiceIconPainter oldDelegate) =>
      color != oldDelegate.color;
}

class ChatVoiceWave extends StatefulWidget {
  const ChatVoiceWave({super.key, required this.voice, this.onResume});
  final ChatVoice voice;
  final VoidCallback? onResume;

  @override
  State<ChatVoiceWave> createState() => _ChatVoiceWaveState();
}

class _ChatVoiceWaveState extends State<ChatVoiceWave>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  )..repeat();
  final _amplitude = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    _motion.addListener(_smoothLevel);
  }

  void _smoothLevel() {
    final input = widget.voice.level.value;
    final factor = input > _amplitude.value ? 0.32 : 0.11;
    _amplitude.value += (input - _amplitude.value) * factor;
  }

  @override
  void dispose() {
    _motion.dispose();
    _amplitude.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    button: widget.onResume != null,
    onTap: widget.onResume,
    label: context.tr(switch (widget.voice.stage) {
      ChatVoiceStage.starting => '正在打开麦克风',
      ChatVoiceStage.transcribing => '正在转写',
      ChatVoiceStage.listening => '正在聆听',
      ChatVoiceStage.idle => widget.onResume != null ? '继续语音输入' : '语音输入已暂停',
    }),
    child: GestureDetector(
      onTap: widget.onResume,
      excludeFromSemantics: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: SizedBox(
          height: 52,
          width: double.infinity,
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _LiquidWavePainter(
                MediaQuery.disableAnimationsOf(context) ? null : _motion,
                MediaQuery.disableAnimationsOf(context)
                    ? widget.voice.level
                    : _amplitude,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _LiquidWavePainter extends CustomPainter {
  _LiquidWavePainter(this.motion, this.level)
    : super(repaint: Listenable.merge([motion, level]));

  final Animation<double>? motion;
  final ValueListenable<double> level;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.drawRect(bounds, Paint()..color = const Color(0xFF0B201C));
    final phase = (motion?.value ?? 0) * math.pi * 2;
    final amplitude = size.height * (0.035 + 0.22 * level.value);
    for (var layer = 0; layer < 3; layer++) {
      final path = Path();
      for (var step = 0; step <= 40; step++) {
        final x = step / 40;
        final wave = math.sin(x * math.pi * (2 + layer) + phase + layer);
        final y =
            size.height * (0.52 + layer * 0.115) +
            amplitude * (wave + 0.28 * math.sin(x * 14 - phase));
        if (step == 0) {
          path.moveTo(0, y);
        } else {
          path.lineTo(x * size.width, y);
        }
      }
      path
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();
      final shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [const Color(0xFF135C42), Color.lerp(accent, sky, layer / 4)!],
      ).createShader(bounds);
      canvas.drawPath(path, Paint()..shader = shader);
    }
  }

  @override
  bool shouldRepaint(_LiquidWavePainter oldDelegate) =>
      motion != oldDelegate.motion || level != oldDelegate.level;
}
