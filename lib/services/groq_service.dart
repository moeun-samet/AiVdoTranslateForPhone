import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/translation_model.dart';

class GroqService {
  static const _endpoint = 'https://api.groq.com/openai/v1/audio/transcriptions';

  static final RegExp _hallucinationRe = RegExp(
    r'(subtitles by|amara\.org|thank you for watching|please subscribe|\[music\]|\(music\)|♪|♫|字幕|优优独播|剧场|订阅|ប្រែសម្រួលដោយ|អរគុណសម្រាប់ការទស្សនា)',
    caseSensitive: false,
  );

  Future<List<TimedSegment>> transcribeAudioChunks({
    required List<({String path, double offsetSec})> chunks,
    required List<String> apiKeys,
    String sourceLanguage = 'auto',
    void Function(double progress, String status)? onProgress,
  }) async {
    final keys = apiKeys.map((k) => k.trim()).where((k) => k.isNotEmpty).toList();
    if (keys.isEmpty) {
      throw Exception('Groq API Key is missing. Add one in Settings.');
    }

    final allSegments = <TimedSegment>[];
    int keyIdx = 0;

    for (int c = 0; c < chunks.length; c++) {
      final chunk = chunks[c];
      onProgress?.call(
        (c / chunks.length).clamp(0.0, 0.99),
        'Transcribing chunk ${c + 1}/${chunks.length} via Groq Whisper...',
      );

      final segs = await _transcribeSingleChunk(
        audioPath: chunk.path,
        offsetSec: chunk.offsetSec,
        apiKey: keys[keyIdx % keys.length],
        sourceLanguage: sourceLanguage,
      );
      keyIdx++;
      allSegments.addAll(segs);
    }

    // Deduplicate overlap boundaries & re-index
    final cleaned = <TimedSegment>[];
    for (final s in allSegments) {
      if (s.text.trim().isEmpty || _hallucinationRe.hasMatch(s.text)) {
        debugPrint('[STT][DROP:DEDUP_HALLUCINATION] ${s.start.toStringAsFixed(2)}..${s.end.toStringAsFixed(2)} text="${s.text}"');
        continue;
      }
      if (cleaned.isNotEmpty && (s.start - cleaned.last.end) < -0.35 && s.text.trim() == cleaned.last.text.trim()) {
        debugPrint('[STT][DROP:DUPLICATE] ${s.start.toStringAsFixed(2)}..${s.end.toStringAsFixed(2)} text="${s.text}"');
        continue;
      }
      final clampedStart = cleaned.isNotEmpty && s.start < cleaned.last.end
          ? cleaned.last.end + 0.02
          : s.start;
      final clampedEnd = s.end <= clampedStart ? clampedStart + 0.4 : s.end;
      final seg = TimedSegment(
        index: cleaned.length,
        start: clampedStart,
        end: clampedEnd,
        text: s.text.trim(),
        translatedText: '',
        gender: 'F',
      );
      final startMs = (seg.start * 1000).round();
      final endMs = (seg.end * 1000).round();
      debugPrint(
        '[STT] [${seg.index}] | start_ms=$startMs | end_ms=$endMs | '
        'speaker=${seg.speaker} | raw="${seg.text}"',
      );
      cleaned.add(seg);
    }

    onProgress?.call(1.0, 'Transcription complete (${cleaned.length} segments).');
    return cleaned;
  }

  Future<List<TimedSegment>> _transcribeSingleChunk({
    required String audioPath,
    required double offsetSec,
    required String apiKey,
    required String sourceLanguage,
  }) async {
    final file = File(audioPath);
    if (!await file.exists()) {
      throw Exception('Audio chunk not found: $audioPath');
    }

    const models = ['whisper-large-v3-turbo', 'whisper-large-v3'];
    String lastErr = 'Unknown Groq error';

    for (final model in models) {
      for (int attempt = 0; attempt < 2; attempt++) {
        try {
          final req = http.MultipartRequest('POST', Uri.parse(_endpoint));
          req.headers['Authorization'] = 'Bearer $apiKey';
          req.fields['model'] = model;
          req.fields['response_format'] = 'verbose_json';
          req.fields['temperature'] = '0.0';
          req.fields['timestamp_granularities[]'] = 'segment';
          // Also request exact word-level timestamps so start/end snap to the actor's real first/last spoken word
          req.files.add(http.MultipartFile.fromString('timestamp_granularities[]', 'word'));

          final langCode = _normalizeLangCode(sourceLanguage);
          if (langCode != null) {
            req.fields['language'] = langCode;
          }

          req.files.add(await http.MultipartFile.fromPath('file', audioPath));

          final streamed = await req.send().timeout(const Duration(seconds: 60));
          final respBody = await streamed.stream.bytesToString();

          if (streamed.statusCode == 200) {
            final data = jsonDecode(respBody) as Map<String, dynamic>;
            final rawSegs = (data['segments'] as List<dynamic>?) ?? const [];
            final rawWords = (data['words'] as List<dynamic>?) ?? const [];
            if (rawSegs.isEmpty) {
              if (rawWords.isNotEmpty) {
                return _groupWordsIntoSegments(rawWords, offsetSec);
              }
              final fullText = (data['text'] as String? ?? '').trim();
              if (fullText.isEmpty || _hallucinationRe.hasMatch(fullText)) return const [];
              return [
                TimedSegment(
                  index: 0,
                  start: offsetSec,
                  end: offsetSec + 4.0,
                  text: fullText,
                  translatedText: '',
                ),
              ];
            }

            final out = <TimedSegment>[];
            for (final raw in rawSegs) {
              final m = raw as Map<String, dynamic>;
              final text = (m['text'] as String? ?? '').trim();
              var start = ((m['start'] as num?)?.toDouble() ?? 0.0) + offsetSec;
              var end = ((m['end'] as num?)?.toDouble() ?? (start + 1.5)) + offsetSec;
              if (text.isEmpty || _hallucinationRe.hasMatch(text)) {
                debugPrint('[STT][DROP:EMPTY_OR_HALLUCINATION] start_ms=${(start * 1000).round()} end_ms=${(end * 1000).round()} text="$text"');
                continue;
              }

              // Filter out only clear non-speech/phantom hallucinations without dropping real quiet dialogue
              final noSpeechProb = (m['no_speech_prob'] as num?)?.toDouble() ?? 0.0;
              final avgLogProb = (m['avg_logprob'] as num?)?.toDouble() ?? 0.0;
              final compressionRatio = (m['compression_ratio'] as num?)?.toDouble() ?? 1.0;
              if (noSpeechProb >= 0.92) {
                debugPrint('[STT][DROP:NO_SPEECH] start_ms=${(start * 1000).round()} end_ms=${(end * 1000).round()} noSpeech=${noSpeechProb.toStringAsFixed(2)} text="$text"');
                continue;
              }
              if (avgLogProb < -1.50 && noSpeechProb >= 0.65) {
                debugPrint('[STT][DROP:LOW_PROB] start_ms=${(start * 1000).round()} end_ms=${(end * 1000).round()} logProb=${avgLogProb.toStringAsFixed(2)} noSpeech=${noSpeechProb.toStringAsFixed(2)} text="$text"');
                continue;
              }
              if (compressionRatio > 3.2) {
                debugPrint('[STT][DROP:COMPRESSION] start_ms=${(start * 1000).round()} end_ms=${(end * 1000).round()} comp=${compressionRatio.toStringAsFixed(2)} text="$text"');
                continue;
              }

              // Snap segment start/end to exact spoken word boundaries so voice NEVER plays
              // during leading silence/music before the character opens their mouth.
              if (rawWords.isNotEmpty) {
                double? firstW;
                double? lastW;
                for (final rw in rawWords) {
                  final wm = rw as Map<String, dynamic>;
                  final ws = ((wm['start'] as num?)?.toDouble() ?? 0.0) + offsetSec;
                  final we = ((wm['end'] as num?)?.toDouble() ?? ws) + offsetSec;
                  if (ws >= start - 0.15 && ws <= end + 0.15) {
                    firstW ??= ws;
                    lastW = we;
                  }
                }
                if (firstW != null && lastW != null && lastW > firstW) {
                  start = firstW;
                  end = lastW;
                }
              }

              if (end <= start) end = start + 0.35;
              out.add(TimedSegment(
                index: out.length,
                start: start,
                end: end,
                text: text,
                translatedText: '',
              ));
            }
            return out;
          }

          lastErr = 'HTTP ${streamed.statusCode}: $respBody';
          if (streamed.statusCode == 429) {
            await Future.delayed(Duration(milliseconds: 900 * (attempt + 1)));
            continue;
          }
          break;
        } catch (e) {
          lastErr = e.toString();
          await Future.delayed(const Duration(milliseconds: 500));
        }
      }
    }

    throw Exception('Groq Whisper failed: $lastErr');
  }

  List<TimedSegment> _groupWordsIntoSegments(List<dynamic> rawWords, double offsetSec) {
    final segs = <TimedSegment>[];
    final buf = StringBuffer();
    double? segStart;
    double segEnd = offsetSec;

    for (final rw in rawWords) {
      final wm = rw as Map<String, dynamic>;
      final w = (wm['word'] as String? ?? '').trim();
      if (w.isEmpty) continue;
      final ws = ((wm['start'] as num?)?.toDouble() ?? 0.0) + offsetSec;
      final we = ((wm['end'] as num?)?.toDouble() ?? ws) + offsetSec;

      if (segStart != null && (ws - segEnd) >= 0.45 && buf.isNotEmpty) {
        final t = buf.toString().trim();
        if (t.isNotEmpty && !_hallucinationRe.hasMatch(t)) {
          segs.add(TimedSegment(index: segs.length, start: segStart, end: segEnd, text: t, translatedText: ''));
        }
        buf.clear();
        segStart = null;
      }
      segStart ??= ws;
      if (buf.isNotEmpty) buf.write(' ');
      buf.write(w);
      segEnd = we;
    }
    if (segStart != null && buf.isNotEmpty) {
      final t = buf.toString().trim();
      if (t.isNotEmpty && !_hallucinationRe.hasMatch(t)) {
        segs.add(TimedSegment(index: segs.length, start: segStart, end: segEnd, text: t, translatedText: ''));
      }
    }
    return segs;
  }

  String? _normalizeLangCode(String code) {
    final c = code.trim().toLowerCase();
    if (c.isEmpty || c == 'auto' || c == 'auto detect') return null;
    if (c.length == 2) return c;
    const map = {
      'english': 'en',
      'khmer': 'km',
      'chinese': 'zh',
      'japanese': 'ja',
      'korean': 'ko',
      'thai': 'th',
      'vietnamese': 'vi',
      'french': 'fr',
      'spanish': 'es',
    };
    return map[c];
  }
}
