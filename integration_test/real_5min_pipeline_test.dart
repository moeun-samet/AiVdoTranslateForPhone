import 'dart:io';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

import 'package:ai_video_translat/models/translation_model.dart';
import 'package:ai_video_translat/services/ffmpeg_service.dart';
import 'package:ai_video_translat/services/gemini_service.dart';
import 'package:ai_video_translat/services/local_whisper_service.dart';
import 'package:ai_video_translat/services/tts_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Real 5-minute video Sync Voice end-to-end benchmark on device', (tester) async {
    final totalSw = Stopwatch()..start();
    final ffmpeg = FfmpegService();
    final whisper = LocalWhisperService();
    final gemini = GeminiService();
    final tts = TtsService();

    const candidatePaths = [
      '/sdcard/Android/data/com.example.ai_video_translat/files/test_input.mp4',
      '/sdcard/Download/ផ្ទះបាយឆ្លងសម័យ - វគ្គ 01 - Part 01.mp4',
      '/sdcard/Download/video.mp4',
    ];

    String? srcPath;
    for (final p in candidatePaths) {
      if (File(p).existsSync()) {
        srcPath = p;
        break;
      }
    }
    expect(srcPath, isNotNull, reason: 'No test video found on device');

    final tmpDir = await getTemporaryDirectory();
    final workVideo = '${tmpDir.path}/test_5min_input.mp4';
    final srcProbe = await ffmpeg.probeVideo(srcPath!);
    debugPrint('SOURCE: $srcPath dur=${srcProbe.durationSec.toStringAsFixed(1)}s ${srcProbe.width}x${srcProbe.height} hasAudio=${srcProbe.hasAudio}');

    // Ensure exact <= 5-minute (300s) real test clip via zero-cost stream copy
    String testVideoPath = srcPath;
    if (srcProbe.durationSec > 305.0) {
      final sliceSw = Stopwatch()..start();
      final s = await FFmpegKit.execute('-y -i "$srcPath" -t 300 -c copy "$workVideo"');
      final rc = await s.getReturnCode();
      expect(ReturnCode.isSuccess(rc), isTrue, reason: 'Failed to slice 5-min clip');
      testVideoPath = workVideo;
      debugPrint('SLICED 5-min real clip in ${sliceSw.elapsedMilliseconds}ms');
    }

    final probe = await ffmpeg.probeVideo(testVideoPath);
    expect(probe.hasAudio, isTrue);

    // 1. Extract audio chunks
    final sw1 = Stopwatch()..start();
    final chunks = await ffmpeg.extractAudioChunks(
      videoPath: testVideoPath,
      totalDurationSec: probe.durationSec,
    );
    debugPrint('[STEP 1] Audio extract: ${sw1.elapsed.inSeconds}s (${chunks.length} chunks)');
    expect(chunks, isNotEmpty);

    // 2. Local Whisper Base + VAD Speech-Slicing
    final sw2 = Stopwatch()..start();
    final sttSegments = await whisper.transcribeAudioChunks(
      chunks: chunks,
      sourceLanguage: 'auto',
      onProgress: (p, msg) => debugPrint('  STT ${(p * 100).round()}%: $msg'),
    );
    debugPrint('[STEP 2] Whisper STT: ${sw2.elapsed.inSeconds}s -> ${sttSegments.length} segments');
    expect(sttSegments, isNotEmpty);

    // 3. Keyless GTX Translation (concurrency=6)
    final sw3 = Stopwatch()..start();
    final translated = await gemini.translateSegmentsWithGtx(
      segments: sttSegments,
      targetLanguageCode: 'km',
    );
    debugPrint('[STEP 3] GTX Translate: ${sw3.elapsed.inSeconds}s -> ${translated.segments.length} segments');
    expect(translated.segments, isNotEmpty);

    // 4. Edge-TTS 100% Piseth (autoGenderVoice: false)
    final sw4 = Stopwatch()..start();
    final ttsRes = await tts.synthesizeSegments(
      segments: translated.segments,
      defaultVoice: TtsVoice.piseth,
      targetLangCode: 'km',
      autoGenderVoice: false,
    );
    debugPrint('[STEP 4] Edge-TTS Piseth: ${sw4.elapsed.inSeconds}s -> ${ttsRes.synthesizedCount}/${ttsRes.totalCount} voiced');
    expect(ttsRes.synthesizedCount, greaterThan(0));
    expect(ttsRes.voiceId, equals(TtsVoice.piseth.id));

    // 5. Build Dubbed Audio Track
    final sw5 = Stopwatch()..start();
    final dubWav = await ffmpeg.buildDubbedAudioTrack(
      segments: ttsRes.segmentsWithAudio,
      totalDurationSec: probe.durationSec,
      enableSyncVoice: true,
    );
    debugPrint('[STEP 5] Dubbed WAV mix: ${sw5.elapsed.inSeconds}s -> ${File(dubWav).lengthSync()} bytes');

    // Verify dubbed WAV is NOT silent using FFmpeg volumedetect
    final vdDub = await FFmpegKit.execute('-i "$dubWav" -af volumedetect -f null -');
    final vdDubLogs = await vdDub.getAllLogsAsString() ?? '';
    final dubMean = RegExp(r'mean_volume:\s*([-\d.]+)\s*dB').firstMatch(vdDubLogs)?.group(1);
    debugPrint('  DUB WAV mean_volume: $dubMean dB');
    expect(double.tryParse(dubMean ?? '-91') ?? -91, greaterThan(-60.0));

    // 6. Export MP4
    final sw6 = Stopwatch()..start();
    final outMp4 = '${tmpDir.path}/test_5min_output.mp4';
    await ffmpeg.renderExportVideo(
      sourceVideoPath: testVideoPath,
      outputPath: outMp4,
      probeInfo: probe,
      dubbedAudioPath: dubWav,
      antiCopyrightStyle: 'ultra_shield_pro',
      vocalRemovalMode: 'acoustic_suppress',
      bgmVolume: 0.15,
      muxSubtitles: false,
      fast720pRender: true,
    );
    debugPrint('[STEP 6] Export MP4: ${sw6.elapsed.inSeconds}s -> ${File(outMp4).lengthSync()} bytes');

    final outProbe = await ffmpeg.probeVideo(outMp4);
    expect(outProbe.hasAudio, isTrue);

    final vdOut = await FFmpegKit.execute('-i "$outMp4" -af volumedetect -f null -');
    final vdOutLogs = await vdOut.getAllLogsAsString() ?? '';
    final outMean = RegExp(r'mean_volume:\s*([-\d.]+)\s*dB').firstMatch(vdOutLogs)?.group(1);
    debugPrint('  EXPORT MP4 mean_volume: $outMean dB | TOTAL TIME: ${totalSw.elapsed.inSeconds}s');
    expect(double.tryParse(outMean ?? '-91') ?? -91, greaterThan(-60.0));
  }, timeout: const Timeout(Duration(minutes: 15)));
}
