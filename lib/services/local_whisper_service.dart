import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:crypto/crypto.dart' as crypto;
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:whisper_ggml/whisper_ggml.dart';
import '../models/translation_model.dart';

/// On-device keyless Speech-to-Text powered by whisper.cpp (`whisper_ggml`).
/// Uses `ggml-base.bin` + FFmpeg speech-isolation + anti-repetition loop guard.
class LocalWhisperService {
  final WhisperController _controller = WhisperController();
  static const WhisperModel _model = WhisperModel.tiny;

  static final RegExp _noiseMarkerRegex = RegExp(
    r'^[\[\(]\s*(?:BLANK_AUDIO|SILENCE|MUSIC|APPLAUSE|LAUGHTER|NOISE|INAUDIBLE|SOUND)\s*[\]\)]$',
    caseSensitive: false,
  );

  static final RegExp _hallucinationRegex = RegExp(
    r'^(?:thank you for watching|thanks for watching|subtitles by|amara\.org|please subscribe|subscribe to)',
    caseSensitive: false,
  );

  /// Ensures `ggml-tiny.bin` (~74 MB multilingual) is downloaded locally once,
  /// using multi-mirror fallback, HTTP Range resume, 15s stall watchdog, and live MB/% progress.
  Future<String> ensureModelReady({
    void Function(double progress, String message)? onProgress,
  }) async {
    final modelPath = await _controller.getPath(_model);
    final target = File(modelPath);
    if (target.existsSync() && target.lengthSync() == _model.sizeBytes) {
      return modelPath;
    }

    await target.parent.create(recursive: true);
    final partial = File('$modelPath.download');
    final mirrors = <Uri>[
      _model.modelUri,
      Uri.parse('https://hf-mirror.com/ggerganov/whisper.cpp/resolve/main/ggml-${_model.modelName}.bin'),
    ];

    Object? lastErr;
    for (int attempt = 0; attempt < 6; attempt++) {
      final uri = mirrors[attempt % mirrors.length];
      final existingBytes = partial.existsSync() ? partial.lengthSync() : 0;
      if (existingBytes > _model.sizeBytes) {
        await partial.delete();
      }
      final resumeFrom = partial.existsSync() ? partial.lengthSync() : 0;
      final totalMb = (_model.sizeBytes / (1024 * 1024)).toStringAsFixed(1);

      final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
      try {
        final req = await client.getUrl(uri);
        if (resumeFrom > 0 && resumeFrom < _model.sizeBytes) {
          req.headers.set('Range', 'bytes=$resumeFrom-');
        }
        final resp = await req.close().timeout(const Duration(seconds: 20));
        if (resp.statusCode != HttpStatus.ok && resp.statusCode != HttpStatus.partialContent) {
          await resp.drain<void>();
          throw HttpException('HTTP ${resp.statusCode} from ${uri.host}');
        }

        final isResume = resp.statusCode == HttpStatus.partialContent && resumeFrom > 0;
        if (!isResume && partial.existsSync()) {
          await partial.delete();
        }
        int received = isResume ? resumeFrom : 0;
        final sink = partial.openWrite(mode: isResume ? FileMode.append : FileMode.write);
        var lastUiUpdate = DateTime.fromMillisecondsSinceEpoch(0);

        try {
          await for (final chunk in resp.timeout(const Duration(seconds: 15))) {
            sink.add(chunk);
            received += chunk.length;
            final now = DateTime.now();
            if (now.difference(lastUiUpdate).inMilliseconds >= 250 || received >= _model.sizeBytes) {
              lastUiUpdate = now;
              final pct = (received / _model.sizeBytes).clamp(0.0, 1.0);
              final curMb = (received / (1024 * 1024)).toStringAsFixed(1);
              onProgress?.call(
                (0.05 + pct * 0.85).clamp(0.05, 0.90),
                'Downloading Whisper AI ($curMb / $totalMb MB • ${(pct * 100).round()}%)...',
              );
            }
          }
          await sink.flush();
          await sink.close();
        } catch (e) {
          await sink.close().catchError((_) {});
          rethrow;
        }

        if (partial.existsSync() && partial.lengthSync() == _model.sizeBytes) {
          onProgress?.call(0.92, 'Verifying Whisper AI model...');
          final digest = await crypto.sha256.bind(partial.openRead()).first;
          if (digest.toString() == _model.sha256) {
            if (target.existsSync()) await target.delete();
            await partial.rename(target.path);
            return modelPath;
          }
          // Corrupted download — delete and retry from scratch.
          await partial.delete();
          throw Exception('Model SHA-256 mismatch, retrying...');
        }
        throw Exception('Incomplete download (${partial.existsSync() ? partial.lengthSync() : 0}/${_model.sizeBytes} bytes)');
      } catch (e) {
        lastErr = e;
        onProgress?.call(0.08, 'Network slow, switching mirror & resuming (${attempt + 1}/6)...');
        await Future<void>.delayed(const Duration(seconds: 1));
      } finally {
        client.close(force: true);
      }
    }
    throw Exception('Failed to download Whisper AI model: $lastErr');
  }

  /// Transcribes 16kHz audio chunks locally on-device with timestamps.
  Future<List<TimedSegment>> transcribeAudioChunks({
    required List<({String path, double offsetSec})> chunks,
    required String sourceLanguage,
    void Function(double progress, String message)? onProgress,
  }) async {
    await ensureModelReady(onProgress: onProgress);

    final segments = <TimedSegment>[];
    final lang = (sourceLanguage.isEmpty || sourceLanguage == 'auto')
        ? 'auto'
        : sourceLanguage;
    final threads = Platform.numberOfProcessors.clamp(4, 8);
    final modelPath = await _controller.getPath(_model);
    final whisper = Whisper(model: _model);

    try {
      for (int i = 0; i < chunks.length; i++) {
        final chunk = chunks[i];
        final baseProgress = i / chunks.length;
        onProgress?.call(
          baseProgress.clamp(0.1, 0.95),
          'Whisper AI: scanning speech regions (${i + 1}/${chunks.length})...',
        );

        final wavPath = await _ensureSpeechClean16kWav(chunk.path);
        try {
          final speechSlices = await _detectSpeechSlices(wavPath);
          final workSlices = speechSlices.isNotEmpty
              ? speechSlices
              : [(start: 0.0, end: -1.0)];

          for (int sIdx = 0; sIdx < workSlices.length; sIdx++) {
            final slice = workSlices[sIdx];
            final isFullChunk = slice.end < 0;
            final slicePath = isFullChunk
                ? wavPath
                : await _extractWavSlice(wavPath, slice.start, slice.end, sIdx);

            try {
              final transcription = await whisper.transcribe(
                transcribeRequest: TranscribeRequest(
                  audio: slicePath,
                  language: lang,
                  threads: threads,
                  isTranslate: false,
                  isNoTimestamps: false,
                  isRealtime: true,
                  noFallback: true,
                  noContext: true,
                  maxContext: 0,
                  suppressNonSpeechTokens: true,
                  keepModelLoaded: true,
                ),
                modelPath: modelPath,
                onProgress: (percent) {
                  final sliceFrac = (sIdx + (percent / 100.0)) / workSlices.length;
                  final p = (i + sliceFrac) / chunks.length;
                  onProgress?.call(
                    p.clamp(0.1, 0.98),
                    'Whisper Tiny AI (${(p * 100).round()}%)...',
                  );
                },
              );

              final sliceOffset = chunk.offsetSec + (isFullChunk ? 0.0 : slice.start);
              final rawSegs = transcription.segments ?? const <WhisperTranscribeSegment>[];

              if (rawSegs.isNotEmpty) {
                for (final seg in rawSegs) {
                  final cleaned = _cleanWhisperText(seg.text);
                  if (cleaned.isEmpty ||
                      _noiseMarkerRegex.hasMatch(cleaned) ||
                      _hallucinationRegex.hasMatch(cleaned)) {
                    continue;
                  }
                  final start = sliceOffset + (seg.fromTs.inMilliseconds / 1000.0);
                  final end = sliceOffset + (seg.toTs.inMilliseconds / 1000.0);
                  if (end <= start) continue;

                  // Skip duplicate overlap from previous chunk or Whisper hallucination loop.
                  if (segments.isNotEmpty) {
                    if (start < segments.last.end - 0.35) continue;
                    if (_isRepetitiveSegment(cleaned, segments.last.text)) continue;
                  }

                  segments.add(TimedSegment(
                    index: segments.length,
                    start: start,
                    end: end,
                    text: cleaned,
                    translatedText: cleaned,
                  ));
                }
              } else {
                final fallbackText = _cleanWhisperText(transcription.text);
                if (fallbackText.isNotEmpty &&
                    !_noiseMarkerRegex.hasMatch(fallbackText) &&
                    !_hallucinationRegex.hasMatch(fallbackText)) {
                  segments.add(TimedSegment(
                    index: segments.length,
                    start: sliceOffset,
                    end: sliceOffset + (isFullChunk ? 10.0 : (slice.end - slice.start)),
                    text: fallbackText,
                    translatedText: fallbackText,
                  ));
                }
              }
            } finally {
              if (!isFullChunk) {
                final f = File(slicePath);
                if (f.existsSync()) await f.delete().catchError((_) => f);
              }
            }
          }
        } finally {
          if (wavPath != chunk.path) {
            final wavFile = File(wavPath);
            if (wavFile.existsSync()) {
              await wavFile.delete().catchError((_) => wavFile);
            }
          }
        }
      }
    } finally {
      await _controller.releaseModel().catchError((_) {});
    }

    onProgress?.call(1.0, 'Whisper Tiny transcribed ${segments.length} clean segments.');
    return segments;
  }

  /// Collapses Whisper word/phrase repetition loops inside a single segment.
  static String _cleanWhisperText(String raw) {
    var text = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty) return '';
    // Collapse immediate repeated words (e.g. "no no no no" -> "no")
    text = text.replaceAllMapped(
      RegExp(r'\b(\S+)(?:\s+\1){2,}\b', caseSensitive: false),
      (m) => m.group(1)!,
    );
    return text.trim();
  }

  static bool _isRepetitiveSegment(String current, String previous) {
    final a = current.toLowerCase().trim();
    final b = previous.toLowerCase().trim();
    if (a == b) return true;
    final wordsA = a.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toSet();
    final wordsB = b.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toSet();
    if (wordsA.length <= 3 && wordsB.length <= 3 && wordsA.intersection(wordsB).length == wordsA.length) {
      return true;
    }
    return false;
  }

  Future<String> _ensureSpeechClean16kWav(String inputPath) async {
    final wavPath = '$inputPath.speech16k.wav';
    // Strip BGM bass (<120Hz) and high hiss (>3.6kHz) + normalize voice so Whisper hears dialogue clearly.
    final session = await FFmpegKit.execute(
      '-y -i "$inputPath" -vn -af "highpass=f=120,lowpass=f=3600,dynaudnorm=f=150:g=15" -ac 1 -ar 16000 -c:a pcm_s16le "$wavPath"',
    );
    final rc = await session.getReturnCode();
    if (!ReturnCode.isSuccess(rc) || !File(wavPath).existsSync()) {
      throw Exception('Failed to prepare 16kHz speech WAV for Whisper AI.');
    }
    return wavPath;
  }

  /// Uses fast FFmpeg silencedetect to isolate spoken intervals and skip silent/BGM-only sections.
  Future<List<({double start, double end})>> _detectSpeechSlices(String wavPath) async {
    final wavSize = File(wavPath).lengthSync();
    // 16kHz 16-bit mono WAV = 32000 bytes/sec (+ 44B header)
    final totalDur = math.max(0.0, (wavSize - 44) / 32000.0);
    if (totalDur < 25.0) return const [];

    final session = await FFmpegKit.execute(
      '-i "$wavPath" -af "silencedetect=noise=-34dB:d=0.75" -f null -',
    );
    final logs = await session.getAllLogsAsString() ?? '';
    final startRe = RegExp(r'silence_start:\s*([0-9.]+)');
    final endRe = RegExp(r'silence_end:\s*([0-9.]+)');

    final silStarts = startRe.allMatches(logs).map((m) => double.tryParse(m.group(1)!) ?? 0.0).toList();
    final silEnds = endRe.allMatches(logs).map((m) => double.tryParse(m.group(1)!) ?? 0.0).toList();
    if (silStarts.isEmpty) return const [];

    final rawSlices = <({double start, double end})>[];
    double cursor = 0.0;
    for (int i = 0; i < silStarts.length; i++) {
      final sStart = silStarts[i];
      if (sStart - cursor >= 0.35) {
        rawSlices.add((
          start: math.max(0.0, cursor - 0.15),
          end: math.min(totalDur, sStart + 0.15),
        ));
      }
      cursor = i < silEnds.length ? silEnds[i] : sStart + 0.75;
    }
    if (totalDur - cursor >= 0.35) {
      rawSlices.add((
        start: math.max(0.0, cursor - 0.15),
        end: totalDur,
      ));
    }
    if (rawSlices.isEmpty) return const [];

    // Merge intervals separated by < 1.2s so Whisper keeps natural sentence flow.
    final merged = <({double start, double end})>[rawSlices.first];
    for (int i = 1; i < rawSlices.length; i++) {
      final cur = rawSlices[i];
      final prev = merged.last;
      if (cur.start - prev.end <= 1.2) {
        merged[merged.length - 1] = (start: prev.start, end: math.max(prev.end, cur.end));
      } else {
        merged.add(cur);
      }
    }

    final speechDur = merged.fold<double>(0.0, (acc, s) => acc + (s.end - s.start));
    // Only slice if it skips at least 18% of the audio; otherwise full chunk is faster.
    if (speechDur >= totalDur * 0.82 || merged.length <= 1) {
      return const [];
    }
    return merged;
  }

  Future<String> _extractWavSlice(String wavPath, double start, double end, int idx) async {
    final slicePath = '$wavPath.slice_$idx.wav';
    final dur = math.max(0.4, end - start);
    final session = await FFmpegKit.execute(
      '-y -ss ${start.toStringAsFixed(2)} -t ${dur.toStringAsFixed(2)} -i "$wavPath" -c copy "$slicePath"',
    );
    final rc = await session.getReturnCode();
    if (!ReturnCode.isSuccess(rc) || !File(slicePath).existsSync()) {
      return wavPath;
    }
    return slicePath;
  }
}
