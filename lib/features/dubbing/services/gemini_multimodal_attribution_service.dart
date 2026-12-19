import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:http/http.dart' as http;
import '../models/character_profile.dart';
import '../models/character_registry.dart';
import '../models/dialogue_segment.dart';
import '../models/dubbing_failure.dart';
import 'api_key_provider.dart';

/// Output of a single Gemini Multimodal Audio attribution & Khmer translation call.
class MultimodalAttributionResult {
  final List<CharacterProfile> discoveredCharacters;
  final List<DialogueSegment> attributedSegments;

  const MultimodalAttributionResult({
    required this.discoveredCharacters,
    required this.attributedSegments,
  });
}

/// Sends BOTH the real audio chunk (inline base64), the Groq Whisper transcript,
/// and the current [CharacterRegistry] to Gemini with enforced Structured JSON
/// (`responseMimeType: "application/json"` + `responseSchema`) so Gemini literally
/// hears the actor's voice to distinguish male/female/narrator accurately and keep
/// character IDs (`C1`, `C2`, ...) consistent across scenes.
class GeminiMultimodalAttributionService {
  static const String defaultModel = 'gemini-2.5-flash';

  /// Enforced system prompt for Gemini Multimodal Audio + Transcript attribution.
  static const String systemPrompt = '''
You are an elite Cambodian movie & drama dubbing director.
You receive:
1) The REAL audio chunk (listen carefully to the actual human voices at each [chunk_start_ms, chunk_end_ms]).
2) The Groq Whisper transcript segments with timestamps.
3) The existing `known_characters` registry from earlier chunks/scenes.

YOUR JOB:
1. LISTEN TO THE AUDIO VOICE FIRST:
   - Identify whether the actual voice speaking in each timestamp range is "male", "female", or "narrator".
   - Do NOT rely on text alone if the voice clearly sounds male or female.
   - If all speakers in the audio are male, label ALL lines male. Never alternate male/female artificially.
2. PREVENT SCENE DRIFT (CHARACTER CONSISTENCY):
   - Always reuse existing `character_id` values (C1, C2, ...) from `known_characters` when the same voice/character speaks again.
   - If a character in `known_characters` has `locked: true`, NEVER change their `gender` or `role`.
3. CONFIDENCE GATING:
   - If voices overlap, audio is noisy, or speaker identity is uncertain, set `confidence` < 0.70 and `needs_review: true`.
4. CONCISE NATURAL KHMER DUBBING TRANSLATION:
   - Translate `source_text` into natural spoken Cambodian (ភាសានិយាយខ្មែរធម្មជាតិ) fitting the relationship (បង/អូន, លោក/អ្នកនាង, ខ្ញុំ/ឯង, ពុក/ម៉ែ).
   - Keep Khmer phrasing concise enough to be spoken comfortably within `(end_ms - start_ms)`.
   - NEVER output Thai or Lao characters.
5. Return ONLY valid JSON matching `responseSchema`.
''';

  /// Structured JSON schema enforced on Gemini output.
  static const Map<String, dynamic> responseSchema = {
    'type': 'OBJECT',
    'required': ['characters', 'segments'],
    'properties': {
      'characters': {
        'type': 'ARRAY',
        'items': {
          'type': 'OBJECT',
          'required': ['id', 'name', 'gender', 'role'],
          'properties': {
            'id': {'type': 'STRING'},
            'name': {'type': 'STRING'},
            'gender': {
              'type': 'STRING',
              'enum': ['male', 'female', 'narrator', 'unknown'],
            },
            'role': {'type': 'STRING'},
          },
        },
      },
      'segments': {
        'type': 'ARRAY',
        'items': {
          'type': 'OBJECT',
          'required': [
            'id',
            'character_id',
            'gender',
            'emotion',
            'translated_khmer',
            'confidence',
            'needs_review',
          ],
          'properties': {
            'id': {'type': 'STRING'},
            'character_id': {'type': 'STRING'},
            'gender': {
              'type': 'STRING',
              'enum': ['male', 'female', 'narrator', 'unknown'],
            },
            'emotion': {'type': 'STRING'},
            'translated_khmer': {'type': 'STRING'},
            'confidence': {'type': 'NUMBER'},
            'needs_review': {'type': 'BOOLEAN'},
          },
        },
      },
    },
  };

  final ApiKeyProvider keyProvider;
  final http.Client _client;

  GeminiMultimodalAttributionService({
    required this.keyProvider,
    http.Client? client,
  }) : _client = client ?? http.Client();

  /// Attaches [audioChunkPath] (if present and <= 12MB) along with [segments] and [registry],
  /// encoding audio in a background Isolate so UI stays 100% responsive.
  Future<MultimodalAttributionResult> attributeChunk({
    required List<DialogueSegment> segments,
    required CharacterRegistry registry,
    String? audioChunkPath,
    int chunkOffsetMs = 0,
    String sourceLanguage = 'Chinese',
    String model = defaultModel,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    if (segments.isEmpty) {
      throw const InvalidSegmentsFailure('Cannot attribute an empty segment list.');
    }

    final apiKey = await keyProvider.getGeminiApiKey();

    String? audioB64;
    String mimeType = 'audio/mp3';
    if (audioChunkPath != null && audioChunkPath.trim().isNotEmpty) {
      final file = File(audioChunkPath);
      if (await file.exists()) {
        final len = await file.length();
        if (len > 0 && len <= 12 * 1024 * 1024) {
          mimeType = audioChunkPath.toLowerCase().endsWith('.wav') ? 'audio/wav' : 'audio/mp3';
          final bytes = await file.readAsBytes();
          audioB64 = await Isolate.run(() => base64Encode(bytes));
        }
      }
    }

    final userPayload = {
      'source_language': sourceLanguage,
      'known_characters': registry.toJsonList(),
      'segments': segments
          .map((s) => {
                'id': s.id,
                'chunk_start_ms': (s.startMs - chunkOffsetMs).clamp(0, 86400000),
                'chunk_end_ms': (s.endMs - chunkOffsetMs).clamp(0, 86400000),
                'duration_ms': s.durationMs,
                'source_text': s.sourceText,
              })
          .toList(growable: false),
    };

    final parts = <Map<String, dynamic>>[
      {'text': jsonEncode(userPayload)},
      if (audioB64 != null)
        {
          'inline_data': {
            'mime_type': mimeType,
            'data': audioB64,
          },
        },
    ];

    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
    );

    final body = jsonEncode({
      'systemInstruction': {
        'parts': [
          {'text': systemPrompt}
        ],
      },
      'contents': [
        {
          'role': 'user',
          'parts': parts,
        }
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'responseSchema': responseSchema,
        'temperature': 0.2,
      },
    });

    late final http.Response response;
    try {
      response = await _client
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: body,
          )
          .timeout(timeout);
    } on TimeoutException catch (e) {
      throw DubbingNetworkFailure('Gemini multimodal attribution timed out.', cause: e);
    } on SocketException catch (e) {
      throw DubbingNetworkFailure('Network error reaching Gemini API.', cause: e);
    }

    if (response.statusCode == 429) {
      final retrySec = int.tryParse(response.headers['retry-after'] ?? '');
      throw RateLimitFailure(
        'Gemini',
        retryAfter: retrySec != null ? Duration(seconds: retrySec) : null,
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw DubbingNetworkFailure(
        'Gemini API returned HTTP ${response.statusCode}: ${response.body}',
        statusCode: response.statusCode,
      );
    }

    final rawText = _extractCandidateText(response.body);
    return parseAttributionJson(
      rawJsonText: rawText,
      inputSegments: segments,
      existingRegistry: registry,
    );
  }

  String _extractCandidateText(String rawResponseBody) {
    final dynamic outer;
    try {
      outer = jsonDecode(rawResponseBody);
    } on FormatException catch (e) {
      throw MalformedJsonFailure(
        'Gemini HTTP response is not valid JSON.',
        rawPayload: rawResponseBody,
        cause: e,
      );
    }

    if (outer is! Map<String, dynamic>) {
      throw MalformedJsonFailure(
        'Gemini response root must be a JSON object.',
        rawPayload: rawResponseBody,
      );
    }

    final candidates = outer['candidates'] as List<dynamic>?;
    if (candidates == null || candidates.isEmpty) {
      throw MalformedJsonFailure(
        'Gemini response contained no candidates.',
        rawPayload: rawResponseBody,
      );
    }

    final first = candidates.first as Map<String, dynamic>?;
    final content = first?['content'] as Map<String, dynamic>?;
    final parts = content?['parts'] as List<dynamic>?;
    String? text;
    if (parts != null && parts.isNotEmpty) {
      final firstPart = parts.first as Map<String, dynamic>?;
      text = firstPart?['text'] as String?;
    }

    if (text == null || text.trim().isEmpty) {
      throw MalformedJsonFailure(
        'Gemini candidate contained empty text payload.',
        rawPayload: rawResponseBody,
      );
    }
    return text.trim();
  }

  /// Parses structured Gemini JSON and merges characters into [existingRegistry]
  /// without ever overwriting locked characters.
  MultimodalAttributionResult parseAttributionJson({
    required String rawJsonText,
    required List<DialogueSegment> inputSegments,
    required CharacterRegistry existingRegistry,
  }) {
    final cleaned = _stripMarkdownFence(rawJsonText);
    final dynamic decoded;
    try {
      decoded = jsonDecode(cleaned);
    } on FormatException catch (e) {
      throw MalformedJsonFailure(
        'Gemini attribution JSON is malformed.',
        rawPayload: rawJsonText,
        cause: e,
      );
    }

    if (decoded is! Map<String, dynamic>) {
      throw MalformedJsonFailure(
        'Gemini attribution root must be a JSON object.',
        rawPayload: rawJsonText,
      );
    }

    final rawChars = decoded['characters'];
    final rawSegs = decoded['segments'];
    if (rawChars is! List || rawSegs is! List) {
      throw MalformedJsonFailure(
        'Gemini attribution JSON missing "characters" or "segments" list.',
        rawPayload: rawJsonText,
      );
    }

    final discovered = <CharacterProfile>[];
    for (final c in rawChars) {
      if (c is! Map<String, dynamic>) continue;
      final id = (c['id'] as String? ?? '').trim();
      if (id.isEmpty) continue;
      final gender = CharacterGender.fromWire(c['gender'] as String?);
      discovered.add(
        CharacterProfile(
          id: id,
          name: (c['name'] as String? ?? id).trim(),
          gender: gender,
          role: (c['role'] as String? ?? 'side').trim(),
          voiceId: KhmerVoicePresets.defaultVoiceForGender(gender),
          locked: false,
        ),
      );
    }

    existingRegistry.mergeAll(discovered);

    final bySegId = <String, Map<String, dynamic>>{};
    for (final s in rawSegs) {
      if (s is Map<String, dynamic> && s['id'] != null) {
        bySegId[s['id'].toString().trim()] = s;
      }
    }

    final outSegments = <DialogueSegment>[];
    for (final input in inputSegments) {
      final hit = bySegId[input.id];
      if (hit == null) {
        outSegments.add(input.copyWith(confidence: 0.0, needsReview: true));
        continue;
      }

      final charId = (hit['character_id'] as String? ?? input.characterId).trim();
      final regChar = existingRegistry.getById(charId);
      final parsedGender = CharacterGender.fromWire(hit['gender'] as String?);
      final effectiveGender = (regChar != null && regChar.locked)
          ? regChar.gender
          : (parsedGender != CharacterGender.unknown
              ? parsedGender
              : (regChar?.gender ?? CharacterGender.unknown));

      final conf = ((hit['confidence'] as num?)?.toDouble() ?? 0.5).clamp(0.0, 1.0);
      final translated = (hit['translated_khmer'] as String? ?? '').trim();
      final needsReview = (hit['needs_review'] as bool? ?? false) || conf < 0.70;

      outSegments.add(
        input.copyWith(
          characterId: charId.isNotEmpty ? charId : CharacterRegistry.narratorId,
          gender: effectiveGender,
          emotion: (hit['emotion'] as String? ?? 'neutral').trim(),
          translatedKhmerText: translated.isNotEmpty ? translated : input.sourceText,
          confidence: conf,
          needsReview: needsReview,
        ),
      );
    }

    return MultimodalAttributionResult(
      discoveredCharacters: discovered,
      attributedSegments: outSegments,
    );
  }

  String _stripMarkdownFence(String raw) {
    final trimmed = raw.trim();
    if (!trimmed.startsWith('```')) return trimmed;
    final lines = trimmed.split('\n');
    if (lines.length >= 2 && lines.last.trim() == '```') {
      return lines.sublist(1, lines.length - 1).join('\n').trim();
    }
    return trimmed.replaceAll('```json', '').replaceAll('```', '').trim();
  }
}
