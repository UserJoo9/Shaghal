import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_session.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:path_provider/path_provider.dart';

/// نفس enum الحزمة الأصلية. WEBP بيتحفظ JPEG (مش كل نسخ FFmpeg فيها libwebp).
enum ImageFormat { JPEG, PNG, WEBP }

class VideoThumbnail {
  VideoThumbnail._();

  static int _counter = 0;

  /// لقطة من الفيديو كـ bytes (أو null لو فشل). نفس شكل الحزمة الأصلية.
  static Future<Uint8List?> thumbnailData({
    required String video,
    Map<String, String>? headers,
    ImageFormat imageFormat = ImageFormat.PNG,
    int maxHeight = 0,
    int maxWidth = 0,
    int timeMs = 0,
    int quality = 10,
  }) async {
    try {
      final png = imageFormat == ImageFormat.PNG;
      final ext = png ? 'png' : 'jpg';
      final tmp = await getTemporaryDirectory();
      final out = File(
        '${tmp.path}/vt_${DateTime.now().microsecondsSinceEpoch}_${_counter++}.$ext',
      );

      final String? filter = (maxWidth > 0 && maxHeight > 0)
          ? "scale='min($maxWidth,iw)':'min($maxHeight,ih)'"
              ':force_original_aspect_ratio=decrease'
          : maxWidth > 0
              ? "scale='min($maxWidth,iw)':-2"
              : maxHeight > 0
                  ? "scale=-2:'min($maxHeight,ih)'"
                  : null;

      // JPEG: qscale من 2 (أحسن) لـ 31 (أسوأ)؛ quality هنا 0..100.
      final q = (2 + (100 - quality.clamp(0, 100)) * 29 / 100).round();

      Future<bool> grab(double seconds) async {
        final args = <String>[
          '-y',
          '-ss',
          seconds.toStringAsFixed(3),
          '-i',
          video,
          '-frames:v',
          '1',
          '-an',
          '-sn',
          if (filter != null) ...['-vf', filter],
          if (!png) ...['-q:v', '$q'],
          out.path,
        ];
        final done = Completer<bool>();
        await FFmpegKit.executeWithArgumentsAsync(args, (FFmpegSession s) async {
          final rc = await s.getReturnCode();
          if (!done.isCompleted) done.complete(ReturnCode.isSuccess(rc));
        });
        final ok = await done.future.timeout(
          const Duration(seconds: 20),
          onTimeout: () => false,
        );
        return ok && out.existsSync() && out.lengthSync() > 0;
      }

      var ok = await grab(timeMs / 1000.0);
      // لو الفيديو أقصر من وقت اللقطة، نجرّب أول إطار
      if (!ok && timeMs > 0) ok = await grab(0);
      if (!ok) {
        if (out.existsSync()) out.deleteSync();
        return null;
      }
      final bytes = await out.readAsBytes();
      try {
        out.deleteSync();
      } catch (_) {}
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }
}
