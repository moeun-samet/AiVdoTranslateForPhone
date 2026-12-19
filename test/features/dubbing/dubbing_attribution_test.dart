import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ai_video_translat/features/dubbing/dubbing.dart';

class _FakeApiKeyProvider implements ApiKeyProvider {
  @override
  Future<String> getGeminiApiKey() async => 'test-gemini-key';

  @override
  Future<String> getGroqApiKey() async => 'test-groq-key';
}

void main() {
  group('CharacterRegistry locking', () {
    test('does not overwrite locked character across scenes while updating unlocked ones', () {
      final registry = CharacterRegistry(initialProfiles: {
        'C1': const CharacterProfile(
          id: 'C1',
          name: 'Male Lead',
          gender: CharacterGender.male,
          role: 'lead',
          voiceProfileId: KhmerVoicePresets.piseth,
          locked: true,
        ),
        'C2': const CharacterProfile(
          id: 'C2',
          name: 'Side Character',
          gender: CharacterGender.unknown,
          role: 'side',
          voiceProfileId: KhmerVoicePresets.sreymom,
          locked: false,
        ),
      });

      // Attempted scene drift on C1 (male -> female) must be ignored because C1 is locked
      registry.mergeAll(const [
        CharacterProfile(
          id: 'C1',
          name: 'Drifted Name',
          gender: CharacterGender.female,
          role: 'heroine',
          voiceProfileId: KhmerVoicePresets.sreymom,
          locked: false,
        ),
        CharacterProfile(
          id: 'C2',
          name: 'Heroine',
          gender: CharacterGender.female,
          role: 'heroine',
          voiceProfileId: KhmerVoicePresets.sreymom,
          locked: false,
        ),
      ]);

      final c1 = registry.getById('C1')!;
      expect(c1.gender, CharacterGender.male);
      expect(c1.name, 'Male Lead');
      expect(c1.voiceProfileId, KhmerVoicePresets.piseth);
      expect(c1.locked, isTrue);

      final c2 = registry.getById('C2')!;
      expect(c2.gender, CharacterGender.female);
      expect(c2.name, 'Heroine');
    });
  });

  group('SpeakerLockEngine confidence fallback & merging', () {
    test('gates low-confidence and overlapping segments to registry/narrator and merges short pauses', () {
      final registry = CharacterRegistry(initialProfiles: {
        'C1': const CharacterProfile(
          id: 'C1',
          name: 'Hero',
          gender: CharacterGender.male,
          role: 'lead',
          voiceProfileId: KhmerVoicePresets.sreymom, // Deliberately mismatched to test enforcement
          locked: false,
        ),
      });

      const engine = SpeakerLockEngine(confidenceThreshold: 0.70, maxMergePauseMs: 350);

      final segments = [
        const DialogueSegment(
          id: 's1',
          startMs: 0,
          endMs: 1200,
          speakerLabel: 'SPEAKER_00',
          characterId: 'C1',
          gender: CharacterGender.male,
          sourceText: 'Hello',
          translatedKhmerText: 'សួស្តី',
          confidence: 0.92,
        ),
        // Short 200ms pause, same character C1 -> should merge with s1
        const DialogueSegment(
          id: 's2',
          startMs: 1400,
          endMs: 2400,
          speakerLabel: 'SPEAKER_00',
          characterId: 'C1',
          gender: CharacterGender.male,
          sourceText: 'brother',
          translatedKhmerText: 'បងប្រុស',
          confidence: 0.88,
        ),
        // Low confidence (< 0.70) with unknown character -> falls back to SPEAKER_00 history (C1) & sets needsReview
        const DialogueSegment(
          id: 's3',
          startMs: 3000,
          endMs: 4000,
          speakerLabel: 'SPEAKER_00',
          characterId: 'C_RANDOM',
          gender: CharacterGender.female,
          sourceText: 'Wait',
          translatedKhmerText: 'ចាំបន្តិច',
          confidence: 0.45,
        ),
        // Overlapping timestamp (startMs 3800 < prev endMs 4000) with unseen speaker -> falls back to NARRATOR
        const DialogueSegment(
          id: 's4',
          startMs: 3800,
          endMs: 4800,
          speakerLabel: 'SPEAKER_99',
          characterId: 'C_OTHER',
          gender: CharacterGender.female,
          sourceText: 'Stop!',
          translatedKhmerText: 'ឈប់!',
          confidence: 0.95,
        ),
      ];

      final stabilized = engine.stabilize(segments: segments, registry: registry);

      // Voice preset mismatch on C1 must be repaired to male preset (Piseth)
      expect(registry.getById('C1')!.voiceProfileId, KhmerVoicePresets.piseth);

      // s1 and s2 merged into 1 segment
      expect(stabilized.length, 3);
      expect(stabilized[0].endMs, 2400);
      expect(stabilized[0].translatedKhmerText, 'សួស្តី បងប្រុស');
      expect(stabilized[0].needsReview, isFalse);

      // s3 fell back to C1 (male) instead of flipping to female, with needsReview = true
      expect(stabilized[1].characterId, 'C1');
      expect(stabilized[1].gender, CharacterGender.male);
      expect(stabilized[1].needsReview, isTrue);

      // s4 overlapped and had no prior speakerLabel history -> fell back to NARRATOR, needsReview = true
      expect(stabilized[2].characterId, CharacterRegistry.narratorId);
      expect(stabilized[2].gender, CharacterGender.narrator);
      expect(stabilized[2].needsReview, isTrue);
    });
  });

  group('GeminiAttributionService & GroqTranscriptionService JSON parsing', () {
    test('parses valid structured Gemini attribution JSON and preserves locked characters', () async {
      final mockClient = MockClient((request) async {
        final payload = {
          'candidates': [
            {
              'content': {
                'parts': [
                  {
                    'text': jsonEncode({
                      'characters': [
                        {'id': 'C1', 'name': 'Piseth Lead', 'gender': 'female', 'role': 'lead'},
                        {'id': 'C2', 'name': 'Sreymom', 'gender': 'female', 'role': 'heroine'},
                      ],
                      'segments': [
                        {
                          'id': 'seg_1',
                          'character_id': 'C1',
                          'gender': 'female',
                          'emotion': 'serious',
                          'translated_khmer': 'តើមានរឿងអ្វីកើតឡើង?',
                          'confidence': 0.91,
                          'needs_review': false,
                        },
                        {
                          'id': 'seg_2',
                          'character_id': 'C2',
                          'gender': 'female',
                          'emotion': 'sad',
                          'translated_khmer': 'ខ្ញុំមិនអីទេបង',
                          'confidence': 0.62,
                          'needs_review': false,
                        },
                      ],
                    }),
                  }
                ],
              },
            }
          ],
        };
        return http.Response.bytes(
          utf8.encode(jsonEncode(payload)),
          200,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final registry = CharacterRegistry(initialProfiles: {
        'C1': const CharacterProfile(
          id: 'C1',
          name: 'Locked Hero',
          gender: CharacterGender.male,
          role: 'lead',
          voiceProfileId: KhmerVoicePresets.piseth,
          locked: true,
        ),
      });

      final service = GeminiAttributionService(
        keyProvider: _FakeApiKeyProvider(),
        client: mockClient,
      );

      final result = await service.attributeAndTranslate(
        segments: const [
          DialogueSegment(
            id: 'seg_1',
            startMs: 0,
            endMs: 1500,
            speakerLabel: 'SPEAKER_00',
            characterId: 'C1',
            gender: CharacterGender.male,
            sourceText: 'What happened?',
          ),
          DialogueSegment(
            id: 'seg_2',
            startMs: 1600,
            endMs: 3000,
            speakerLabel: 'SPEAKER_01',
            characterId: 'C2',
            gender: CharacterGender.female,
            sourceText: 'I am fine',
          ),
        ],
        registry: registry,
      );

      // C1 was locked as male -> must stay male despite Gemini returning female
      expect(result.attributedSegments[0].gender, CharacterGender.male);
      expect(result.attributedSegments[0].translatedKhmerText, 'តើមានរឿងអ្វីកើតឡើង?');
      expect(result.attributedSegments[0].needsReview, isFalse);

      // seg_2 confidence 0.62 < 0.70 -> automatically flagged needsReview = true
      expect(result.attributedSegments[1].gender, CharacterGender.female);
      expect(result.attributedSegments[1].needsReview, isTrue);
    });

    test('throws MalformedJsonFailure on invalid JSON and RateLimitFailure on HTTP 429', () async {
      final service = GeminiAttributionService(
        keyProvider: _FakeApiKeyProvider(),
        client: MockClient((_) async => http.Response('{"error": "rate limit"}', 429, headers: {'retry-after': '12'})),
      );

      expect(
        () => service.attributeAndTranslate(
          segments: const [
            DialogueSegment(
              id: 'seg_1',
              startMs: 0,
              endMs: 1000,
              speakerLabel: 'SPEAKER_00',
              characterId: 'C1',
              gender: CharacterGender.male,
              sourceText: 'Hi',
            ),
          ],
          registry: CharacterRegistry(),
        ),
        throwsA(isA<RateLimitFailure>()),
      );

      expect(
        () => service.parseAttributionJson(
          rawJsonText: '{not-valid-json',
          inputSegments: const [],
          existingRegistry: CharacterRegistry(),
        ),
        throwsA(isA<MalformedJsonFailure>()),
      );
    });

    test('GroqTranscriptionService parses verbose_json and rejects empty/malformed payloads', () {
      final groq = GroqTranscriptionService(keyProvider: _FakeApiKeyProvider());
      final parsed = groq.parseVerboseJsonResponse(jsonEncode({
        'segments': [
          {'start': 0.25, 'end': 2.5, 'text': 'Hello world', 'speaker': 'SPEAKER_01'},
        ],
      }));

      expect(parsed.length, 1);
      expect(parsed.first.startMs, 250);
      expect(parsed.first.endMs, 2500);
      expect(parsed.first.speakerLabel, 'SPEAKER_01');

      expect(
        () => groq.parseVerboseJsonResponse('{bad json'),
        throwsA(isA<MalformedJsonFailure>()),
      );
      expect(
        () => groq.parseVerboseJsonResponse(jsonEncode({'segments': []})),
        throwsA(isA<InvalidSegmentsFailure>()),
      );
    });
  });

  group('GeminiMultimodalAttributionService & FfmpegLocalService', () {
    test('sends multimodal payload, parses structured JSON, and protects locked characters', () async {
      final mockClient = MockClient((request) async {
        final reqJson = jsonDecode(request.body) as Map<String, dynamic>;
        expect(reqJson['generationConfig']['responseMimeType'], 'application/json');
        expect(reqJson['generationConfig']['responseSchema'], isNotNull);

        final payload = {
          'candidates': [
            {
              'content': {
                'parts': [
                  {
                    'text': jsonEncode({
                      'characters': [
                        {'id': 'C1', 'name': 'Lead', 'gender': 'female', 'role': 'lead'},
                        {'id': 'C2', 'name': 'Girl', 'gender': 'female', 'role': 'heroine'},
                      ],
                      'segments': [
                        {
                          'id': 'm1',
                          'character_id': 'C1',
                          'gender': 'female',
                          'emotion': 'calm',
                          'translated_khmer': 'តោះទៅផ្ទះ',
                          'confidence': 0.93,
                          'needs_review': false,
                        },
                        {
                          'id': 'm2',
                          'character_id': 'C2',
                          'gender': 'female',
                          'emotion': 'happy',
                          'translated_khmer': 'ចាសបង',
                          'confidence': 0.89,
                          'needs_review': false,
                        },
                      ],
                    }),
                  }
                ],
              },
            }
          ],
        };
        return http.Response.bytes(
          utf8.encode(jsonEncode(payload)),
          200,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final registry = CharacterRegistry(initialProfiles: {
        'C1': const CharacterProfile(
          id: 'C1',
          name: 'Male Lead',
          gender: CharacterGender.male,
          role: 'lead',
          locked: true,
        ),
      });

      final multimodal = GeminiMultimodalAttributionService(
        keyProvider: _FakeApiKeyProvider(),
        client: mockClient,
      );

      final res = await multimodal.attributeChunk(
        segments: const [
          DialogueSegment(
            id: 'm1',
            startMs: 0,
            endMs: 1400,
            speakerLabel: 'SPEAKER_00',
            characterId: 'C1',
            gender: CharacterGender.male,
            sourceText: 'Let us go home',
          ),
          DialogueSegment(
            id: 'm2',
            startMs: 1500,
            endMs: 2500,
            speakerLabel: 'SPEAKER_01',
            characterId: 'C2',
            gender: CharacterGender.female,
            sourceText: 'Yes brother',
          ),
        ],
        registry: registry,
      );

      expect(res.attributedSegments[0].gender, CharacterGender.male);
      expect(res.attributedSegments[1].gender, CharacterGender.female);
      expect(registry.getById('C2')!.voiceId, KhmerVoicePresets.sreymom);
    });

    test('FfmpegLocalService throws FfmpegNotFoundFailure when custom path is missing', () async {
      const ffmpeg = FfmpegLocalService(customFfmpegPath: 'Z:/nonexistent/tools/ffmpeg.exe');
      expect(
        () => ffmpeg.resolveFfmpegPath(),
        throwsA(isA<FfmpegNotFoundFailure>()),
      );
    });
  });

  group('DubbingExportService & DubbingReviewScreen', () {
    test('JSON and SRT export/import round-trip preserves characters and segments', () {
      const exportService = DubbingExportService();
      final registry = CharacterRegistry(initialProfiles: {
        'C1': const CharacterProfile(
          id: 'C1',
          name: 'ពិសិដ្ឋ',
          gender: CharacterGender.male,
          role: 'lead',
          voiceProfileId: KhmerVoicePresets.piseth,
          locked: true,
        ),
      });
      final segments = [
        const DialogueSegment(
          id: 'seg_1',
          startMs: 1000,
          endMs: 3200,
          speakerLabel: 'SPEAKER_00',
          characterId: 'C1',
          gender: CharacterGender.male,
          sourceText: 'Let us go',
          translatedKhmerText: 'តោះយើងទៅ',
          confidence: 0.94,
        ),
      ];

      final jsonStr = exportService.exportToJson(registry: registry, segments: segments);
      final bundle = exportService.importFromJson(jsonStr);
      expect(bundle.registry.getById('C1')?.locked, isTrue);
      expect(bundle.segments.first.translatedKhmerText, 'តោះយើងទៅ');

      final srtStr = exportService.exportToSrt(segments, includeCharacterTag: true);
      final importedSrt = exportService.importFromSrt(srtStr);
      expect(importedSrt.first.characterId, 'C1');
      expect(importedSrt.first.gender, CharacterGender.male);
      expect(importedSrt.first.translatedKhmerText, 'តោះយើងទៅ');
    });

    testWidgets('DubbingReviewScreen displays Khmer text, confidence badge, and Lock Character button',
        (tester) async {
      final registry = CharacterRegistry(initialProfiles: {
        'C1': const CharacterProfile(
          id: 'C1',
          name: 'តួឯកប្រុស',
          gender: CharacterGender.male,
          role: 'lead',
          voiceProfileId: KhmerVoicePresets.piseth,
        ),
      });
      final segments = [
        const DialogueSegment(
          id: 'seg_1',
          startMs: 500,
          endMs: 2500,
          speakerLabel: 'SPEAKER_00',
          characterId: 'C1',
          gender: CharacterGender.male,
          sourceText: 'Come here',
          translatedKhmerText: 'មកទីនេះបន្តិច',
          confidence: 0.65,
          needsReview: true,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: DubbingReviewScreen(
            registry: registry,
            initialSegments: segments,
          ),
        ),
      );

      expect(find.text('មកទីនេះបន្តិច'), findsOneWidget);
      expect(find.text('Review • 65%'), findsOneWidget);
      expect(find.text('ចាក់សោតួអង្គពេញរឿង'), findsOneWidget);
    });
  });
}
