import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:ffmpeg_kit_flutter_new/statistics.dart';
import 'package:path_provider/path_provider.dart';
import '../models/translation_model.dart';
import 'anti_copyright_service.dart';

class VideoProbeInfo {
  final double durationSec;
  final int width;
  final int height;
  final bool hasAudio;

  const VideoProbeInfo({
    required this.durationSec,
    required this.width,
    required this.height,
    required this.hasAudio,
  });
}

class FfmpegService {
  static const double chunkSec = 240.0;
  static const double chunkOverlapSec = 1.5;

  Future<void> cancelAll() async {
    await FFmpegKit.cancel();
  }

  Future<VideoProbeInfo> probeVideo(String videoPath) async {
    final session = await FFprobeKit.getMediaInformation(videoPath);
    final info = session.getMediaInformation();
    if (info == null) {
      return const VideoProbeInfo(durationSec: 0, width: 1280, height: 720, hasAudio: true);
    }

    final dur = double.tryParse(info.getDuration() ?? '0') ?? 0.0;
    int width = 1280;
    int height = 720;
    bool hasAudio = false;

    for (final stream in info.getStreams()) {
      final type = stream.getType();
      if (type == 'video') {
        width = stream.getWidth() ?? width;
        height = stream.getHeight() ?? height;
      } else if (type == 'audio') {
        hasAudio = true;
      }
    }

    return VideoProbeInfo(
      durationSec: dur,
      width: width,
      height: height,
      hasAudio: hasAudio,
    );
  }

  Future<double> probeAudioDuration(String audioPath) async {
    final session = await FFprobeKit.getMediaInformation(audioPath);
    final info = session.getMediaInformation();
    return double.tryParse(info?.getDuration() ?? '0') ?? 0.0;
  }

  /// Generates and caches a lightweight JPEG thumbnail for a video file.
  Future<String?> generateThumbnail(String videoPath) async {
    try {
      final file = File(videoPath);
      if (!await file.exists()) return null;
      final tmpDir = await getTemporaryDirectory();
      final thumbDir = Directory('${tmpDir.path}/thumbs');
      if (!await thumbDir.exists()) {
        await thumbDir.create(recursive: true);
      }
      final key = videoPath.hashCode.toUnsigned(32).toRadixString(16);
      final outPath = '${thumbDir.path}/thumb_$key.jpg';
      final outFile = File(outPath);
      if (await outFile.exists() && await outFile.length() > 500) {
        return outPath;
      }
      final session = await FFmpegKit.execute(
        '-y -ss 00:00:01 -i "$videoPath" -vframes 1 -vf "scale=320:-2" -q:v 6 "$outPath"',
      );
      final rc = await session.getReturnCode();
      if (ReturnCode.isSuccess(rc) && await outFile.exists()) {
        return outPath;
      }
      // Fallback at 0s if video is < 1s
      final s0 = await FFmpegKit.execute(
        '-y -i "$videoPath" -vframes 1 -vf "scale=320:-2" -q:v 6 "$outPath"',
      );
      if (ReturnCode.isSuccess(await s0.getReturnCode()) && await outFile.exists()) {
        return outPath;
      }
    } catch (_) {}
    return null;
  }

  /// Extracts 16kHz mono MP3 chunks (<= 240s each) for Groq Whisper STT.
  Future<List<({String path, double offsetSec})>> extractAudioChunks({
    required String videoPath,
    required double totalDurationSec,
    void Function(double progress, String status)? onProgress,
  }) async {
    final tmpDir = await getTemporaryDirectory();
    final workDir = Directory('${tmpDir.path}/stt_chunks_${DateTime.now().millisecondsSinceEpoch}');
    await workDir.create(recursive: true);

    final dur = totalDurationSec > 0 ? totalDurationSec : 240.0;
    final chunks = <({String path, double offsetSec})>[];

    if (dur <= chunkSec) {
      onProgress?.call(0.3, 'Extracting 16kHz audio track...');
      final outPath = '${workDir.path}/chunk_0.mp3';
      final session = await FFmpegKit.execute(
        '-y -i "$videoPath" -vn -ac 1 -ar 16000 -b:a 48k "$outPath"',
      );
      final rc = await session.getReturnCode();
      if (!ReturnCode.isSuccess(rc)) {
        final logs = await session.getAllLogsAsString();
        throw Exception('Audio extraction failed: ${logs?.split('\n').last ?? 'FFmpeg error'}');
      }
      chunks.add((path: outPath, offsetSec: 0.0));
      onProgress?.call(1.0, 'Audio extracted.');
      return chunks;
    }

    final totalChunks = ((dur - chunkOverlapSec) / (chunkSec - chunkOverlapSec)).ceil().clamp(1, 200);
    double cursor = 0.0;
    int idx = 0;
    while (cursor < dur) {
      onProgress?.call(idx / totalChunks, 'Extracting audio chunk ${idx + 1}/$totalChunks...');
      final outPath = '${workDir.path}/chunk_$idx.mp3';
      final session = await FFmpegKit.execute(
        '-y -ss ${cursor.toStringAsFixed(2)} -t ${chunkSec.toStringAsFixed(2)} -i "$videoPath" -vn -ac 1 -ar 16000 -b:a 48k "$outPath"',
      );
      final rc = await session.getReturnCode();
      if (!ReturnCode.isSuccess(rc)) {
        throw Exception('Audio chunk $idx extraction failed.');
      }
      chunks.add((path: outPath, offsetSec: cursor));
      cursor += (chunkSec - chunkOverlapSec);
      idx++;
    }
    onProgress?.call(1.0, 'Extracted $idx audio chunks.');
    return chunks;
  }

  /// Detects spoken dialogue time slots locally using FFmpeg silencedetect (0 API keys).
  Future<List<TimedSegment>> detectSpeechSlots({
    required String audioPath,
    required double totalDurationSec,
  }) async {
    final session = await FFmpegKit.execute(
      '-i "$audioPath" -af "silencedetect=noise=-32dB:d=0.45" -f null -',
    );
    final logs = await session.getAllLogsAsString() ?? '';
    final startRe = RegExp(r'silence_start:\s*([0-9.]+)');
    final endRe = RegExp(r'silence_end:\s*([0-9.]+)');

    final silStarts = startRe.allMatches(logs).map((m) => double.tryParse(m.group(1)!) ?? 0.0).toList();
    final silEnds = endRe.allMatches(logs).map((m) => double.tryParse(m.group(1)!) ?? 0.0).toList();

    final slots = <TimedSegment>[];
    double cursor = 0.0;
    final dur = totalDurationSec > 0 ? totalDurationSec : 10.0;

    for (int i = 0; i < silStarts.length; i++) {
      final sStart = silStarts[i];
      if (sStart - cursor >= 0.45) {
        slots.add(TimedSegment(
          index: slots.length,
          start: cursor,
          end: sStart,
          text: 'Dialogue #${slots.length + 1}',
          translatedText: 'Dialogue #${slots.length + 1}',
        ));
      }
      cursor = i < silEnds.length ? silEnds[i] : sStart + 0.5;
    }
    if (dur - cursor >= 0.45) {
      slots.add(TimedSegment(
        index: slots.length,
        start: cursor,
        end: dur,
        text: 'Dialogue #${slots.length + 1}',
        translatedText: 'Dialogue #${slots.length + 1}',
      ));
    }
    if (slots.isEmpty) {
      slots.add(TimedSegment(
        index: 0,
        start: 0.0,
        end: dur,
        text: 'Dialogue #1',
        translatedText: 'Dialogue #1',
      ));
    }
    return slots;
  }

  /// Builds slot-fitted dubbed audio track (44.1kHz stereo WAV) from synthesized segment MP3s.
  Future<String> buildDubbedAudioTrack({
    required List<TimedSegment> segments,
    required double totalDurationSec,
    double voiceSpeed = 1.0,
    bool enableSyncVoice = false,
    void Function(double progress, String status)? onProgress,
  }) async {
    final tmpDir = await getTemporaryDirectory();
    final outPath = '${tmpDir.path}/dubbed_track_${DateTime.now().millisecondsSinceEpoch}.wav';

    final validSegs = segments.where((s) => s.audioPath != null && File(s.audioPath!).existsSync()).toList();
    if (validSegs.isEmpty) {
      // Generate silent track if no voiceover segments
      final dur = totalDurationSec > 0 ? totalDurationSec : 1.0;
      await FFmpegKit.execute(
        '-y -f lavfi -i anullsrc=r=44100:cl=stereo -t ${dur.toStringAsFixed(2)} "$outPath"',
      );
      return outPath;
    }

    // Mix in batches of 12 segments so FFmpeg stays light on low-RAM phones
    const batchSize = 12;
    final batchFiles = <String>[];

    for (int b = 0; b < validSegs.length; b += batchSize) {
      final end = (b + batchSize).clamp(0, validSegs.length);
      final slice = validSegs.sublist(b, end);
      onProgress?.call(
        b / validSegs.length,
        'Aligning voice timing ${b + 1}–$end of ${validSegs.length}...',
      );

      final inputs = StringBuffer();
      final filters = StringBuffer();
      final mixPads = StringBuffer();

      final rawDurations = await Future.wait(
        slice.map((seg) => probeAudioDuration(seg.audioPath!)),
      );

      for (int i = 0; i < slice.length; i++) {
        final seg = slice[i];
        final globalIdx = b + i;
        inputs.write(' -i "${seg.audioPath}"');
        final rawDur = rawDurations[i];
        final nextStart = (globalIdx + 1 < validSegs.length)
            ? validSegs[globalIdx + 1].start
            : seg.end + 0.85;
        // Allow gentle breathing room into silent gaps before the next line so Khmer speech never rushes
        final maxEnd = (nextStart > seg.start + 0.25)
            ? math.min(nextStart - 0.05, seg.end + 0.85)
            : seg.end;
        final slotDur = (maxEnd - seg.start).clamp(0.30, 3600.0);

        double tempo = voiceSpeed.clamp(0.85, 1.25);
        if (rawDur > 0.1) {
          // Trim ~0.12s Edge-TTS leading silence before fitting naturally without chipmunk rushing
          final effectiveDur = (rawDur - 0.12).clamp(0.15, rawDur);
          final needed = (effectiveDur / slotDur) * voiceSpeed;
          if (needed > 1.03) {
            tempo = needed.clamp(1.0, 1.28);
          }
        }

        // Start 60ms earlier (clamped >= 0) to compensate for MP3/AAC frame attack so voice hits right on mouth opening
        final delayMs = ((seg.start - 0.06).clamp(0.0, 86400.0) * 1000).round();
        final tempoFilter = _buildAtempoChain(tempo);
        // Always strip Edge-TTS leading silence so speech starts right on lip movement
        const leadTrim = 'silenceremove=start_periods=1:start_duration=0.01:start_threshold=-50dB,';
        final fadeStart = (slotDur - 0.025).clamp(0.0, slotDur).toStringAsFixed(3);
        final slotTrim = 'atrim=0:${slotDur.toStringAsFixed(3)},afade=t=out:st=$fadeStart:d=0.025,';
        filters.write(
          '[$i:a]aformat=sample_rates=44100:channel_layouts=stereo,$leadTrim$tempoFilter,$slotTrim'
          'adelay=$delayMs|$delayMs[a$i];',
        );
        mixPads.write('[a$i]');
      }

      final batchOut = '${tmpDir.path}/dub_batch_${b}_${DateTime.now().millisecondsSinceEpoch}.wav';
      filters.write('${mixPads}amix=inputs=${slice.length}:duration=longest:normalize=0[out]');

      final cmd = '-y$inputs -filter_complex "${filters.toString()}" -map "[out]" "$batchOut"';
      final session = await FFmpegKit.execute(cmd);
      final rc = await session.getReturnCode();
      if (!ReturnCode.isSuccess(rc)) {
        final logs = await session.getAllLogsAsString();
        throw Exception('Dubbing mix batch failed: ${logs?.split('\n').last ?? ''}');
      }
      batchFiles.add(batchOut);
    }

    if (batchFiles.length == 1) {
      await File(batchFiles.first).rename(outPath);
      return outPath;
    }

    // Final merge of batch WAVs
    final inputs = batchFiles.map((p) => '-i "$p"').join(' ');
    final pads = List.generate(batchFiles.length, (i) => '[$i:a]').join();
    final cmd =
        '-y $inputs -filter_complex "${pads}amix=inputs=${batchFiles.length}:duration=longest:normalize=0[out]" -map "[out]" "$outPath"';
    final session = await FFmpegKit.execute(cmd);
    final rc = await session.getReturnCode();
    for (final bf in batchFiles) {
      try {
        await File(bf).delete();
      } catch (_) {}
    }
    if (!ReturnCode.isSuccess(rc)) {
      throw Exception('Failed to merge dubbed audio batches.');
    }
    onProgress?.call(1.0, 'Dubbed audio track ready.');
    return outPath;
  }

  /// Cleans up temporary STT chunks and intermediate dubbed WAVs to save storage on budget phones.
  Future<void> cleanupTempCaches() async {
    try {
      final tmpDir = await getTemporaryDirectory();
      await for (final entity in tmpDir.list()) {
        final name = entity.uri.pathSegments.where((s) => s.isNotEmpty).lastOrNull ?? '';
        if (entity is Directory && name.startsWith('stt_chunks_')) {
          await entity.delete(recursive: true);
        } else if (entity is File &&
            (name.startsWith('dubbed_track_') ||
                name.startsWith('dub_batch_') ||
                name.startsWith('preview_dubbed_'))) {
          await entity.delete();
        }
      }
    } catch (_) {}
  }

  /// Fast ~1-2s stream-copy mux so user can immediately play & preview translated video before exporting.
  Future<String?> buildPreviewDubbedVideo({
    required String sourceVideoPath,
    required String dubbedAudioPath,
    required bool hasOriginalAudio,
    required String vocalRemovalMode,
    required double bgmVolume,
  }) async {
    try {
      final tmpDir = await getTemporaryDirectory();
      final previewPath = '${tmpDir.path}/preview_dubbed_${DateTime.now().millisecondsSinceEpoch}.mp4';
      final dubFilter = 'aformat=sample_rates=44100:channel_layouts=stereo,volume=1.45';
      final args = <String>['-y', '-i', '"$sourceVideoPath"', '-i', '"$dubbedAudioPath"'];

      if (hasOriginalAudio && vocalRemovalMode != 'mute_original') {
        final vol = bgmVolume.clamp(0.0, 1.0).toStringAsFixed(2);
        args.addAll([
          '-filter_complex',
          '"[0:a]aformat=sample_rates=44100:channel_layouts=stereo,pan=stereo|c0=c0-0.95*c1|c1=c1-0.95*c0,volume=$vol[bg_raw];'
              '[1:a]$dubFilter,asplit=2[dub][dub_sc];'
              '[bg_raw][dub_sc]sidechaincompress=threshold=0.015:ratio=16:attack=10:release=180[bg_ducked];'
              '[bg_ducked][dub]amix=inputs=2:duration=first:normalize=0[a_out]"',
          '-map',
          '0:v:0',
          '-map',
          '[a_out]',
        ]);
      } else {
        args.addAll([
          '-filter_complex',
          '"[1:a]$dubFilter[a_out]"',
          '-map',
          '0:v:0',
          '-map',
          '[a_out]',
        ]);
      }
      args.addAll(['-c:v', 'copy', '-c:a', 'aac', '-b:a', '128k', '-shortest', '"$previewPath"']);
      final session = await FFmpegKit.execute(args.join(' '));
      final rc = await session.getReturnCode();
      if (ReturnCode.isSuccess(rc) && File(previewPath).existsSync()) {
        return previewPath;
      }
    } catch (_) {}
    return null;
  }

  static String _buildAtempoChain(double tempo) {
    final t = tempo.clamp(0.5, 4.0);
    if (t <= 2.0) return 'atempo=${t.toStringAsFixed(3)}';
    final half = (t / 2.0).clamp(0.5, 2.0);
    return 'atempo=2.0,atempo=${half.toStringAsFixed(3)}';
  }

  /// Renders final video with optional dubbed track, vocal suppression/ducking, Blur Mask, Logo, subtitles, and Anti-Copyright shield.
  Future<String> renderExportVideo({
    required String sourceVideoPath,
    required String outputPath,
    required VideoProbeInfo probeInfo,
    String? dubbedAudioPath,
    String? srtPath,
    required String antiCopyrightStyle,
    required String vocalRemovalMode,
    required double bgmVolume,
    required bool muxSubtitles,
    bool fast720pRender = true,
    bool enableBlurMask = false,
    double blurMaskY = 0.78,
    double blurMaskHeight = 0.14,
    String? logoPath,
    String logoPosition = 'top_right',
    double logoScale = 0.16,
    double logoX = 0.78,
    double logoY = 0.04,
    void Function(double progress, String status)? onProgress,
  }) async {
    final outFile = File(outputPath);
    if (!await outFile.parent.exists()) {
      await outFile.parent.create(recursive: true);
    }

    int targetW = probeInfo.width;
    int targetH = probeInfo.height;
    // Keep 100% original video resolution & quality (no downscaling).

    final vf = AntiCopyrightService.buildVideoFilter(
      antiCopyrightStyle,
      width: targetW,
      height: targetH,
      fastMobile: fast720pRender,
    );
    final afShield = AntiCopyrightService.buildAudioShieldFilter(antiCopyrightStyle);

    final args = <String>['-y', '-i', '"$sourceVideoPath"'];
    int nextInputIdx = 1;
    int? dubIdx;
    int? logoIdx;
    int? srtIdx;

    if (dubbedAudioPath != null && File(dubbedAudioPath).existsSync()) {
      args.addAll(['-i', '"$dubbedAudioPath"']);
      dubIdx = nextInputIdx++;
    }
    if (logoPath != null && logoPath.isNotEmpty && File(logoPath).existsSync()) {
      args.addAll(['-i', '"$logoPath"']);
      logoIdx = nextInputIdx++;
    }
    if (muxSubtitles && srtPath != null && File(srtPath).existsSync()) {
      args.addAll(['-i', '"$srtPath"']);
      srtIdx = nextInputIdx++;
    }

    final filterParts = <String>[];
    String currentVPad = '0:v:0';
    int vStep = 0;

    final baseFilters = [if (vf.isNotEmpty) vf];
    if (baseFilters.isNotEmpty) {
      final nextPad = 'v_${vStep++}';
      filterParts.add('[$currentVPad]${baseFilters.join(',')}[$nextPad]');
      currentVPad = nextPad;
    }

    if (enableBlurMask) {
      final safeH = blurMaskHeight.clamp(0.05, 0.35).toStringAsFixed(3);
      final safeY = blurMaskY.clamp(0.0, 1.0 - blurMaskHeight.clamp(0.05, 0.35)).toStringAsFixed(3);
      final nextPad = 'v_${vStep++}';
      filterParts.add(
        '[$currentVPad]split[v_bm0][v_bm1];'
        '[v_bm1]crop=iw:max(12\\,trunc(ih*$safeH/2)*2):0:trunc(ih*$safeY),boxblur=6:1[v_blur];'
        '[v_bm0][v_blur]overlay=0:H*$safeY[$nextPad]',
      );
      currentVPad = nextPad;
    }

    if (logoIdx != null) {
      final lScale = logoScale.clamp(0.06, 0.40).toStringAsFixed(2);
      final logoW = (targetW * double.parse(lScale)).round().clamp(32, 480);
      final lx = logoX.clamp(0.0, 0.92).toStringAsFixed(3);
      final ly = logoY.clamp(0.0, 0.92).toStringAsFixed(3);
      final overlayPos = 'min(W-w\\,max(0\\,W*$lx)):min(H-h\\,max(0\\,H*$ly))';
      final nextPad = 'v_${vStep++}';
      filterParts.add(
        '[$logoIdx:v]scale=$logoW:-2[v_logo];'
        '[$currentVPad][v_logo]overlay=$overlayPos[$nextPad]',
      );
      currentVPad = nextPad;
    }

    final videoMap = currentVPad == '0:v:0' ? '0:v:0' : '[$currentVPad]';

    String? audioMap;
    if (dubIdx != null) {
      final dubQuality =
          'aformat=sample_rates=44100:channel_layouts=stereo,dynaudnorm=f=150:g=15:p=0.90:m=6.0,alimiter=limit=0.95,volume=1.50';
      final dubChain = '[$dubIdx:a]$dubQuality[dub_clean]';
      if (probeInfo.hasAudio && vocalRemovalMode != 'mute_original') {
        final vol = bgmVolume.clamp(0.0, 1.0).toStringAsFixed(2);
        final bgShield = afShield.isNotEmpty ? ',$afShield' : '';
        String bgChain;
        if (vocalRemovalMode == 'acoustic_suppress') {
          bgChain =
              '[0:a]aformat=sample_rates=44100:channel_layouts=stereo,pan=stereo|c0=c0-0.95*c1|c1=c1-0.95*c0,equalizer=f=300:t=q:w=1.2:g=-5,equalizer=f=1200:t=q:w=1.0:g=-8,equalizer=f=3000:t=q:w=1.2:g=-6$bgShield,volume=$vol[bg_clean]';
        } else {
          bgChain = '[0:a]aformat=sample_rates=44100:channel_layouts=stereo$bgShield,volume=$vol[bg_clean]';
        }
        filterParts.add(
          '$bgChain;${dubChain.replaceAll('[dub_clean]', ',asplit=2[dub_clean][dub_sc]')};'
          '[bg_clean][dub_sc]sidechaincompress=threshold=0.015:ratio=16:attack=10:release=180[bg_ducked];'
          '[bg_ducked][dub_clean]amix=inputs=2:duration=first:normalize=0[a_out]',
        );
      } else {
        filterParts.add(dubChain.replaceAll('[dub_clean]', '[a_out]'));
      }
      audioMap = '[a_out]';
    } else if (probeInfo.hasAudio) {
      if (afShield.isNotEmpty) {
        filterParts.add('[0:a]$afShield[a_out]');
        audioMap = '[a_out]';
      } else {
        audioMap = '0:a:0';
      }
    }

    if (filterParts.isNotEmpty) {
      args.addAll(['-filter_complex', '"${filterParts.join(';')}"']);
    }

    args.addAll(['-map', videoMap]);
    if (audioMap != null) {
      args.addAll(['-map', audioMap]);
    }
    if (srtIdx != null) {
      args.addAll(['-map', '$srtIdx:0', '-c:s', 'mov_text']);
    }

    // Zero-cost stream copy when no video filters/overlays are active (~10x faster export, 100% original quality)
    if (videoMap == '0:v:0') {
      args.addAll([
        '-c:v',
        'copy',
        if (audioMap != null) ...['-c:a', 'aac', '-b:a', '128k'],
        '-map_metadata',
        '-1',
        '-map_chapters',
        '-1',
        '-movflags',
        '+faststart',
        '"$outputPath"',
      ]);
      await _runExportFfmpeg(
        args: args,
        totalMs: (probeInfo.durationSec * 1000).round(),
        onProgress: onProgress,
      );
      return outputPath;
    }

    // Try Android hardware GPU encoder (h264_mediacodec) first at full resolution for 3-5x faster export,
    // automatically falling back to libx264 ultrafast if MediaCodec is unavailable on the device.
    final hwArgs = List<String>.from(args)
      ..addAll([
        '-c:v',
        'h264_mediacodec',
        '-b:v',
        '4500k',
        '-pix_fmt',
        'yuv420p',
        '-threads',
        '2',
        '-filter_threads',
        '2',
        if (audioMap != null) ...['-c:a', 'aac', '-b:a', '128k'],
        '-map_metadata',
        '-1',
        '-map_chapters',
        '-1',
        '-movflags',
        '+faststart',
        '"$outputPath"',
      ]);

    try {
      await _runExportFfmpeg(
        args: hwArgs,
        totalMs: (probeInfo.durationSec * 1000).round(),
        onProgress: onProgress,
      );
      return outputPath;
    } catch (e) {
      if (e.toString().contains('cancelled')) rethrow;
      final swArgs = List<String>.from(args)
        ..addAll([
          '-c:v',
          'libx264',
          '-preset',
          'ultrafast',
          '-tune',
          'zerolatency',
          '-crf',
          '19',
          '-pix_fmt',
          'yuv420p',
          '-threads',
          '2',
          if (audioMap != null) ...['-c:a', 'aac', '-b:a', '128k'],
          '-map_metadata',
          '-1',
          '-map_chapters',
          '-1',
          '-movflags',
          '+faststart',
          '"$outputPath"',
        ]);
      await _runExportFfmpeg(
        args: swArgs,
        totalMs: (probeInfo.durationSec * 1000).round(),
        onProgress: onProgress,
      );
      return outputPath;
    }
  }

  Future<void> _runExportFfmpeg({
    required List<String> args,
    required int totalMs,
    void Function(double progress, String status)? onProgress,
  }) async {
    final completer = Completer<void>();

    await FFmpegKit.executeAsync(
      args.join(' '),
      (session) async {
        final rc = await session.getReturnCode();
        if (ReturnCode.isSuccess(rc)) {
          if (!completer.isCompleted) completer.complete();
        } else if (ReturnCode.isCancel(rc)) {
          if (!completer.isCompleted) completer.completeError(Exception('Export cancelled by user.'));
        } else {
          final logs = await session.getAllLogsAsString();
          if (!completer.isCompleted) {
            completer.completeError(Exception('FFmpeg export failed: ${logs?.split('\n').last ?? 'Unknown error'}'));
          }
        }
      },
      null,
      (Statistics stats) {
        if (totalMs > 0) {
          final pct = (stats.getTime() / totalMs).clamp(0.0, 0.99);
          onProgress?.call(pct, 'Rendering MP4 (${(pct * 100).toStringAsFixed(0)}%)...');
        }
      },
    );

    await completer.future;
    onProgress?.call(1.0, 'Export complete!');
  }
}
