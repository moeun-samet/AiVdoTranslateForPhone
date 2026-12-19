import 'character_profile.dart';

/// A single timestamped dialogue unit with speaker attribution and Khmer translation.
class DialogueSegment {
  final String id;
  final int startMs;
  final int endMs;
  final String speakerLabel; // Raw diarization ID (e.g., "SPEAKER_00")
  final String characterId; // Canonical CharacterProfile.id (e.g., "C1")
  final CharacterGender gender;
  final String emotion; // e.g., "neutral", "angry", "sad", "excited"
  final String sourceText;
  final String translatedKhmerText;
  final double confidence; // 0.0 - 1.0
  final bool needsReview;

  const DialogueSegment({
    required this.id,
    required this.startMs,
    required this.endMs,
    required this.speakerLabel,
    required this.characterId,
    required this.gender,
    this.emotion = 'neutral',
    required this.sourceText,
    this.translatedKhmerText = '',
    this.confidence = 1.0,
    this.needsReview = false,
  });

  int get durationMs => (endMs - startMs).clamp(0, 86400000);

  DialogueSegment copyWith({
    String? id,
    int? startMs,
    int? endMs,
    String? speakerLabel,
    String? characterId,
    CharacterGender? gender,
    String? emotion,
    String? sourceText,
    String? translatedKhmerText,
    double? confidence,
    bool? needsReview,
  }) {
    return DialogueSegment(
      id: id ?? this.id,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      speakerLabel: speakerLabel ?? this.speakerLabel,
      characterId: characterId ?? this.characterId,
      gender: gender ?? this.gender,
      emotion: emotion ?? this.emotion,
      sourceText: sourceText ?? this.sourceText,
      translatedKhmerText: translatedKhmerText ?? this.translatedKhmerText,
      confidence: (confidence ?? this.confidence).clamp(0.0, 1.0),
      needsReview: needsReview ?? this.needsReview,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'startMs': startMs,
        'endMs': endMs,
        'speakerLabel': speakerLabel,
        'characterId': characterId,
        'gender': gender.wireValue,
        'emotion': emotion,
        'sourceText': sourceText,
        'translatedKhmerText': translatedKhmerText,
        'confidence': double.parse(confidence.toStringAsFixed(3)),
        'needsReview': needsReview,
      };

  factory DialogueSegment.fromJson(Map<String, dynamic> json) {
    return DialogueSegment(
      id: (json['id'] as String? ?? 'seg_0').trim(),
      startMs: (json['startMs'] as num?)?.toInt() ?? 0,
      endMs: (json['endMs'] as num?)?.toInt() ?? 0,
      speakerLabel: (json['speakerLabel'] as String? ?? 'SPEAKER_00').trim(),
      characterId: (json['characterId'] as String? ?? 'NARRATOR').trim(),
      gender: CharacterGender.fromWire(json['gender'] as String?),
      emotion: (json['emotion'] as String? ?? 'neutral').trim(),
      sourceText: (json['sourceText'] as String? ?? '').trim(),
      translatedKhmerText: (json['translatedKhmerText'] as String? ?? '').trim(),
      confidence: ((json['confidence'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0),
      needsReview: json['needsReview'] as bool? ?? false,
    );
  }
}
