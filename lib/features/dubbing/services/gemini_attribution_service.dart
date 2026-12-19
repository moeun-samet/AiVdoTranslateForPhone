import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../models/character_profile.dart';
import '../models/character_registry.dart';
import '../models/dialogue_segment.dart';
import '../models/dubbing_failure.dart';
import 'api_key_provider.dart';

/// Result of a single Gemini context-aware speaker attribution & Khmer translation pass.
class GeminiAttributionResult {
  final List<CharacterProfile> discoveredCharacters;
  final List<DialogueSegment> attributedSegments;

  const GeminiAttributionResult({
    required this.discoveredCharacters,
    required this.attributedSegments,
  });
}

/// Uses Gemini structured JSON output (`responseMimeType: "application/json"` + `responseSchema`)
/// to perform Context-Aware Speaker & Gender Attribution and natural Khmer dubbing translation,
/// preserving canonical character IDs (`C1`, `C2`, ...) across scenes/chunks via [CharacterRegistry].
class GeminiAttributionService {
  static const String defaultModel = 'gemini-2.5-flash';

  /// System instruction enforced on every Gemini attribution call.
  static const String systemPrompt = '''
You are an elite Cambodian drama/movie dubbing director and scriptwriter.
Your task is to attribute each timestamped dialogue segment to a consistent character ID (C1, C2, ..., or NARRATOR), determine their true gender ("male", "female", "narrator", or "unknown"), emotion, and translate the dialogue into natural spoken Khmer.

CRITICAL CONSISTENCY RULES:
1. Scene Continuity: You are given an existing `known_characters` registry from earlier scenes.
   - ALWAYS reuse the exact same `character_id` (e.g., C1, C2) when an already-known character speaks.
   - NEVER flip a known character's gender or swap C1/C2 across scenes.
   - If a character in `known_characters` has `locked: true`, treat their gender and role as immutable truth.
2. No Artificial Alternation:
   - If all speakers in a scene are male, assign male character(s) to all lines.
   - If all speakers are female, assign female character(s) to all lines.
   - Only switch gender/character when story context, dialogue address, or speaker_label indicates a different person.
3. Uncertainty Handling:
   - If you are unsure who is speaking (e.g. off-screen crowd, ambiguous line), set `confidence` < 0.70 and `needs_review: true` rather than guessing a random gender flip.
4. Natural Spoken Khmer:
   - Translate for Cambodian voice-over dubbing (ភាសានិយាយខ្មែរធម្មជាតិ), matching character relationships (បង/អូន, លោក/អ្នកនាង, ខ្ញុំ/ឯង, ពុក/ម៉ែ, ព្រះអង្គ/ទូលបង្គំ).
   - Avoid stiff literal "អ្នក" overuse and NEVER output Thai/Lao characters.
5. Output ONLY valid JSON matching the enforced `responseSchema`.
''';

  /// Structured Gemini `responseSchema` enforcing strict JSON output.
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

  GeminiAttributionService({
    required this.keyProvider,
    http.Client? client,
  }) : _client = client ?? http.Client();

  /// Attributes speakers & translates [segments] into Khmer while maintaining [registry] continuity.
  Future<GeminiAttributionResult> attributeAndTranslate({
    required List<DialogueSegment> segments,
    required CharacterRegistry registry,
    String sourceLanguage = 'Chinese',
    String sceneSummary = '',
    String model = defaultModel,
    Duration timeout = const Duration(seconds: 45),
  }) async {
    if (segments.isEmpty) {
      throw const InvalidSegmentsFailure('Cannot attribute an empty segment list.');
    }

    final apiKey = await keyProvider.getGeminiApiKey();
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
    );

    final userPayload = {
      'source_language': sourceLanguage,
      if (sceneSummary.trim().isNotEmpty) 'scene_summary': sceneSummary.trim(),
      'known_characters': registry.toJsonList(),
      'segments': segments
          .map((s) => {
                'id': s.id,
                'start_ms': s.startMs,
                'end_ms': s.endMs,
                'speaker_label': s.speakerLabel,
                'source_text': s.sourceText,
              })
          .toList(growable: false),
    };

    final body = jsonEncode({
      'systemInstruction': {
        'parts': [
          {'text': systemPrompt}
        ],
      },
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': jsonEncode(userPayload)}
          ],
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
      throw DubbingNetworkFailure('Gemini attribution request timed out.', cause: e);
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
        'Gemini outer HTTP payload is not valid JSON.',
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

  /// Parses Gemini structured JSON output and maps it back onto [inputSegments],
  /// honoring any locked characters in [existingRegistry].
  GeminiAttributionResult parseAttributionJson({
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
        'Gemini attribution JSON missing required "characters" or "segments" array.',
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
          voiceProfileId: KhmerVoicePresets.defaultVoiceForGender(gender),
          locked: false,
        ),
      );
    }

    // Merge into registry (locked profiles are preserved automatically).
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

    return GeminiAttributionResult(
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
