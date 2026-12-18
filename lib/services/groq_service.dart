import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../models/translation_model.dart';

class GroqService {
  static const _endpoint = 'https://api.groq.com/openai/v1/audio/transcriptions';

  static final RegExp _hallucinationRe = RegExp(
    r'(subtitles by|amara\.org|thank you for watching|please subscribe|ប្រែសម្រួលដោយ|អរគុណសម្រាប់ការទស្សនា)',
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
      if (s.text.trim().isEmpty || _hallucinationRe.hasMatch(s.text)) continue;
      if (cleaned.isNotEmpty && (s.start - cleaned.last.end) < -0.35 && s.text.trim() == cleaned.last.text.trim()) {
        continue;
      }
      final clampedStart = cleaned.isNotEmpty && s.start < cleaned.last.end
          ? cleaned.last.end + 0.02
          : s.start;
      final clampedEnd = s.end <= clampedStart ? clampedStart + 0.4 : s.end;
      cleaned.add(TimedSegment(
        index: cleaned.length,
        start: clampedStart,
        end: clampedEnd,
        text: s.text.trim(),
        translatedText: '',
        gender: 'F',
      ));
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
            if (rawSegs.isEmpty) {
              final fullText = (data['text'] as String? ?? '').trim();
              if (fullText.isEmpty) return const [];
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
            return rawSegs.asMap().entries.map((e) {
              final m = e.value as Map<String, dynamic>;
              final start = ((m['start'] as num?)?.toDouble() ?? 0.0) + offsetSec;
              final end = ((m['end'] as num?)?.toDouble() ?? (start + 1.5)) + offsetSec;
              return TimedSegment(
                index: e.key,
                start: start,
                end: end,
                text: (m['text'] as String? ?? '').trim(),
                translatedText: '',
              );
            }).toList();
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
