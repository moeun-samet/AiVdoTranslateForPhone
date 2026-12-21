import 'package:flutter/foundation.dart';
import '../models/translation_model.dart';

/// Maps normalized speaker gender (`"male"` / `"female"` or `"M"` / `"F"`)
/// and target language code to the corresponding Edge-TTS voice.
class VoiceMapper {
  static final RegExp _quotedTextPattern = RegExp(
    r'"[^"]*"|“[^”]*”|«[^»]*»|'
    r"'[^']*'",
  );
  static final RegExp _khmerMaleSelfMarkers = RegExp(
    r'(ខ្ញុំបាទ|បាទ៎|បាទ)',
  );
  static final RegExp _khmerFemaleSelfMarkers = RegExp(
    r'(នាងខ្ញុំ|ចាស៎|ចាស|ចា៎)',
  );

  /// Lightweight post-processing safety check on translated Khmer text before TTS:
  /// - Clear male self-markers ("បាទ", "ខ្ញុំបាទ") force `'M'`
  /// - Clear female self-markers ("ចាស", "ចា៎", "នាងខ្ញុំ") force `'F'`
  /// Quoted speech is stripped first so quoting someone else does not flip gender,
  /// and ambiguous lines containing both markers keep [currentGender].
  static String applyKhmerKeywordSafetyCheck(
    String text,
    String currentGender, {
    int? segmentIndex,
  }) {
    final normalized = TimedSegment.normalizeGender(currentGender);
    final unquoted = text.replaceAll(_quotedTextPattern, ' ').trim();
    if (unquoted.isEmpty) return normalized;

    final hasMale = _khmerMaleSelfMarkers.hasMatch(unquoted);
    final hasFemale = _khmerFemaleSelfMarkers.hasMatch(unquoted);
    if (hasMale == hasFemale) {
      return normalized;
    }

    final forced = hasMale ? 'M' : 'F';
    if (forced != normalized) {
      debugPrint(
        '[VoiceMapper][KhmerSafety] seg=${segmentIndex ?? '?'} overrode $normalized->$forced '
        'from text="${unquoted.length > 40 ? '${unquoted.substring(0, 40)}...' : unquoted}"',
      );
    }
    return forced;
  }

  /// Parses a raw gender/speaker string into `"male"` or `"female"`.
  /// Returns `null` if [raw] is null, empty, or unrecognized so callers can
  /// log an explicit warning instead of silently falling back.
  static String? tryNormalizeSpeaker(String? raw) {
    final v = (raw ?? '').trim().toLowerCase();
    if (v.isEmpty) return null;
    if (v == 'm' || v == 'male' || v == 'man' || v == 'boy') {
      return 'male';
    }
    if (v == 'f' || v == 'female' || v == 'woman' || v == 'girl') {
      return 'female';
    }
    return null;
  }

  /// Resolves the Edge-TTS [TtsVoice] for [langCode] and [genderOrSpeaker].
  /// Logs an explicit warning if [genderOrSpeaker] is missing/unrecognized or
  /// if [langCode] has no dedicated male/female pair, rather than silently
  /// switching all lines to a female voice.
  static TtsVoice resolveVoice({
    required String langCode,
    required String? genderOrSpeaker,
    required TtsVoice fallback,
    int? segmentIndex,
  }) {
    final speaker = tryNormalizeSpeaker(genderOrSpeaker);
    if (speaker == null) {
      debugPrint(
        '[VoiceMapper][WARN] seg=${segmentIndex ?? '?'} missing/unknown gender="$genderOrSpeaker"; '
        'explicitly falling back to ${fallback.id}',
      );
      return fallback;
    }

    final isMale = speaker == 'male';
    switch (langCode.trim().toLowerCase()) {
      case 'km':
        return isMale ? TtsVoice.piseth : TtsVoice.sreymom;
      case 'en':
        return isMale ? TtsVoice.andrew : TtsVoice.ava;
      case 'zh':
        return isMale ? TtsVoice.yunxi : TtsVoice.xiaoxiao;
      case 'th':
        return isMale ? TtsVoice.niwat : TtsVoice.premwadee;
      default:
        debugPrint(
          '[VoiceMapper][WARN] seg=${segmentIndex ?? '?'} unsupported lang="$langCode" for speaker=$speaker; '
          'explicitly falling back to ${fallback.id}',
        );
        return fallback;
    }
  }
}
