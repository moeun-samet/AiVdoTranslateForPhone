import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../models/character_profile.dart';
import '../models/dialogue_segment.dart';
import '../models/dubbing_failure.dart';

/// Output of vocal/BGM separation.
class VocalSeparationResult {
  final String vocalsWavPath;
  final String instrumentalWavPath;

  const VocalSeparationResult({
    required this.vocalsWavPath,
    required this.instrumentalWavPath,
  });
}

/// Output of segment-level TTS or voice-cloning synthesis.
class SynthesizedSegmentAudio {
  final String segmentId;
  final String audioPath;
  final int actualDurationMs;

  const SynthesizedSegmentAudio({
    required this.segmentId,
    required this.audioPath,
    required this.actualDurationMs,
  });
}

/// Clean boundary between the Flutter Attribution/UI layer and local/desktop audio engines
/// (e.g., Python/FastAPI Demucs + Edge-TTS/VoxCPM worker or local FFmpeg CLI).
/// Keeps UI completely decoupled from API keys and heavy ML runtimes.
abstract class DubbingAudioEngineAdapter {
  /// Separates [sourceAudioPath] into clean vocals and background music/SFX stems.
  Future<VocalSeparationResult> separateVocals({
    required String sourceAudioPath,
    required String outputDir,
  });

  /// Synthesizes Khmer dubbing audio for [segment] using [character.voiceProfileId].
  Future<SynthesizedSegmentAudio> synthesizeSegment(
    DialogueSegment segment,
    CharacterProfile character, {
    required String outputDir,
  });

  /// Time-aligns all synthesized segments to their `[startMs, endMs]` slots, mixes with
  /// [instrumentalWavPath] (ducked), and renders the final dubbed audio/MP4 to [outputPath].
  Future<String> alignAndMix({
    required String videoPath,
    required String instrumentalWavPath,
    required List<SynthesizedSegmentAudio> synthesizedSegments,
    required List<DialogueSegment> timelineSegments,
    required String outputPath,
    double backgroundVolume = 0.25,
  });
}

/// Reference HTTP adapter for connecting the Windows 11 Flutter desktop UI to a
/// local Python/FastAPI worker (e.g. `http://127.0.0.1:8765`).
class LocalHttpDubbingAudioEngineAdapter implements DubbingAudioEngineAdapter {
  final Uri baseUri;
  final http.Client _client;

  LocalHttpDubbingAudioEngineAdapter({
    required this.baseUri,
    http.Client? client,
  }) : _client = client ?? http.Client();

  @override
  Future<VocalSeparationResult> separateVocals({
    required String sourceAudioPath,
    required String outputDir,
  }) async {
    final json = await _postJson('/v1/audio/separate', {
      'source_audio_path': sourceAudioPath,
      'output_dir': outputDir,
    });
    return VocalSeparationResult(
      vocalsWavPath: json['vocals_wav_path'] as String? ?? '',
      instrumentalWavPath: json['instrumental_wav_path'] as String? ?? '',
    );
  }

  @override
  Future<SynthesizedSegmentAudio> synthesizeSegment(
    DialogueSegment segment,
    CharacterProfile character, {
    required String outputDir,
  }) async {
    final json = await _postJson('/v1/tts/synthesize', {
      'segment': segment.toJson(),
      'character': character.toJson(),
      'output_dir': outputDir,
    });
    return SynthesizedSegmentAudio(
      segmentId: segment.id,
      audioPath: json['audio_path'] as String? ?? '',
      actualDurationMs: (json['actual_duration_ms'] as num?)?.toInt() ?? segment.durationMs,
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
    final json = await _postJson('/v1/audio/align-mix', {
      'video_path': videoPath,
      'instrumental_wav_path': instrumentalWavPath,
      'background_volume': backgroundVolume,
      'output_path': outputPath,
      'synthesized_segments': synthesizedSegments
          .map((s) => {
                'segment_id': s.segmentId,
                'audio_path': s.audioPath,
                'actual_duration_ms': s.actualDurationMs,
              })
          .toList(growable: false),
      'timeline_segments': timelineSegments.map((s) => s.toJson()).toList(growable: false),
    });
    return json['output_path'] as String? ?? outputPath;
  }

  Future<Map<String, dynamic>> _postJson(
    String path,
    Map<String, dynamic> payload,
  ) async {
    final uri = baseUri.replace(path: path);
    late final http.Response res;
    try {
      res = await _client
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(minutes: 3));
    } on SocketException catch (e) {
      throw DubbingNetworkFailure(
        'Cannot connect to local dubbing worker at $baseUri.',
        cause: e,
      );
    }

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw DubbingNetworkFailure(
        'Local worker $path failed with HTTP ${res.statusCode}: ${res.body}',
        statusCode: res.statusCode,
      );
    }

    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) return decoded;
      throw MalformedJsonFailure(
        'Local worker $path did not return a JSON object.',
        rawPayload: res.body,
      );
    } on FormatException catch (e) {
      throw MalformedJsonFailure(
        'Local worker $path returned invalid JSON.',
        rawPayload: res.body,
        cause: e,
      );
    }
  }
}
