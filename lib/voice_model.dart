import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import 'language.dart';

typedef VoiceModelFiles = ({String model, String tokens, String vad});

const _mirrorHost = 'hf-mirror.net';
const _senseVoice =
    'https://huggingface.co/csukuangfj/'
    'sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17';

const _files = [
  (
    name: 'silero_vad.onnx',
    url:
        'https://huggingface.co/csukuangfj/vad/resolve/'
        'af4fcfc9b8305246b1fe2ebcaf248975673166f1/silero_vad.onnx',
    checksum:
        'a35ebf52fd3ce5f1469b2a36158dba761bc47b973ea3382b3186ca15b1f5af28',
    limit: 2 * 1024 * 1024,
  ),
  (
    name: 'tokens.txt',
    url: '$_senseVoice/raw/86f7114c4a83bcba0c609dd8d8dfa730d967ade9/tokens.txt',
    checksum:
        'f449eb28dc567533d7fa59be34e2abca8784f771850c78a47fb731a31429a1dc',
    limit: 512 * 1024,
  ),
  (
    name: 'model.int8.onnx',
    url: '$_senseVoice/resolve/main/model.int8.onnx',
    checksum:
        'c71f0ce00bec95b07744e116345e33d8cbbe08cef896382cf907bf4b51a2cd51',
    limit: 245 * 1024 * 1024,
  ),
];

class VoiceModel {
  static final instance = VoiceModel();
  Future<void>? _installing;

  Future<Directory> _directory() async => Directory(
    path.join(
      (await getApplicationSupportDirectory()).path,
      'voice',
      'sensevoice-int8-v1',
    ),
  );

  Future<VoiceModelFiles?> installed() async {
    final dir = await _directory();
    for (final item in _files) {
      if (!await File(path.join(dir.path, item.name)).exists()) return null;
    }
    return (
      model: path.join(dir.path, 'model.int8.onnx'),
      tokens: path.join(dir.path, 'tokens.txt'),
      vad: path.join(dir.path, 'silero_vad.onnx'),
    );
  }

  Future<void> install(
    CancelToken cancelToken,
    void Function(double?) onProgress,
  ) => _installing ??= _install(
    cancelToken,
    onProgress,
  ).whenComplete(() => _installing = null);

  Future<void> _install(
    CancelToken cancelToken,
    void Function(double?) onProgress,
  ) async {
    final dir = await (await _directory()).create(recursive: true);
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 45),
        receiveDataWhenStatusError: false,
        headers: {HttpHeaders.acceptEncodingHeader: 'identity'},
      ),
    );
    try {
      for (final item in _files) {
        final target = File(path.join(dir.path, item.name));
        if (await target.exists()) continue;
        final pending = File('${target.path}.download');
        final upstream = Uri.parse(item.url);
        final showsProgress = item.name == 'model.int8.onnx';
        for (final source in [upstream.replace(host: _mirrorHost), upstream]) {
          if (cancelToken.isCancelled) throw cancelToken.cancelError!;
          if (showsProgress) onProgress(null);
          try {
            final response = await dio.getUri<ResponseBody>(
              source,
              options: Options(responseType: ResponseType.stream),
              cancelToken: cancelToken,
            );
            final total = int.tryParse(
              response.headers.value('content-length') ?? '',
            );
            var received = 0;
            final sink = pending.openWrite();
            try {
              await for (final chunk in response.data!.stream) {
                received += chunk.length;
                if (cancelToken.isCancelled) throw cancelToken.cancelError!;
                if (received > item.limit) {
                  throw const FormatException(
                    'Model file exceeds its size limit',
                  );
                }
                sink.add(chunk);
                await sink.flush();
                if (showsProgress) {
                  onProgress(
                    total == null || total <= 0
                        ? null
                        : (received * 100 ~/ total).clamp(0, 100) / 100,
                  );
                }
              }
            } finally {
              await sink.close();
            }
            final checksum = await sha256.bind(pending.openRead()).first;
            if (received == 0 ||
                (total != null && total != received) ||
                checksum.toString() != item.checksum) {
              throw const FormatException('Invalid model download');
            }
            if (cancelToken.isCancelled) throw cancelToken.cancelError!;
            await pending.rename(target.path);
            break;
          } on Exception catch (error) {
            if (source == upstream ||
                cancelToken.isCancelled ||
                error is FileSystemException) {
              rethrow;
            }
          } finally {
            if (await pending.exists()) await pending.delete();
          }
        }
      }
    } finally {
      dio.close(force: true);
    }
  }
}

Future<bool> showVoiceModel(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _VoiceModelDialog(),
    ) ??
    false;

class _VoiceModelDialog extends StatefulWidget {
  const _VoiceModelDialog();

  @override
  State<_VoiceModelDialog> createState() => _VoiceModelDialogState();
}

class _VoiceModelDialogState extends State<_VoiceModelDialog> {
  late final _installed = VoiceModel.instance.installed();
  CancelToken? _download;
  double? _progress;
  bool _failed = false;

  Future<void> _install() async {
    final cancellation = CancelToken();
    setState(() {
      _download = cancellation;
      _progress = null;
      _failed = false;
    });
    try {
      await VoiceModel.instance.install(cancellation, (progress) {
        if (mounted && _progress != progress)
          setState(() => _progress = progress);
      });
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) setState(() => _failed = !cancellation.isCancelled);
    } finally {
      if (mounted) setState(() => _download = null);
    }
  }

  @override
  void dispose() {
    _download?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<VoiceModelFiles?>(
    future: _installed,
    builder: (context, snapshot) {
      final ready = snapshot.data != null;
      final downloading = _download != null;
      return AlertDialog(
        title: const AppText('离线语音'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppText(ready ? '离线模型已安装' : '下载约 241 MB。安装后，系统语音不可用时将自动使用手机转写。'),
            if (downloading) ...[
              const SizedBox(height: 16),
              LinearProgressIndicator(value: _progress),
            ],
            if (_failed) ...[
              const SizedBox(height: 12),
              const AppText('下载失败，请检查网络后重试'),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, ready),
            child: AppText(ready ? '关闭' : '取消'),
          ),
          if (!ready)
            FilledButton(
              onPressed:
                  downloading ||
                      snapshot.connectionState != ConnectionState.done
                  ? null
                  : _install,
              child: const AppText('下载离线模型'),
            ),
        ],
      );
    },
  );
}
