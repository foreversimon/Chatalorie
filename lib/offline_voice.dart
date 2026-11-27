import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'voice_model.dart';

class OfflineVoice {
  OfflineVoice({required this.onReady, required this.onEvent});

  static const sampleRate = 16000;
  final void Function() onReady;
  final void Function(String, Object?) onEvent;
  ReceivePort? _events;
  SendPort? _commands;
  bool _closed = false;

  Future<void> start(VoiceModelFiles files) async {
    final events = ReceivePort();
    _events = events;
    events.listen((message) {
      if (message is SendPort) {
        _commands = message;
        if (_closed) {
          _stopWorker();
        } else {
          onReady();
        }
      } else if (message is List) {
        _stopWorker();
        if (!_closed) onEvent('error', 'offlineUnavailable');
      } else if (!_closed && message is (String, Object?)) {
        onEvent(message.$1, message.$2);
      }
    });
    try {
      await Isolate.spawn(
        _runOfflineVoice,
        (events.sendPort, files),
        onError: events.sendPort,
        debugName: 'offline voice',
      );
    } catch (_) {
      _stopWorker();
      if (!_closed) onEvent('error', 'offlineUnavailable');
    }
  }

  void accept(Uint8List pcm) {
    if (!_closed) _commands?.send(pcm);
  }

  void finish() => _commands?.send('finish');

  void close() {
    _closed = true;
    // A worker still initializing receives the stop command when it publishes its port.
    if (_commands != null) _stopWorker();
  }

  void _stopWorker() {
    _commands?.send('stop');
    _commands = null;
    _events?.close();
    _events = null;
  }
}

Future<void> _runOfflineVoice((SendPort, VoiceModelFiles) startup) async {
  final (output, files) = startup;
  final commands = ReceivePort();
  sherpa.VoiceActivityDetector? detector;
  try {
    sherpa.initBindings();
    final vad = sherpa.VoiceActivityDetector(
      config: sherpa.VadModelConfig(
        sileroVad: sherpa.SileroVadModelConfig(
          model: files.vad,
          minSilenceDuration: 0.95,
          minSpeechDuration: 0.20,
          maxSpeechDuration: 30,
        ),
        sampleRate: OfflineVoice.sampleRate,
      ),
      bufferSizeInSeconds: 45,
    );
    detector = vad;
    output.send(commands.sendPort);
    var heardSpeech = false;
    await for (final command in commands) {
      if (command == 'stop') return;
      if (command == 'finish') {
        vad.flush();
      } else if (command is Uint8List) {
        final data = ByteData.sublistView(command);
        final samples = Float32List(data.lengthInBytes ~/ 2);
        var squared = 0.0;
        for (var index = 0; index < samples.length; index++) {
          final sample = data.getInt16(index * 2, Endian.little) / 32768;
          samples[index] = sample;
          squared += sample * sample;
        }
        if (samples.isEmpty) continue;
        final rms = math.sqrt(squared / samples.length);
        final decibels = 20 * math.log(math.max(rms, 0.00001)) / math.ln10;
        output.send(('level', ((decibels + 52) / 42).clamp(0.0, 1.0)));
        vad.acceptWaveform(samples);
        if (!heardSpeech && vad.isDetected()) {
          heardSpeech = true;
          output.send(('speech', null));
        }
      }
      if (!vad.isEmpty()) {
        output.send(('processing', null));
        final text = _transcribe(files, vad.front().samples);
        output.send(('result', text));
        return;
      }
      if (command == 'finish') {
        output.send(('error', 'noSpeech'));
        return;
      }
    }
  } catch (_) {
    output.send(('error', 'offlineUnavailable'));
  } finally {
    detector?.free();
    commands.close();
  }
}

String _transcribe(VoiceModelFiles files, Float32List samples) {
  final recognizer = sherpa.OfflineRecognizer(
    sherpa.OfflineRecognizerConfig(
      model: sherpa.OfflineModelConfig(
        senseVoice: sherpa.OfflineSenseVoiceModelConfig(
          model: files.model,
          language: 'auto',
          useInverseTextNormalization: true,
        ),
        tokens: files.tokens,
        numThreads: 2,
      ),
    ),
  );
  try {
    final stream = recognizer.createStream();
    try {
      stream.acceptWaveform(
        samples: samples,
        sampleRate: OfflineVoice.sampleRate,
      );
      recognizer.decode(stream);
      return recognizer.getResult(stream).text.trim();
    } finally {
      stream.free();
    }
  } finally {
    recognizer.free();
  }
}
