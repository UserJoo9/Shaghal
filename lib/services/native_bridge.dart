import 'dart:async';
import 'dart:io';

import 'package:app_links/app_links.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_session.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter/services.dart';

class NativeBridge {
  NativeBridge._();
  static final NativeBridge instance = NativeBridge._();

  static const _channel = MethodChannel('com.yalkhodary.shaghal/native');
  final _appLinks = AppLinks();
  StreamSubscription<Uri>? _linkSub;
  bool _initialized = false;

  Future<void> initShareListener(void Function(List<String> urls) onSharedUrls) async {
    if (_initialized) return;
    _initialized = true;

    void handleUri(Uri? uri) {
      if (uri == null) return;
      final q = uri.queryParameters['url'];
      if (q != null && q.trim().isNotEmpty) {
        onSharedUrls([q.trim()]);
        return;
      }
      if (uri.scheme == 'http' || uri.scheme == 'https') {
        onSharedUrls([uri.toString()]);
      }
    }

    if (Platform.isIOS || Platform.isAndroid) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onSharedUrls') {
          final arg = call.arguments;
          if (arg is List) {
            final urls = arg
                .whereType<String>()
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList();
            if (urls.isNotEmpty) onSharedUrls(urls);
          }
        } else if (call.method == 'onSharedUrl') {
          final arg = call.arguments;
          if (arg is String && arg.trim().isNotEmpty) {
            onSharedUrls([arg.trim()]);
          }
        }
      });
      try {
        final pending =
            await _channel.invokeListMethod<String>('consumePendingSharedUrls');
        final urls = (pending ?? const [])
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        if (urls.isNotEmpty) {
          onSharedUrls(urls);
        }
      } catch (_) {}
    }

    try {
      handleUri(await _appLinks.getInitialLink());
    } catch (_) {}

    _linkSub = _appLinks.uriLinkStream.listen(
      handleUri,
      onError: (_) {},
    );
  }

  Future<void> muxVideoAndAudio({
    required String videoPath,
    required String audioPath,
    required String outputPath,
  }) async {
    if (Platform.isIOS) {
      await _channel.invokeMethod('muxVideoAndAudio', {
        'videoPath': videoPath,
        'audioPath': audioPath,
        'outputPath': outputPath,
      });
      return;
    }

    if (Platform.isAndroid) {
      // أندرويد مفيهوش أمر ffmpeg في الـ PATH، فبنستخدم FFmpegKit.
      await _runFfmpegKit([
        '-y',
        '-i',
        videoPath,
        '-i',
        audioPath,
        '-c',
        'copy',
        '-map',
        '0:v:0',
        '-map',
        '1:a:0',
        outputPath,
      ]);
      return;
    }

    final res = await Process.run('ffmpeg', [
      '-y',
      '-i',
      videoPath,
      '-i',
      audioPath,
      '-c',
      'copy',
      outputPath,
    ]);
    if (res.exitCode != 0) {
      throw Exception('ffmpeg mux failed: ${res.stderr}');
    }
  }

  Future<void> extractAudio({
    required String inputPath,
    required String outputPath,
  }) async {
    if (Platform.isIOS) {
      await _channel.invokeMethod('extractAudio', {
        'inputPath': inputPath,
        'outputPath': outputPath,
      });
      return;
    }

    if (Platform.isAndroid) {
      await _runFfmpegKit([
        '-y',
        '-i',
        inputPath,
        '-vn',
        '-c:a',
        'aac',
        '-b:a',
        '192k',
        outputPath,
      ]);
      return;
    }

    final res = await Process.run('ffmpeg', [
      '-y',
      '-i',
      inputPath,
      '-vn',
      '-c:a',
      'aac',
      '-b:a',
      '192k',
      outputPath,
    ]);
    if (res.exitCode != 0) {
      throw Exception('ffmpeg audio extract failed: ${res.stderr}');
    }
  }

  Future<void> _runFfmpegKit(List<String> args) async {
    final done = Completer<void>();
    await FFmpegKit.executeWithArgumentsAsync(args, (FFmpegSession s) async {
      final rc = await s.getReturnCode();
      if (ReturnCode.isSuccess(rc)) {
        if (!done.isCompleted) done.complete();
      } else {
        final logs = await s.getAllLogsAsString();
        final tail = logs == null || logs.length <= 240
            ? (logs ?? 'FFmpeg failed ($rc)')
            : logs.substring(logs.length - 240);
        if (!done.isCompleted) done.completeError(Exception(tail.trim()));
      }
    });
    return done.future;
  }

  void dispose() {
    _linkSub?.cancel();
    _linkSub = null;
  }
}
