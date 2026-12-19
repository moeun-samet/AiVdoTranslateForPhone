import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../models/character_profile.dart';
import '../models/dialogue_segment.dart';
import '../models/dubbing_failure.dart';
import 'api_key_provider.dart';

/// Calls Groq Whisper API to produce timestamped [DialogueSegment] items.
/// Reads API keys strictly from [ApiKeyProvider] (never hardcoded).
class GroqTranscriptionService {
  static const String _endpoint = 'https://api.groq.com/openai/v1/audio/transcriptions';
  static const String defaultModel = 'whisper-large-v3-turbo';

  final ApiKeyProvider keyProvider;
  final http.Client _client;

  GroqTranscriptionService({
    required this.keyProvider,
    http.Client? client,
  }) : _client = client ?? http.Client();

  /// Transcribes [audioFilePath] and returns timestamped [DialogueSegment]s.
  /// Throws typed [DubbingFailure] on missing key, rate limit, malformed JSON, or empty output.
  Future<List<DialogueSegment>> transcribe({
    required String audioFilePath,
    String sourceLanguage = 'auto',
    String model = defaultModel,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    final file = File(audioFilePath);
    if (!await file.exists()) {
      throw InvalidSegmentsFailure('Audio file does not exist: $audioFilePath');
    }

    final apiKey = await keyProvider.getGroqApiKey();
    final request = http.MultipartRequest('POST', Uri.parse(_endpoint))
      ..headers['Authorization'] = 'Bearer $apiKey'
      ..fields['model'] = model
      ..fields['response_format'] = 'verbose_json'
      ..fields['temperature'] = '0';

    if (sourceLanguage != 'auto' && sourceLanguage.trim().isNotEmpty) {
      request.fields['language'] = sourceLanguage.trim();
    }

    request.files.add(await http.MultipartFile.fromPath('file', audioFilePath));

    late final http.Response response;
    try {
      final streamed = await _client.send(request).timeout(timeout);
      response = await http.Response.fromStream(streamed);
    } on TimeoutException catch (e) {
      throw DubbingNetworkFailure('Groq transcription request timed out.', cause: e);
    } on SocketException catch (e) {
      throw DubbingNetworkFailure('Network error reaching Groq API.', cause: e);
    }

    if (response.statusCode == 429) {
      final retrySec = int.tryParse(response.headers['retry-after'] ?? '');
      throw RateLimitFailure(
        'Groq',
        retryAfter: retrySec != null ? Duration(seconds: retrySec) : null,
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw DubbingNetworkFailure(
        'Groq API returned HTTP ${response.statusCode}: ${response.body}',
        statusCode: response.statusCode,
      );
    }

    return parseVerboseJsonResponse(response.body);
  }

  /// Parses Groq `verbose_json` payload into [DialogueSegment]s.
  /// Exposed for deterministic unit testing and offline replay.
  List<DialogueSegment> parseVerboseJsonResponse(String rawBody) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(rawBody);
    } on FormatException catch (e) {
      throw MalformedJsonFailure(
        'Groq returned invalid JSON.',
        rawPayload: rawBody,
        cause: e,
      );
    }

    if (decoded is! Map<String, dynamic>) {
      throw MalformedJsonFailure(
        'Groq response root must be a JSON object.',
        rawPayload: rawBody,
      );
    }

    final rawSegments = decoded['segments'];
    if (rawSegments is! List || rawSegments.isEmpty) {
      throw const InvalidSegmentsFailure('Groq transcription returned no segments.');
    }

    final out = <DialogueSegment>[];
    for (int i = 0; i < rawSegments.length; i++) {
      final item = rawSegments[i];
      if (item is! Map<String, dynamic>) {
        throw MalformedJsonFailure(
          'Groq segment at index $i is not a JSON object.',
          rawPayload: rawBody,
        );
      }

      final text = (item['text'] as String? ?? '').trim();
      if (text.isEmpty) continue;

      final startSec = (item['start'] as num?)?.toDouble();
      final endSec = (item['end'] as num?)?.toDouble();
      if (startSec == null || endSec == null || endSec <= startSec) {
        continue;
      }

      final rawSpeaker = (item['speaker'] as String?)?.trim();
      out.add(
        DialogueSegment(
          id: 'seg_${out.length + 1}',
          startMs: (startSec * 1000).round(),
          endMs: (endSec * 1000).round(),
          speakerLabel: (rawSpeaker != null && rawSpeaker.isNotEmpty)
              ? rawSpeaker
              : 'SPEAKER_00',
          characterId: CharacterGender.unknown.name.toUpperCase(),
          gender: CharacterGender.unknown,
          sourceText: text,
          confidence: 0.5,
          needsReview: true,
        ),
      );
    }

    if (out.isEmpty) {
      throw const InvalidSegmentsFailure(
        'Groq transcription contained no valid non-empty timestamped segments.',
      );
    }

    return out;
  }
}
