import 'dart:io';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import '../../../models/translation_model.dart';
import '../../../services/ffmpeg_service.dart';
import '../../../services/tts_service.dart';
import '../models/character_profile.dart';
import '../models/dialogue_segment.dart';
import '../models/dubbing_failure.dart';
import 'dubbing_audio_engine_adapter.dart';

/// In-app implementation of [DubbingAudioEngineAdapter] powered directly by this
/// project's own [FfmpegService] and [TtsService] (Edge-TTS + FFmpegKit).
/// Requires zero external servers or other repositories.
class OnDeviceDubbingAudioEngineAdapter implements DubbingAudioEngineAdapter {
  final FfmpegService _ffmpegService;
  final TtsService _ttsService;

  OnDeviceDubbingAudioEngineAdapter({
    FfmpegService? ffmpegService,
    TtsService? ttsService,
  })  : _ffmpegService = ffmpegService ?? FfmpegService(),
        _ttsService = ttsService ?? TtsService();

  @override
  Future<VocalSeparationResult> separateVocals({
    required String sourceAudioPath,
    required String outputDir,
  }) async {
    final src = File(sourceAudioPath);
    if (!await src.exists()) {
      throw InvalidSegmentsFailure('Source audio not found: $sourceAudioPath');
    }

    await Directory(outputDir).create(recursive: true);
    final vocalsPath = '$outputDir/vocals_${DateTime.now().millisecondsSinceEpoch}.wav';
    final bgmPath = '$outputDir/bgm_${DateTime.now().millisecondsSinceEpoch}.wav';

    // Isolate dialogue band (100Hz-3.8kHz) for vocals stem
    final vocalSession = await FFmpegKit.execute(
      '-y -i "$sourceAudioPath" -vn -af "highpass=f=100,lowpass=f=3800" -ac 1 -ar 16000 "$vocalsPath"',
    );
    final vocalRc = await vocalSession.getReturnCode();
    if (!ReturnCode.isSuccess(vocalRc)) {
      throw const DubbingNetworkFailure('FFmpeg failed to extract vocals stem.');
    }

    // Center-channel vocal suppression for clean instrumental/BGM stem
    final bgmSession = await FFmpegKit.execute(
      '-y -i "$sourceAudioPath" -vn -af "stereotools=mlev=0.05:slev=1.0,acompressor=threshold=-20dB:ratio=2" -ac 2 -ar 44100 "$bgmPath"',
    );
    final bgmRc = await bgmSession.getReturnCode();
    if (!ReturnCode.isSuccess(bgmRc)) {
      // Fallback: copy original audio at reduced gain if mono source
      await FFmpegKit.execute(
        '-y -i "$sourceAudioPath" -vn -af "volume=0.35" -ac 2 -ar 44100 "$bgmPath"',
      );
    }

    return VocalSeparationResult(
      vocalsWavPath: vocalsPath,
      instrumentalWavPath: bgmPath,
    );
  }

  @override
  Future<SynthesizedSegmentAudio> synthesizeSegment(
    DialogueSegment segment,
    CharacterProfile character, {
    required String outputDir,
  }) async {
    final text = segment.translatedKhmerText.trim().isNotEmpty
        ? segment.translatedKhmerText.trim()
        : segment.sourceText.trim();
    if (text.isEmpty) {
      throw InvalidSegmentsFailure('Segment ${segment.id} has empty dialogue text.');
    }

    await Directory(outputDir).create(recursive: true);
    final voiceId = character.voiceProfileId.trim().isNotEmpty
        ? character.voiceProfileId
        : KhmerVoicePresets.defaultVoiceForGender(character.gender);

    final bytes = await _ttsService.synthesizeSingleBytes(
      text: text,
      voiceId: voiceId,
    );
    if (bytes == null || bytes.isEmpty) {
      throw DubbingNetworkFailure('Edge-TTS returned empty audio for ${segment.id}.');
    }

    final outPath = '$outputDir/${segment.id}_${character.id}.mp3';
    await File(outPath).writeAsBytes(bytes, flush: true);
    final durSec = await _ffmpegService.probeAudioDuration(outPath);

    return SynthesizedSegmentAudio(
      segmentId: segment.id,
      audioPath: outPath,
      actualDurationMs: (durSec * 1000).round(),
    );
  }

  @override
  Future<String> alignAndMix({
    required String videoPath,
    required String instrumentalWavPath,
    required List<SynthesizedSegmentAudio> synthesizedSegments,
    required List<DialogueSegment> timelineSegments,
    required String outputPath,
    double backgroundVolume = 0.25,
  }) async {
    final audioById = <String, String>{
      for (final s in synthesizedSegments) s.segmentId: s.audioPath,
    };

    final timed = <TimedSegment>[];
    double maxEndSec = 1.0;
    for (int i = 0; i < timelineSegments.length; i++) {
      final seg = timelineSegments[i];
      final startSec = seg.startMs / 1000.0;
      final endSec = seg.endMs / 1000.0;
      if (endSec > maxEndSec) maxEndSec = endSec;
      timed.add(
        TimedSegment(
          index: i,
          start: startSec,
          end: endSec,
          text: seg.sourceText,
          translatedText: seg.translatedKhmerText,
          audioPath: audioById[seg.id],
          gender: seg.gender == CharacterGender.male ? 'M' : 'F',
        ),
      );
    }

    final dubbedTrackPath = await _ffmpegService.buildDubbedAudioTrack(
      segments: timed,
      totalDurationSec: maxEndSec,
    );

    final bgVol = backgroundVolume.clamp(0.0, 1.0).toStringAsFixed(2);
    final hasBgm = File(instrumentalWavPath).existsSync();
    final filter = hasBgm
        ? '[1:a]volume=1.0[dub];[2:a]volume=$bgVol[bgm];[dub][bgm]amix=inputs=2:duration=longest:dropout_transition=2[aout]'
        : '[1:a]volume=1.0[aout]';

    final cmd = hasBgm
        ? '-y -i "$videoPath" -i "$dubbedTrackPath" -i "$instrumentalWavPath" -filter_complex "$filter" -map 0:v:0 -map "[aout]" -c:v copy -c:a aac -b:a 192k -shortest "$outputPath"'
        : '-y -i "$videoPath" -i "$dubbedTrackPath" -filter_complex "$filter" -map 0:v:0 -map "[aout]" -c:v copy -c:a aac -b:a 192k -shortest "$outputPath"';

    final session = await FFmpegKit.execute(cmd);
    final rc = await session.getReturnCode();
    if (!ReturnCode.isSuccess(rc)) {
      throw const DubbingNetworkFailure('FFmpeg failed to align and mix final dubbed MP4.');
    }
    return outputPath;
  }
}
