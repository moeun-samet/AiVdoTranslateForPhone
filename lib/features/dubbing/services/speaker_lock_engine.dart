import 'dart:math' as math;
import '../models/character_profile.dart';
import '../models/character_registry.dart';
import '../models/dialogue_segment.dart';

/// Stabilizes speaker & gender attribution across scenes:
/// 1) Confidence gating (< [confidenceThreshold]) + overlap detection -> `needsReview = true`
///    with fallback to [CharacterRegistry] or `NARRATOR` instead of random gender flips.
/// 2) Merges consecutive segments of the same character separated by a short pause (<= [maxMergePauseMs]).
/// 3) Enforces `gender -> voiceProfileId` consistency on [CharacterRegistry].
class SpeakerLockEngine {
  final double confidenceThreshold;
  final int maxMergePauseMs;

  const SpeakerLockEngine({
    this.confidenceThreshold = 0.70,
    this.maxMergePauseMs = 350,
  });

  /// Stabilizes [segments] against [registry] and enforces voice-gender consistency.
  List<DialogueSegment> stabilize({
    required List<DialogueSegment> segments,
    required CharacterRegistry registry,
  }) {
    if (segments.isEmpty) return const [];

    final narrator = registry.ensureNarrator();
    enforceVoiceGenderConsistency(registry);

    // Sort chronologically by startMs
    final sorted = List<DialogueSegment>.from(segments)
      ..sort((a, b) => a.startMs.compareTo(b.startMs));

    // Track most recent confident character per raw speakerLabel for fallback continuity
    final speakerLabelHistory = <String, CharacterProfile>{};
    final gated = <DialogueSegment>[];

    for (int i = 0; i < sorted.length; i++) {
      var seg = sorted[i];
      final bool isOverlapping = i > 0 && seg.startMs < sorted[i - 1].endMs;
      final bool isLowConfidence = seg.confidence < confidenceThreshold;

      final knownChar = registry.getById(seg.characterId);

      // If character is locked in registry, always enforce its canonical gender.
      if (knownChar != null && knownChar.locked) {
        seg = seg.copyWith(
          gender: knownChar.gender,
          needsReview: seg.needsReview || isLowConfidence || isOverlapping,
        );
        speakerLabelHistory[seg.speakerLabel] = knownChar;
        gated.add(seg);
        continue;
      }

      if (isLowConfidence || isOverlapping || seg.gender == CharacterGender.unknown) {
        // Fallback priority:
        // 1. Existing profile in CharacterRegistry (if not unknown)
        // 2. Prior confident character for the same diarization speakerLabel
        // 3. Narrator fallback (never flip gender randomly)
        final fallback = (knownChar != null && knownChar.gender != CharacterGender.unknown)
            ? knownChar
            : (speakerLabelHistory[seg.speakerLabel] ?? narrator);

        seg = seg.copyWith(
          characterId: fallback.id,
          gender: fallback.gender,
          needsReview: true,
        );
      } else {
        // Confident attribution: ensure character exists in registry and record history
        final registered = registry.getById(seg.characterId) ??
            registry.mergeProfile(
              CharacterProfile(
                id: seg.characterId,
                name: seg.characterId,
                gender: seg.gender,
                voiceProfileId: KhmerVoicePresets.defaultVoiceForGender(seg.gender),
              ),
            );
        seg = seg.copyWith(gender: registered.gender);
        speakerLabelHistory[seg.speakerLabel] = registered;
      }

      gated.add(seg);
    }

    return _mergeShortPauses(gated);
  }

  /// Merges consecutive segments belonging to the same character when the pause
  /// between them is `0 <= gap <= maxMergePauseMs` and neither is unknown.
  List<DialogueSegment> _mergeShortPauses(List<DialogueSegment> segments) {
    if (segments.length <= 1) return segments;

    final merged = <DialogueSegment>[segments.first];
    for (int i = 1; i < segments.length; i++) {
      final prev = merged.last;
      final curr = segments[i];
      final gapMs = curr.startMs - prev.endMs;

      final canMerge = prev.characterId == curr.characterId &&
          prev.gender == curr.gender &&
          gapMs >= 0 &&
          gapMs <= maxMergePauseMs;

      if (canMerge) {
        merged[merged.length - 1] = prev.copyWith(
          endMs: math.max(prev.endMs, curr.endMs),
          sourceText: _joinText(prev.sourceText, curr.sourceText),
          translatedKhmerText: _joinText(prev.translatedKhmerText, curr.translatedKhmerText),
          confidence: math.min(prev.confidence, curr.confidence),
          needsReview: prev.needsReview || curr.needsReview,
        );
      } else {
        merged.add(curr);
      }
    }
    return merged;
  }

  /// Ensures every [CharacterProfile] in [registry] has a [voiceProfileId]
  /// compatible with its [CharacterGender].
  void enforceVoiceGenderConsistency(CharacterRegistry registry) {
    for (final profile in registry.profiles.values.toList()) {
      if (!KhmerVoicePresets.isCompatible(profile.gender, profile.voiceProfileId)) {
        final fixed = profile.copyWith(
          voiceProfileId: KhmerVoicePresets.defaultVoiceForGender(profile.gender),
        );
        registry.putUserOverride(fixed);
      }
    }
  }

  String _joinText(String a, String b) {
    final ta = a.trim();
    final tb = b.trim();
    if (ta.isEmpty) return tb;
    if (tb.isEmpty) return ta;
    return '$ta $tb';
  }
}
