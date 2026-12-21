import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../config/app_config.dart';
import '../models/translation_model.dart';
import 'error_log_service.dart';
import 'voice_mapper.dart';

class GeminiTranslationResult {
  final String originalText;
  final String translatedText;
  final List<TimedSegment> segments;
  final String attributionSource;

  const GeminiTranslationResult({
    required this.originalText,
    required this.translatedText,
    required this.segments,
    this.attributionSource = '',
  });

  List<String> get subtitleLines =>
      segments.map((s) => '${_fmt(s.start)} -> ${s.translatedText}').toList();

  static String _fmt(double sec) {
    final total = sec.round().clamp(0, 359999);
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
}

class GeminiService {
  static final Set<String> _deadModels = {};
  static final Map<String, DateTime> _cooldowns = {};
  static final Map<String, ({List<String> models, DateTime fetchedAt})> _discoveredCache = {};
  static const Duration _discoverCacheTtl = Duration(hours: 6);

  static const List<String> _excludedModelTokens = [
    'embedding',
    'imagen',
    'veo',
    'tts',
    'aqa',
    'bisect',
    'learnlm',
    'robotics',
    'whisper',
    'medlm',
  ];

  /// Ranks all discovered models into the requested pool:
  /// - `isMultimodal = true` (Audio+Vision ON): smart Gemini Flash/Pro first, excludes Gemma.
  /// - `isMultimodal = false` (Audio+Vision OFF / text-only): highest-quota lite/Gemma first.
  static List<String> rankModelsForPool(
    Iterable<String> discoveredNames, {
    required bool isMultimodal,
  }) {
    final cleaned = <String>{};
    for (final raw in discoveredNames) {
      final name = raw.replaceFirst(RegExp(r'^models/'), '').trim();
      if (name.isEmpty) continue;
      final lower = name.toLowerCase();
      if (_excludedModelTokens.any(lower.contains)) continue;
      if (lower.contains('-live')) continue; // Handled by geminiLiveModels WebSocket pool
      if (isMultimodal && lower.startsWith('gemma')) continue; // Gemma does not accept MP3 inline audio
      cleaned.add(name);
    }

    final baseOrder = isMultimodal ? AppConfig.geminiMultimodalModels : AppConfig.geminiHighQuotaModels;
    final ranked = <String>[];

    // If discovery returned nothing, fall back strictly to static AppConfig pool
    if (cleaned.isEmpty) {
      return List<String>.from(baseOrder);
    }

    // 1. Keep preferred pool ordering for models that actually exist on this key
    for (final pref in baseOrder) {
      if (cleaned.remove(pref)) {
        ranked.add(pref);
      }
    }

    // 2. Append any newly discovered models on this key (preferring flash/lite before pro)
    final extras = cleaned.toList()
      ..sort((a, b) {
        int score(String m) {
          final l = m.toLowerCase();
          if (!isMultimodal && (l.contains('lite') || l.startsWith('gemma-3-27b'))) return 0;
          if (l.contains('flash') && !l.contains('lite')) return 1;
          if (l.contains('lite')) return 2;
          if (l.contains('pro')) return 3;
          return 4;
        }
        final cmp = score(a).compareTo(score(b));
        return cmp != 0 ? cmp : b.compareTo(a); // Newer versions first
      });
    ranked.addAll(extras);
    return ranked;
  }

  /// Auto-discovers all `generateContent` models enabled on the user's Gemini key(s).
  /// Cached for 6h with a 4s timeout so it adds zero latency to normal translation runs.
  static Future<List<String>> _getPoolModels(
    List<String> keys, {
    required bool isMultimodal,
  }) async {
    final fallback = isMultimodal ? AppConfig.geminiMultimodalModels : AppConfig.geminiHighQuotaModels;
    if (keys.isEmpty) return fallback;

    final cacheKey = keys.first;
    final now = DateTime.now();
    final cached = _discoveredCache[cacheKey];
    if (cached != null && now.difference(cached.fetchedAt) < _discoverCacheTtl) {
      return rankModelsForPool(cached.models, isMultimodal: isMultimodal);
    }

    try {
      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models?key=$cacheKey',
      );
      final resp = await http.get(uri).timeout(const Duration(seconds: 4));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final rawList = (data['models'] as List<dynamic>?) ?? const [];
        final available = <String>[];
        for (final item in rawList) {
          if (item is! Map<String, dynamic>) continue;
          final methods = (item['supportedGenerationMethods'] as List<dynamic>?)
                  ?.map((e) => e.toString())
                  .toList() ??
              const [];
          if (!methods.contains('generateContent')) continue;
          final name = (item['name'] as String? ?? '').trim();
          if (name.isNotEmpty) available.add(name);
        }
        if (available.isNotEmpty) {
          _discoveredCache[cacheKey] = (models: available, fetchedAt: now);
          final ranked = rankModelsForPool(available, isMultimodal: isMultimodal);
          debugPrint('[GeminiPool] discovered=${available.length} multimodal=$isMultimodal top=${ranked.take(5).join(", ")}');
          return ranked;
        }
      }
    } catch (e) {
      debugPrint('[GeminiPool] discover fallback to AppConfig: $e');
    }
    return fallback;
  }

  static final RegExp _thaiOrLaoPattern = RegExp(r'[\u0e00-\u0eff]');

  static const Map<String, String> _thaiToKhmerMap = {
    '\u0e01': 'ក', '\u0e02': 'ខ', '\u0e03': 'ខ', '\u0e04': 'គ', '\u0e05': 'គ',
    '\u0e06': 'ឃ', '\u0e07': 'ង', '\u0e08': 'ច', '\u0e09': 'ឆ', '\u0e0a': 'ជ',
    '\u0e0b': 'ឈ', '\u0e0c': 'ឈ', '\u0e0d': 'ញ', '\u0e0e': 'ដ', '\u0e0f': 'ឋ',
    '\u0e10': 'ឋ', '\u0e11': 'ឌ', '\u0e12': 'ឍ', '\u0e13': 'ណ', '\u0e14': 'ដ',
    '\u0e15': 'ត', '\u0e16': 'ថ', '\u0e17': 'ទ', '\u0e18': 'ធ', '\u0e19': 'ន',
    '\u0e1a': 'ប', '\u0e1b': 'ប', '\u0e1c': 'ផ', '\u0e1d': 'ហ្វ', '\u0e1e': 'ព',
    '\u0e1f': 'ហ្វ', '\u0e20': 'ភ', '\u0e21': 'ម', '\u0e22': 'យ', '\u0e23': 'រ',
    '\u0e24': 'ឫ', '\u0e25': 'ល', '\u0e26': 'ឭ', '\u0e27': 'វ', '\u0e28': 'ស',
    '\u0e29': 'ស', '\u0e2a': 'ស', '\u0e2b': 'ហ', '\u0e2c': 'ឡ', '\u0e2d': 'អ',
    '\u0e2e': 'ហ', '\u0e2f': '។',
    '\u0e30': 'ះ', '\u0e31': '័', '\u0e32': 'ា', '\u0e33': 'ាំ', '\u0e34': 'ិ',
    '\u0e35': 'ី', '\u0e36': 'ឹ', '\u0e37': 'ឺ', '\u0e38': 'ុ', '\u0e39': 'ូ',
    '\u0e3a': '្', '\u0e40': 'េ', '\u0e41': 'ែ', '\u0e42': 'ោ', '\u0e43': 'ៃ',
    '\u0e44': 'ៃ', '\u0e45': 'ៅ', '\u0e46': 'ៗ', '\u0e47': '៏', '\u0e48': '',
    '\u0e49': '', '\u0e4a': '', '\u0e4b': '', '\u0e4c': '៍', '\u0e4d': 'ំ',
    '\u0ebb': 'ៀ',
  };

  /// Keyless Google Translate (GTX) batch translator used when Sync Voice runs without API keys.
  Future<GeminiTranslationResult> translateSegmentsWithGtx({
    required List<TimedSegment> segments,
    required String targetLanguageCode,
    void Function(double progress, String status)? onProgress,
  }) async {
    if (segments.isEmpty) {
      return const GeminiTranslationResult(originalText: '', translatedText: '', segments: []);
    }
    final tl = _toGtxLangCode(targetLanguageCode);
    final isKhmer = tl == 'km';
    final out = List<TimedSegment>.from(segments);

    // Batch up to 15 segments per GTX HTTP request (60 segments in 1 parallel round-trip -> ~10x faster)
    const linesPerReq = 15;
    final batches = <({int start, int end})>[];
    for (int b = 0; b < segments.length; b += linesPerReq) {
      batches.add((start: b, end: (b + linesPerReq).clamp(0, segments.length)));
    }

    int done = 0;
    const parallelBatches = 4;
    for (int p = 0; p < batches.length; p += parallelBatches) {
      final slice = batches.sublist(p, (p + parallelBatches).clamp(0, batches.length));
      await Future.wait(slice.map((range) async {
        final sub = segments.sublist(range.start, range.end);
        final joined = sub.map((s) => s.text.replaceAll('\n', ' ').trim()).join('\n');
        final translatedBlock = await gtxTranslateSingle(joined, targetLangCode: tl);
        final lines = translatedBlock.split('\n');

        if (lines.length == sub.length) {
          for (int k = 0; k < sub.length; k++) {
            final seg = sub[k];
            final cleaned = sanitizeText(lines[k], pureKhmer: isKhmer);
            final finalTxt = cleaned.isNotEmpty ? cleaned : seg.text;
            final inferredGender = seg.gender.isNotEmpty
                ? seg.gender
                : _inferCharacterGender(seg.text, finalTxt);
            out[range.start + k] = seg.copyWith(translatedText: finalTxt, gender: inferredGender);
          }
          done += sub.length;
          onProgress?.call(done / segments.length, 'Keyless GTX translating $done/${segments.length}...');
        } else {
          // Fallback to parallel per-line if GTX merged/split newlines
          await Future.wait([
            for (int k = 0; k < sub.length; k++)
              () async {
                final seg = sub[k];
                final single = await gtxTranslateSingle(seg.text, targetLangCode: tl);
                final cleaned = sanitizeText(single, pureKhmer: isKhmer);
                final finalTxt = cleaned.isNotEmpty ? cleaned : seg.text;
                final inferredGender = seg.gender.isNotEmpty
                    ? seg.gender
                    : _inferCharacterGender(seg.text, finalTxt);
                out[range.start + k] = seg.copyWith(translatedText: finalTxt, gender: inferredGender);
                done++;
                onProgress?.call(done / segments.length, 'Keyless GTX translating $done/${segments.length}...');
              }(),
          ]);
        }
      }));
    }

    onProgress?.call(1.0, 'Keyless translation complete (${out.length} segments).');
    return GeminiTranslationResult(
      originalText: out.map((s) => s.text).join('\n'),
      translatedText: out.map((s) => s.translatedText).join('\n'),
      segments: out,
    );
  }

  static Future<String> gtxTranslateSingle(String text, {String targetLangCode = 'km'}) async {
    final q = text.trim();
    if (q.isEmpty) return '';
    try {
      final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {
        'client': 'gtx',
        'sl': 'auto',
        'tl': targetLangCode,
        'dt': 't',
        'q': q,
      });
      final resp = await http.get(uri).timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body) as List<dynamic>;
        final parts = decoded.isNotEmpty ? decoded[0] as List<dynamic>? : null;
        if (parts != null) {
          final sb = StringBuffer();
          for (final p in parts) {
            if (p is List && p.isNotEmpty && p[0] != null) {
              sb.write(p[0].toString());
            }
          }
          return sb.toString().trim();
        }
      }
    } catch (_) {}
    return q;
  }

  static String _toGtxLangCode(String codeOrName) {
    final c = codeOrName.trim().toLowerCase();
    if (c.length == 2) return c;
    const map = {
      'khmer': 'km',
      'english': 'en',
      'chinese': 'zh-CN',
      'japanese': 'ja',
      'korean': 'ko',
      'thai': 'th',
      'vietnamese': 'vi',
      'french': 'fr',
      'spanish': 'es',
    };
    return map[c] ?? 'km';
  }

  /// Parses standard .srt subtitle content into TimedSegments.
  static List<TimedSegment> parseSrt(String srtContent) {
    final blocks = srtContent.replaceAll('\r\n', '\n').trim().split(RegExp(r'\n\s*\n'));
    final segments = <TimedSegment>[];
    final timeRe = RegExp(r'(\d{2}):(\d{2}):(\d{2})[,.](\d{3})\s*-->\s*(\d{2}):(\d{2}):(\d{2})[,.](\d{3})');

    for (final b in blocks) {
      final lines = b.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
      if (lines.length < 2) continue;
      int timeLineIdx = lines.indexWhere((l) => timeRe.hasMatch(l));
      if (timeLineIdx == -1) continue;
      final m = timeRe.firstMatch(lines[timeLineIdx])!;
      final start = int.parse(m.group(1)!) * 3600 +
          int.parse(m.group(2)!) * 60 +
          int.parse(m.group(3)!) +
          int.parse(m.group(4)!) / 1000.0;
      final end = int.parse(m.group(5)!) * 3600 +
          int.parse(m.group(6)!) * 60 +
          int.parse(m.group(7)!) +
          int.parse(m.group(8)!) / 1000.0;
      final text = lines.sublist(timeLineIdx + 1).join(' ').trim();
      if (text.isEmpty) continue;
      segments.add(TimedSegment(
        index: segments.length,
        start: start,
        end: end > start ? end : start + 1.5,
        text: text,
        translatedText: '',
      ));
    }
    return segments;
  }

  /// Multimodal audio transcription fallback when no Groq API key is set.
  Future<List<TimedSegment>> transcribeAudioFallback({
    required String audioPath,
    required List<String> apiKeys,
    String sourceLanguage = 'auto',
    void Function(double progress, String status)? onProgress,
  }) async {
    final keys = apiKeys.map((k) => k.trim()).where((k) => k.isNotEmpty).toList();
    if (keys.isEmpty) {
      throw Exception('Gemini API Key is missing. Add one in Settings.');
    }

    onProgress?.call(0.2, 'Transcribing audio via Gemini Multimodal...');
    final bytes = await File(audioPath).readAsBytes();
    final b64 = base64Encode(bytes);

    final prompt = '''
Listen to this audio carefully and transcribe all spoken dialogue into timestamped segments.
Source Language hint: $sourceLanguage.
Return ONLY valid JSON with key "segments":
[
  {"start": 0.5, "end": 3.2, "text": "spoken line", "gender": "female"}
]
Use "male" for male speaker and "female" for female speaker.
''';

    final body = jsonEncode({
      'contents': [
        {
          'parts': [
            {'text': prompt},
            {
              'inline_data': {
                'mime_type': 'audio/mp3',
                'data': b64,
              }
            }
          ]
        }
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'temperature': 0.1,
      },
    });

    final rawJson = await _callWithFailover(keys: keys, requestBody: body, timeoutSec: 45);
    final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
    final list = (decoded['segments'] as List<dynamic>?) ?? const [];
    final segments = <TimedSegment>[];
    for (int i = 0; i < list.length; i++) {
      final item = list[i] as Map<String, dynamic>;
      final text = (item['text'] as String? ?? '').trim();
      if (text.isEmpty) continue;
      final start = (item['start'] as num?)?.toDouble() ?? (i * 3.0);
      final end = ((item['end'] as num?)?.toDouble() ?? (start + 2.5)).clamp(start + 0.3, 86400.0);
      final rawGender = (item['speaker'] ?? item['gender']) as String?;
      final parsedSpeaker = VoiceMapper.tryNormalizeSpeaker(rawGender);
      if (parsedSpeaker == null) {
        debugPrint('[GeminiGender][WARN] transcribeAudioFallback seg=${segments.length} missing/unknown gender="$rawGender", defaulting to F');
      }
      final gender = parsedSpeaker == 'male' ? 'M' : 'F';
      segments.add(TimedSegment(
        index: segments.length,
        start: start,
        end: end,
        text: text,
        translatedText: '',
        gender: gender,
      ));
    }
    onProgress?.call(1.0, 'Gemini transcription complete (${segments.length} segments).');
    return segments;
  }

  /// Translates timed segments in batches matching Windows GeminiService logic.
  Future<GeminiTranslationResult> translateSegments({
    required List<TimedSegment> segments,
    required List<String> apiKeys,
    required String sourceLanguage,
    required String targetLanguage,
    List<({String path, double offsetSec})>? audioChunks,
    List<({List<String> framePaths, double offsetSec})>? visionKeyframeChunks,
    bool autoGenderVoice = false,
    void Function(double progress, String status)? onProgress,
  }) async {
    final keys = apiKeys.map((k) => k.trim()).where((k) => k.isNotEmpty).toList();
    if (keys.isEmpty) {
      throw Exception('Gemini API Key is missing. Add one in Settings.');
    }
    if (segments.isEmpty) {
      return const GeminiTranslationResult(
        originalText: '',
        translatedText: '',
        segments: [],
      );
    }

    final maxBatchSize = autoGenderVoice ? 60 : 45;
    final translated = List<TimedSegment>.from(segments);
    final isKhmer = targetLanguage.toLowerCase().contains('khmer') || targetLanguage.toLowerCase() == 'km';
    final activeAudioChunks = (autoGenderVoice && audioChunks != null && audioChunks.isNotEmpty)
        ? audioChunks
        : null;
    final usedSources = <String>{};

    int start = 0;
    while (start < segments.length) {
      int audioIdx = 0;
      double? nextWindowStart;
      if (autoGenderVoice && visionKeyframeChunks != null && visionKeyframeChunks.isNotEmpty) {
        final firstStart = segments[start].start;
        int kfIdx = 0;
        for (int c = 0; c < visionKeyframeChunks.length; c++) {
          if (firstStart >= visionKeyframeChunks[c].offsetSec - 0.05) {
            kfIdx = c;
          }
        }
        if (kfIdx + 1 < visionKeyframeChunks.length) {
          nextWindowStart = visionKeyframeChunks[kfIdx + 1].offsetSec;
        }
      } else if (activeAudioChunks != null && activeAudioChunks.isNotEmpty) {
        final firstStart = segments[start].start;
        for (int c = 0; c < activeAudioChunks.length; c++) {
          if (firstStart >= activeAudioChunks[c].offsetSec - 0.05) {
            audioIdx = c;
          }
        }
        if (audioIdx + 1 < activeAudioChunks.length) {
          nextWindowStart = activeAudioChunks[audioIdx + 1].offsetSec;
        }
      }

      int end = start + 1;
      while (end < segments.length && (end - start) < maxBatchSize) {
        if (nextWindowStart != null && segments[end].start >= nextWindowStart - 0.05) {
          break;
        }
        end++;
      }

      final batch = segments.sublist(start, end);
      if (start > 0) {
        // Light pacing between batch calls avoids RPM spikes while staying snappy
        await Future.delayed(Duration(milliseconds: autoGenderVoice ? 250 : 150));
      }
      onProgress?.call(
        start / segments.length,
        'Translating segments ${start + 1}–$end of ${segments.length}...',
      );

      String? audioB64;
      double chunkOffsetSec = 0.0;
      if (activeAudioChunks != null && activeAudioChunks.isNotEmpty) {
        final batchStartSec = batch.first.start;
        var chosen = activeAudioChunks.first;
        for (final c in activeAudioChunks) {
          if (batchStartSec >= c.offsetSec - 0.05) {
            chosen = c;
          }
        }
        final f = File(chosen.path);
        if (f.existsSync() && await f.length() <= 8 * 1024 * 1024) {
          audioB64 = base64Encode(await f.readAsBytes());
          chunkOffsetSec = chosen.offsetSec;
        }
      }

      final frameB64s = <String>[];
      if (autoGenderVoice && visionKeyframeChunks != null && visionKeyframeChunks.isNotEmpty) {
        final batchStartSec = batch.first.start;
        var chosenKf = visionKeyframeChunks.first;
        for (final c in visionKeyframeChunks) {
          if (batchStartSec >= c.offsetSec - 0.05) {
            chosenKf = c;
          }
        }
        for (final fp in chosenKf.framePaths.take(15)) {
          final ff = File(fp);
          if (ff.existsSync() && await ff.length() <= 200 * 1024) {
            frameB64s.add(base64Encode(await ff.readAsBytes()));
          }
        }
      }
      final hasVideoProxy = frameB64s.isNotEmpty;

      final payloadItems = batch.map((s) {
        final maxChars = (s.duration * 12).round().clamp(12, 150);
        return {
          'id': s.index,
          'start': double.parse((s.start - chunkOffsetSec).clamp(0.0, 86400.0).toStringAsFixed(2)),
          'end': double.parse((s.end - chunkOffsetSec).clamp(0.0, 86400.0).toStringAsFixed(2)),
          'dur': double.parse(s.duration.toStringAsFixed(2)),
          'max_chars': maxChars,
          if (audioB64 == null && !hasVideoProxy) 'hint_gender': s.gender,
          'text': s.text,
        };
      }).toList();

      final previousContext = start > 0
          ? translated
              .sublist((start - 5).clamp(0, start), start)
              .map((s) => {
                    'id': s.index,
                    'speaker_id': s.speakerId ?? 'spk_?',
                    'gender': s.speaker,
                    'translated': s.translatedText,
                  })
              .toList()
          : const <Map<String, dynamic>>[];
      final priorMales = start > 0 ? translated.sublist(0, start).where((s) => s.gender == 'M').length : 0;
      final priorFemales = start > 0 ? translated.sublist(0, start).where((s) => s.gender == 'F').length : 0;

      final khmerRules = isKhmer
          ? '''
- You are an elite Cambodian movie/drama voice-dubbing scriptwriter (អ្នកនិពន្ធ និងបញ្ចូលសំឡេងរឿងភាគខ្មែរអាជីព).
- Understand the ENTIRE scene and story context across adjacent segments BEFORE translating each line. NEVER translate robotically word-for-word!
- Express the true dramatic meaning, emotion, and natural flow of spoken Cambodian (ភាសានិយាយខ្មែរធម្មជាតិ គួរឱ្យចង់ស្ដាប់) so viewers immediately understand the plot.
- Match Khmer gender particles strictly to the speaker: Male ("M") MUST use male particles ("បាទ", "ខ្ញុំ", "បង"); Female ("F") MUST use female particles ("ចាស", "អូន", "នាងខ្ញុំ").
- Use natural Khmer pronouns and particles fitting the relationship/era (e.g. ខ្ញុំ/ឯង, បង/អូន, លោក/អ្នកនាង, ពុក/ម៉ែ, ព្រះអង្គ/ទូលបង្គំ, មែនហើយ, កុំបារម្ភអី, ហេតុអ្វីបានជា...).
- AVOID overusing "អ្នក" or stiff "តើអ្នក..." for "you" — in real Cambodian conversation, people say បង/អូន, ឯង, លោក/កញ្ញា, or naturally omit "អ្នក" (e.g. say "ទៅណាហ្នឹង?" instead of "តើអ្នកកំពុងទៅណា?", say "និយាយអីហ្នឹង?" instead of "តើអ្នកនិយាយអ្វី?").
- STRICT LIP-SYNC LENGTH: Each line's spoken Khmer MUST fit inside its [start, end] duration (`dur` seconds) — stay within `max_chars` whenever possible using concise, punchy, natural spoken Cambodian so the actor's voice starts & finishes ON TIME with the mouth without rushing or lagging behind.
- Match Khmer phrasing naturally to the speaker & scene: do NOT waste extra filler words on short shots (e.g., for a 1.0s shot say "ឈប់!" or "ទៅ!" instead of a long sentence).
- ABSOLUTELY ZERO THAI CHARACTERS OR WORDS ALLOWED (ហាមប្រើអក្សរថៃ និងពាក្យថៃដាច់ខាត! NO Unicode U+0E00-U+0E7F, NEVER write ศิษย์, ขนม, ท่าน, ช่วย, ตัดสิน, ษ — use 100% pure Khmer U+1780-U+17FF like សិស្ស, នំចំណី).
- Keep output 100% pure Khmer script (no stray Thai/Lao/Chinese words; no ZWSP characters).
'''
          : '- Translate naturally as fluent spoken drama dialogue, preserving full story meaning and emotion.';

      final genderRule = (audioB64 != null || hasVideoProxy)
          ? (hasVideoProxy
              ? '- STRICT TURN-BY-TURN SPEAKER TRACKING: Evaluate EACH segment [start, end] independently for speaker changes—NEVER merge two different speakers in one segment, and NEVER blindly default to the previous line\'s gender on short replies (e.g., "Yes", "Okay", "បាទ", "ចាស"). Assign a consistent "speaker_id" (e.g. "spk_1", "spk_2") and "gender" ("male" or "female") using the attached MP3 voice timbre, the nearest timestamped Scene Frame (~0s, ~4s, ~8s, ..., ~56s), and dialogue pronouns/replies. If all speakers in the video are male, label ALL items "male"; if all are female, label ALL items "female". Set "conf" (0.0-1.0) lower (<0.65) if uncertain.'
              : '- STRICT TURN-BY-TURN SPEAKER TRACKING: LISTEN CAREFULLY to the attached audio at EACH segment [start, end] timestamp to assign a consistent "speaker_id" (e.g. "spk_1", "spk_2") and "gender" ("male" or "female"). NEVER blindly inherit the previous line\'s gender when a different person replies—especially on short replies ("Yes", "Okay", "បាទ", "ចាស"). Only keep the same "speaker_id" and "gender" when the SAME voice continues speaking. If all speakers in the video are male, label ALL items "male"; if all are female, label ALL items "female". Set "conf" (0.0-1.0) lower (<0.65) if uncertain.')
          : '- Evaluate EACH segment independently using "hint_gender" (vocal pitch) and turn-taking context to assign "speaker_id" (e.g. "spk_1", "spk_2") and "gender" ("male" or "female"). Do NOT blindly copy the previous line\'s gender on replies ("Yes", "Okay", "បាទ", "ចាស").';

      final prompt = '''
You are an expert movie & video dubbing translator.
Source Language: $sourceLanguage
Target Language: $targetLanguage

Rules:
$khmerRules
$genderRule
- Every item MUST include "speaker_id" and an explicit "gender" field set to "male" or "female".
- Return ONLY valid JSON with key "items":
[
  {"id": 0, "speaker_id": "spk_1", "gender": "male", "translated": "...", "conf": 0.95}
]
${previousContext.isNotEmpty ? '\nPrior cast distribution: M=$priorMales, F=$priorFemales.\nPrevious scene context (preserve speaker continuity):\n${jsonEncode(previousContext)}\n' : ''}
Input segments:
${jsonEncode(payloadItems)}
''';

      final parts = <Map<String, dynamic>>[
        {'text': prompt},
        for (int fi = 0; fi < frameB64s.length; fi++) ...[
          {'text': '[Scene Frame at ~${fi * 4}s in this chunk]:'},
          {
            'inline_data': {
              'mime_type': 'image/jpeg',
              'data': frameB64s[fi],
            }
          },
        ],
        if (audioB64 != null) ...[
          {'text': '[MP3 Audio for this chunk]:'},
          {
            'inline_data': {
              'mime_type': 'audio/mp3',
              'data': audioB64,
            }
          },
        ],
      ];

      final body = jsonEncode({
        'contents': [
          {'parts': parts}
        ],
        'generationConfig': {
          'responseMimeType': 'application/json',
          'temperature': 0.25,
        },
      });

      try {
        String rawJson;
        String batchSource;
        try {
          rawJson = await _callWithFailover(
            keys: keys,
            requestBody: body,
            timeoutSec: hasVideoProxy ? 45 : 30,
            isMultimodal: hasVideoProxy || audioB64 != null,
          );
          batchSource = hasVideoProxy
              ? 'Gemini Vision+Audio'
              : (audioB64 != null ? 'Gemini Audio' : 'Gemini Text');
        } catch (firstErr) {
          // If frames+audio multimodal call failed (e.g. payload/TPM), retry audio-only Gemini before GTX!
          if (hasVideoProxy && audioB64 != null) {
            await Future.delayed(const Duration(milliseconds: 900));
            final audioOnlyBody = jsonEncode({
              'contents': [
                {
                  'parts': [
                    {'text': prompt},
                    {
                      'inline_data': {
                        'mime_type': 'audio/mp3',
                        'data': audioB64,
                      }
                    },
                  ]
                }
              ],
              'generationConfig': {
                'responseMimeType': 'application/json',
                'temperature': 0.25,
              },
            });
            rawJson = await _callWithFailover(
              keys: keys,
              requestBody: audioOnlyBody,
              timeoutSec: 35,
              isMultimodal: true,
            );
            batchSource = 'Gemini Audio';
          } else {
            rethrow;
          }
        }
        usedSources.add(batchSource);
        final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
        final items = (decoded['items'] as List<dynamic>?) ?? const [];

        final byId = <int, Map<String, dynamic>>{};
        for (final it in items) {
          if (it is Map<String, dynamic> && it['id'] != null) {
            byId[(it['id'] as num).toInt()] = it;
          }
        }

        final badIndices = <int>[];
        for (int i = start; i < end; i++) {
          final seg = translated[i];
          final hit = byId[seg.index];
          if (hit != null) {
            final rawTxt = (hit['translated'] as String? ?? '').trim();
            if (isKhmer && _thaiOrLaoPattern.hasMatch(rawTxt)) {
              badIndices.add(i);
            }
            final txt = sanitizeText(rawTxt, pureKhmer: isKhmer);
            final conf = (hit['conf'] as num?)?.toDouble() ?? 0.90;
            final g = parseTranslatedSegmentGender(
              hit,
              seg.gender,
              conf: conf,
              segmentIndex: seg.index,
            );
            final finalTxt = txt.isNotEmpty ? txt : seg.text;
            translated[i] = seg.copyWith(
              translatedText: finalTxt,
              gender: g,
            );
          } else {
            debugPrint(
              '[GeminiGender][WARN] seg=#${seg.index} missing in Gemini response; '
              'explicitly keeping hint=${seg.gender}',
            );
            translated[i] = seg.copyWith(
              translatedText: seg.text,
              gender: TimedSegment.normalizeGender(seg.gender),
            );
          }
        }
        final batchM = translated.sublist(start, end).where((s) => s.gender == 'M').length;
        final batchF = (end - start) - batchM;
        debugPrint('[GeminiGender] batch ${start + 1}..$end offset=${chunkOffsetSec.toStringAsFixed(1)}s frames=${frameB64s.length} audio=${audioB64 != null} -> M=$batchM F=$batchF');
        for (int i = start; i < end; i++) {
          final ts = translated[i];
          final startMs = (ts.start * 1000).round();
          final endMs = (ts.end * 1000).round();
          final trEmpty = ts.translatedText.trim().isEmpty;
          final missingKhmer = isKhmer && !RegExp(r'[\u1780-\u17FF]').hasMatch(ts.translatedText);
          final warn = (trEmpty || missingKhmer) ? ' [WARN:EMPTY_OR_UNTRANSLATED]' : '';
          debugPrint(
            '[TRANS] [${ts.index}] | start_ms=$startMs | end_ms=$endMs | '
            'speaker=${ts.speaker}$warn | raw="${ts.text}" | tr="${ts.translatedText}"',
          );
        }

        // Auto-repair any segment that had Thai/Lao contamination via Gemini, then strip cleanly
        if (isKhmer && badIndices.isNotEmpty) {
          await _repairThaiContamination(
            badIndices: badIndices,
            translated: translated,
            keys: keys,
          );
        }
        // Guarantee ZERO missing or untranslated (non-Khmer) lines in the batch
        if (isKhmer) {
          final missingIndices = <int>[];
          for (int i = start; i < end; i++) {
            final t = translated[i].translatedText.trim();
            if (t.isEmpty || !RegExp(r'[\u1780-\u17FF]').hasMatch(t)) {
              missingIndices.add(i);
            }
          }
          if (missingIndices.isNotEmpty) {
            await Future.wait(missingIndices.map((idx) async {
              final fixed = await gtxTranslateSingle(translated[idx].text, targetLangCode: 'km');
              final cleaned = sanitizeText(fixed, pureKhmer: true);
              if (cleaned.isNotEmpty && RegExp(r'[\u1780-\u17FF]').hasMatch(cleaned)) {
                translated[idx] = translated[idx].copyWith(translatedText: cleaned);
              }
            }));
          }
        }
      } catch (e) {
        usedSources.add('GTX Fallback');
        debugPrint('[GeminiGender] FALLBACK TO GTX on batch ${start + 1}..$end: $e');
        ErrorLogService.instance.record('Gemini', 'Batch ${start + 1}..$end fallback to GTX: $e');
        // Silent 429/quota safety net: seamlessly switch to fast Keyless GTX (6x parallel) so pipeline never stalls.
        onProgress?.call(
          start / segments.length,
          'Switching silently to fast Keyless GTX (${start + 1}–$end)...',
        );
        final gtxRes = await translateSegmentsWithGtx(
          segments: batch,
          targetLanguageCode: isKhmer ? 'km' : targetLanguage,
        );
        for (int i = 0; i < gtxRes.segments.length; i++) {
          translated[start + i] = gtxRes.segments[i];
        }
      }
      start = end;
    }

    onProgress?.call(1.0, 'Translation complete (${translated.length} segments).');

    final sourceLabel = usedSources.isEmpty ? 'Gemini' : usedSources.join(' + ');
    return GeminiTranslationResult(
      originalText: translated.map((s) => s.text).join('\n'),
      translatedText: translated.map((s) => s.translatedText).join('\n'),
      segments: translated,
      attributionSource: sourceLabel,
    );
  }

  /// Gently rephrases a single Khmer line that Edge-TTS failed to synthesize
  /// into a simpler, pure-Khmer equivalent with the exact same meaning.
  Future<String?> rephraseKhmerForTts({
    required String failedKhmer,
    required List<String> apiKeys,
  }) async {
    final keys = apiKeys.map((k) => k.trim()).where((k) => k.isNotEmpty).toList();
    if (keys.isEmpty || failedKhmer.trim().isEmpty) return null;
    try {
      final body = jsonEncode({
        'contents': [
          {
            'parts': [
              {
                'text':
                    'Rewrite this Khmer spoken drama line into a slightly simpler, natural spoken Cambodian sentence with the EXACT same meaning. '
                    'Use 100% pure Khmer script (U+1780-U+17FF) and spaces ONLY — no exclamation marks, no quotes, no English/Thai/Chinese characters. '
                    'Return ONLY valid JSON: {"text": "..."}\n'
                    'Line: $failedKhmer',
              }
            ]
          }
        ],
        'generationConfig': {
          'responseMimeType': 'application/json',
          'temperature': 0.35,
        },
      });
      final raw = await _callWithFailover(
        keys: keys,
        requestBody: body,
        timeoutSec: 8,
        isMultimodal: false,
      );
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final text = sanitizeText((decoded['text'] as String? ?? '').trim(), pureKhmer: true);
      if (text.isNotEmpty && RegExp(r'[\u1780-\u17FF]').hasMatch(text)) {
        return text;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _repairThaiContamination({
    required List<int> badIndices,
    required List<TimedSegment> translated,
    required List<String> keys,
  }) async {
    try {
      final toFix = badIndices.map((idx) {
        final s = translated[idx];
        return {
          'id': s.index,
          'original': s.text,
          'bad_translation': s.translatedText,
        };
      }).toList();

      final fixPrompt = '''
You are an elite Cambodian translator. The following translations contain unwanted Thai or Lao script characters (អក្សរថៃ).
Re-translate each item into 100% PURE KHMER SCRIPT (Unicode U+1780 to U+17FF).
ZERO THAI CHARACTERS ALLOWED (U+0E00 to U+0E7F).
Return ONLY valid JSON with key "items":
[
  {"id": 0, "khmer": "..."}
]

Items to fix:
${jsonEncode(toFix)}
''';

      final body = jsonEncode({
        'contents': [
          {
            'parts': [
              {'text': fixPrompt}
            ]
          }
        ],
        'generationConfig': {
          'responseMimeType': 'application/json',
          'temperature': 0.15,
        },
      });

      final raw = await _callWithFailover(
        keys: keys,
        requestBody: body,
        timeoutSec: 20,
        isMultimodal: false,
      );
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final items = (decoded['items'] as List<dynamic>?) ?? const [];
      final byId = <int, String>{};
      for (final it in items) {
        if (it is Map<String, dynamic> && it['id'] != null) {
          byId[(it['id'] as num).toInt()] = (it['khmer'] as String? ?? '').trim();
        }
      }

      for (final idx in badIndices) {
        final seg = translated[idx];
        final fixed = byId[seg.index];
        if (fixed != null && fixed.isNotEmpty) {
          translated[idx] = seg.copyWith(
            translatedText: sanitizeText(fixed, pureKhmer: true),
          );
        }
      }
    } catch (_) {
      // Even if repair API fails, sanitizeText(..., pureKhmer: true) already stripped all Thai chars!
    }
  }

  /// Parses `speaker` or `gender` ("male"/"female"/"M"/"F") from a Gemini item,
  /// logging an explicit warning and keeping [fallbackGender] if missing/invalid
  /// or if confidence is below 0.65.
  static String parseTranslatedSegmentGender(
    Map<String, dynamic> hit,
    String fallbackGender, {
    double conf = 0.90,
    int? segmentIndex,
  }) {
    final fallbackNormalized = TimedSegment.normalizeGender(fallbackGender);
    final raw = (hit['speaker'] ?? hit['gender'])?.toString();
    final speaker = VoiceMapper.tryNormalizeSpeaker(raw);
    if (speaker == null) {
      debugPrint(
        '[GeminiGender][WARN] seg=#${segmentIndex ?? hit['id'] ?? '?'} missing/invalid gender="$raw"; '
        'explicitly keeping fallback=$fallbackNormalized',
      );
      return fallbackNormalized;
    }
    if (conf < 0.65) {
      debugPrint(
        '[GeminiGender][WARN] seg=#${segmentIndex ?? hit['id'] ?? '?'} low conf=${conf.toStringAsFixed(2)} '
        'for gender="$raw"; explicitly keeping pitch hint=$fallbackNormalized',
      );
      return fallbackNormalized;
    }
    return speaker == 'male' ? 'M' : 'F';
  }

  static final RegExp _femaleHints = RegExp(
    r'(នាងខ្ញុំ|នាង|កញ្ញា|បងស្រី|ប្អូនស្រី|អ្នកស្រី|ម៉ាក់|ម្ដាយ|មីង|\b(?:she|her|hers|miss|mrs|ms|girl|woman|lady|sister|mother|mom|queen|princess)\b)',
    caseSensitive: false,
  );
  static final RegExp _maleHints = RegExp(
    r'(ខ្ញុំបាទ|លោក|បងប្រុស|ប្អូនប្រុស|ពូ|ប៉ា|ឪពុក|\b(?:he|him|his|mr|sir|boy|man|brother|father|dad|king|prince)\b)',
    caseSensitive: false,
  );

  static String? _inferCharacterGender(String sourceText, String khmerText) {
    final combined = '$sourceText $khmerText';
    final f = _femaleHints.hasMatch(combined);
    final m = _maleHints.hasMatch(combined);
    if (f && !m) return 'F';
    if (m && !f) return 'M';
    return null;
  }

  /// Strips ZWSP, malformed punctuation, and (when pureKhmer) removes ALL non-Khmer
  /// scripts (Thai/Lao/CJK/Odia/symbols like `†`, `ଆ`) so Edge-TTS always speaks cleanly.
  static String sanitizeText(String input, {bool pureKhmer = false}) {
    var out = input
        .replaceAll('\u200b', '')
        .replaceAll('?។', '?')
        .replaceAll('!។', '!');

    if (pureKhmer) {
      if (_thaiOrLaoPattern.hasMatch(out)) {
        final sb = StringBuffer();
        for (int i = 0; i < out.length; i++) {
          final ch = out[i];
          sb.write(_thaiToKhmerMap[ch] ?? ch);
        }
        out = sb.toString().replaceAll(_thaiOrLaoPattern, '');
      }
      // Remove any stray CJK, Odia, Devanagari, Cyrillic, or corrupt Unicode symbols (e.g. `回去...`, `†`, `ଆ`)
      out = out.replaceAll(RegExp(r'[^\u1780-\u17FF\u19E0-\u19FF0-9\s.,!?()\x27":;\-]'), '');
      out = out.replaceAll(RegExp(r'^\s*[-–—:,;]+\s*'), '');
    }

    return out.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Disables thinking overhead (`thinkingBudget: 0`) for `gemini-2.5-flash*` models
  /// for maximum translation speed & quota efficiency in pure single-voice mode.
  /// Leaves 2.0/1.5/Gemma/Pro untouched to avoid HTTP 400.
  static String _bodyForModel(String model, String requestBody) {
    final lower = model.toLowerCase();
    if (!lower.contains('2.5-flash')) return requestBody;
    try {
      final decoded = jsonDecode(requestBody) as Map<String, dynamic>;
      final genCfg = (decoded['generationConfig'] as Map<String, dynamic>?) ?? <String, dynamic>{};
      genCfg['thinkingConfig'] = {'thinkingBudget': 0};
      decoded['generationConfig'] = genCfg;
      return jsonEncode(decoded);
    } catch (_) {
      return requestBody;
    }
  }

  Future<String> _callWithFailover({
    required List<String> keys,
    required String requestBody,
    int timeoutSec = 25,
    bool isMultimodal = true,
  }) async {
    String lastErr = 'No Gemini models available';
    final now = DateTime.now();
    final poolModels = await _getPoolModels(keys, isMultimodal: isMultimodal);

    // 1. Try discovered/ranked REST models FIRST (Smart Pool for Audio+Vision, High-Quota Pool for text-only)
    bool triedAnyRest = false;
    for (int pass = 0; pass < 2; pass++) {
      for (final model in poolModels) {
        if (_deadModels.contains(model)) continue;

        for (final key in keys) {
          final pairKey = '$model::$key';
          final cd = _cooldowns[pairKey];
          if (pass == 0 && cd != null && cd.isAfter(now)) continue;
          triedAnyRest = true;

          final uri = Uri.parse(
            'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$key',
          );
          final effectiveBody = _bodyForModel(model, requestBody);
          try {
            final resp = await http
                .post(
                  uri,
                  headers: {'Content-Type': 'application/json'},
                  body: effectiveBody,
                )
                .timeout(Duration(seconds: timeoutSec));

            if (resp.statusCode == 200) {
              final data = jsonDecode(resp.body) as Map<String, dynamic>;
              final candidates = data['candidates'] as List<dynamic>?;
              if (candidates != null && candidates.isNotEmpty) {
                final parts = candidates[0]['content']?['parts'] as List<dynamic>?;
                if (parts != null && parts.isNotEmpty) {
                  var text = (parts[0]['text'] as String).trim();
                  if (text.startsWith('```')) {
                    text = text
                        .replaceFirst(RegExp(r'^```[a-zA-Z]*\n?'), '')
                        .replaceFirst(RegExp(r'\n?```$'), '')
                        .trim();
                  }
                  return text;
                }
              }
            } else if (resp.statusCode == 404) {
              _deadModels.add(model);
              lastErr = 'Model $model not found (404)';
              break;
            } else if (resp.statusCode == 429 || resp.statusCode == 503) {
              _cooldowns[pairKey] = DateTime.now().add(const Duration(seconds: 45));
              lastErr = 'Rate limit (${resp.statusCode}) on $model';
              continue;
            } else if (resp.statusCode == 400 || resp.statusCode == 403) {
              _cooldowns[pairKey] = DateTime.now().add(const Duration(seconds: 60));
              final err = jsonDecode(resp.body);
              lastErr = 'HTTP ${resp.statusCode} on $model: ${err['error']?['message'] ?? resp.reasonPhrase}';
              continue;
            } else {
              final err = jsonDecode(resp.body);
              lastErr = 'HTTP ${resp.statusCode}: ${err['error']?['message'] ?? resp.reasonPhrase}';
            }
          } catch (e) {
            lastErr = e.toString();
          }
        }
      }
      if (triedAnyRest && pass == 0) break;
    }

    // 2. Fallback to Gemini Live API WebSocket models (Unlimited RPM/RPD) when REST models hit limit
    List<dynamic>? extractedParts;
    try {
      final decodedBody = jsonDecode(requestBody) as Map<String, dynamic>;
      final contents = decodedBody['contents'] as List<dynamic>?;
      if (contents != null && contents.isNotEmpty) {
        extractedParts = (contents.first as Map<String, dynamic>)['parts'] as List<dynamic>?;
      }
    } catch (_) {}

    if (extractedParts != null && extractedParts.isNotEmpty) {
      for (final liveModel in AppConfig.geminiLiveModels) {
        if (_deadModels.contains(liveModel)) continue;
        for (final key in keys) {
          final pairKey = 'live::$liveModel::$key';
          final cd = _cooldowns[pairKey];
          if (cd != null && cd.isAfter(now)) continue;
          try {
            final res = await _callLiveApi(
              model: liveModel,
              key: key,
              parts: extractedParts,
              timeoutSec: timeoutSec,
            );
            if (res.isNotEmpty) return res;
          } catch (e) {
            final msg = e.toString();
            lastErr = 'Live $liveModel: $msg';
            if (msg.contains('not found') || msg.contains('404') || msg.contains('not supported')) {
              _deadModels.add(liveModel);
              break;
            }
            _cooldowns[pairKey] = DateTime.now().add(const Duration(seconds: 45));
          }
        }
      }
    }
    throw Exception('Gemini API failed: $lastErr');
  }

  /// Calls Gemini Live API (`BidiGenerateContent` WebSocket) for Unlimited RPM/RPD models.
  Future<String> _callLiveApi({
    required String model,
    required String key,
    required List<dynamic> parts,
    int timeoutSec = 25,
  }) async {
    final url =
        'wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent?key=$key';
    final ws = await WebSocket.connect(url).timeout(const Duration(seconds: 3));
    final completer = Completer<String>();
    final outBuf = StringBuffer();
    bool setupDone = false;

    void sendPrompt() {
      ws.add(jsonEncode({
        'clientContent': {
          'turns': [
            {'role': 'user', 'parts': parts},
          ],
          'turnComplete': true,
        },
      }));
    }

    final sub = ws.listen(
      (dynamic raw) {
        try {
          final str = raw is List<int> ? utf8.decode(raw, allowMalformed: true) : raw.toString();
          final msg = jsonDecode(str) as Map<String, dynamic>;

          if (msg['error'] != null) {
            if (!completer.isCompleted) {
              completer.completeError(Exception(msg['error'].toString()));
            }
            ws.close();
            return;
          }

          if (!setupDone && msg.containsKey('setupComplete')) {
            setupDone = true;
            sendPrompt();
            return;
          }

          final serverContent = msg['serverContent'] as Map<String, dynamic>?;
          if (serverContent != null) {
            final modelTurn = serverContent['modelTurn'] as Map<String, dynamic>?;
            final resParts = modelTurn?['parts'] as List<dynamic>?;
            if (resParts != null) {
              for (final p in resParts) {
                if (p is Map<String, dynamic> && p['text'] != null) {
                  outBuf.write(p['text'].toString());
                }
              }
            }
            if (serverContent['turnComplete'] == true) {
              var text = outBuf.toString().trim();
              if (text.startsWith('```')) {
                text = text
                    .replaceFirst(RegExp(r'^```[a-zA-Z]*\n?'), '')
                    .replaceFirst(RegExp(r'\n?```$'), '')
                    .trim();
              }
              if (!completer.isCompleted) completer.complete(text);
              ws.close();
            }
          }
        } catch (e) {
          if (!completer.isCompleted) completer.completeError(e);
          ws.close();
        }
      },
      onError: (Object err) {
        if (!completer.isCompleted) completer.completeError(err);
      },
      onDone: () {
        final closeMsg = ws.closeReason ?? '';
        if (!completer.isCompleted) {
          final text = outBuf.toString().trim();
          if (text.isNotEmpty) {
            completer.complete(text);
          } else {
            completer.completeError(Exception(closeMsg.isNotEmpty ? closeMsg : 'Live WS closed'));
          }
        }
      },
      cancelOnError: true,
    );

    ws.add(jsonEncode({
      'setup': {
        'model': 'models/$model',
        'generationConfig': {
          'responseModalities': ['TEXT'],
        },
      },
    }));

    try {
      return await completer.future.timeout(Duration(seconds: timeoutSec));
    } finally {
      await sub.cancel();
      await ws.close().catchError((_) {});
    }
  }
}
