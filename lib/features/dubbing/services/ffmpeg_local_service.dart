import 'dart:io';
import '../models/dubbing_failure.dart';

/// Represents an extracted audio chunk with its start offset in milliseconds.
class AudioChunkInfo {
  final String path;
  final int offsetMs;

  const AudioChunkInfo({
    required this.path,
    required this.offsetMs,
  });
}

/// Pure Dart `Process.run` FFmpeg wrapper for Windows 11 Desktop & CLI environments.
/// Automatically resolves `ffmpeg.exe` from project `tools/` or system `PATH`.
class FfmpegLocalService {
  final String? customFfmpegPath;

  const FfmpegLocalService({this.customFfmpegPath});

  /// Resolves the `ffmpeg` binary path or throws [FfmpegNotFoundFailure].
  Future<String> resolveFfmpegPath() async {
    final candidates = <String>[
      if (customFfmpegPath != null && customFfmpegPath!.trim().isNotEmpty)
        customFfmpegPath!.trim(),
      if (Platform.isWindows) ...[
        '${Directory.current.path}\\tools\\ffmpeg.exe',
        '${Directory.current.path}\\tools\\ffmpeg\\ffmpeg.exe',
        'ffmpeg.exe',
      ] else ...[
        '${Directory.current.path}/tools/ffmpeg',
        'ffmpeg',
      ],
    ];

    for (final candidate in candidates) {
      if (candidate.contains('\\') || candidate.contains('/')) {
        if (await File(candidate).exists()) return candidate;
      } else {
        try {
          final res = await Process.run(candidate, const ['-version']);
          if (res.exitCode == 0) return candidate;
        } catch (_) {
          // Try next candidate
        }
      }
    }
    throw const FfmpegNotFoundFailure();
  }

  /// Extracts mono 16kHz audio (`mp3` or `wav`) from [videoPath].
  Future<String> extractMono16kAudio({
    required String videoPath,
    required String outputAudioPath,
    bool asMp3 = true,
  }) async {
    if (!await File(videoPath).exists()) {
      throw InvalidSegmentsFailure('Input video not found: $videoPath');
    }
    final ffmpeg = await resolveFfmpegPath();
    await Directory(File(outputAudioPath).parent.path).create(recursive: true);

    final args = <String>[
      '-y',
      '-i',
      videoPath,
      '-vn',
      '-ac',
      '1',
      '-ar',
      '16000',
      if (asMp3) ...['-c:a', 'libmp3lame', '-b:a', '64k'] else ...['-c:a', 'pcm_s16le'],
      outputAudioPath,
    ];

    final res = await Process.run(ffmpeg, args);
    if (res.exitCode != 0 || !await File(outputAudioPath).exists()) {
      throw DubbingNetworkFailure('FFmpeg audio extraction failed: ${res.stderr}');
    }
    return outputAudioPath;
  }

  /// Splits [audioPath] into chunks of [chunkDurationSec] (default 75s, within 60-90s)
  /// so each chunk fits comfortably within Groq Whisper and Gemini inline audio limits.
  Future<List<AudioChunkInfo>> splitAudioIntoChunks({
    required String audioPath,
    required String outputDir,
    int chunkDurationSec = 75,
  }) async {
    if (!await File(audioPath).exists()) {
      throw InvalidSegmentsFailure('Audio file not found: $audioPath');
    }
    final ffmpeg = await resolveFfmpegPath();
    await Directory(outputDir).create(recursive: true);

    final ext = audioPath.toLowerCase().endsWith('.wav') ? 'wav' : 'mp3';
    final pattern = '$outputDir${Platform.pathSeparator}chunk_%03d.$ext';

    final res = await Process.run(ffmpeg, [
      '-y',
      '-i',
      audioPath,
      '-f',
      'segment',
      '-segment_time',
      '$chunkDurationSec',
      '-c',
      'copy',
      pattern,
    ]);

    if (res.exitCode != 0) {
      throw DubbingNetworkFailure('FFmpeg chunk splitting failed: ${res.stderr}');
    }

    final files = Directory(outputDir)
        .listSync()
        .whereType<File>()
        .where((f) => f.path.contains('chunk_') && f.path.endsWith('.$ext'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));

    if (files.isEmpty) {
      throw const InvalidSegmentsFailure('FFmpeg produced zero audio chunks.');
    }

    return List.generate(
      files.length,
      (i) => AudioChunkInfo(
        path: files[i].path,
        offsetMs: i * chunkDurationSec * 1000,
      ),
    );
  }

  /// Muxes [dubbedAudioPath] back into [videoPath] (optionally mixing with original audio
  /// at [originalAudioVolume]) and writes the result to [outputVideoPath].
  Future<String> muxDubbedAudioToVideo({
    required String videoPath,
    required String dubbedAudioPath,
    required String outputVideoPath,
    double originalAudioVolume = 0.20,
  }) async {
    final ffmpeg = await resolveFfmpegPath();
    await Directory(File(outputVideoPath).parent.path).create(recursive: true);

    final bgVol = originalAudioVolume.clamp(0.0, 1.0).toStringAsFixed(2);
    final args = originalAudioVolume > 0.01
        ? <String>[
            '-y',
            '-i',
            videoPath,
            '-i',
            dubbedAudioPath,
            '-filter_complex',
            '[0:a]volume=$bgVol[orig];[1:a]volume=1.0[dub];[orig][dub]amix=inputs=2:duration=longest[aout]',
            '-map',
            '0:v:0',
            '-map',
            '[aout]',
            '-c:v',
            'copy',
            '-c:a',
            'aac',
            '-b:a',
            '192k',
            '-shortest',
            outputVideoPath,
          ]
        : <String>[
            '-y',
            '-i',
            videoPath,
            '-i',
            dubbedAudioPath,
            '-map',
            '0:v:0',
            '-map',
            '1:a:0',
            '-c:v',
            'copy',
            '-c:a',
            'aac',
            '-b:a',
            '192k',
            '-shortest',
            outputVideoPath,
          ];

    final res = await Process.run(ffmpeg, args);
    if (res.exitCode != 0 || !await File(outputVideoPath).exists()) {
      throw DubbingNetworkFailure('FFmpeg muxing failed: ${res.stderr}');
    }
    return outputVideoPath;
  }
}
