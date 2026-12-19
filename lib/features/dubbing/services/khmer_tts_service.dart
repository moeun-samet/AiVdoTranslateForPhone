import 'dart:io';
import '../../../services/tts_service.dart';
import '../models/character_profile.dart';
import '../models/dialogue_segment.dart';
import '../models/dubbing_failure.dart';

/// Abstract interface for converting a [DialogueSegment]'s Khmer text into an audio file
/// using the [CharacterProfile.voiceId] assigned to that character.
abstract class KhmerTtsService {
  Future<String> synthesizeToFile({
    required DialogueSegment segment,
    required CharacterProfile character,
    required String outputDir,
  });
}

/// Default Dart implementation backed directly by this project's existing [TtsService]
/// (Edge-TTS `km-KH-PisethNeural` / `km-KH-SreymomNeural`).
class EdgeKhmerTtsService implements KhmerTtsService {
  final TtsService _ttsService;

  EdgeKhmerTtsService({TtsService? ttsService})
      : _ttsService = ttsService ?? TtsService();

  @override
  Future<String> synthesizeToFile({
    required DialogueSegment segment,
    required CharacterProfile character,
    required String outputDir,
  }) async {
    final text = segment.translatedKhmerText.trim().isNotEmpty
        ? segment.translatedKhmerText.trim()
        : segment.sourceText.trim();
    if (text.isEmpty) {
      throw InvalidSegmentsFailure('Segment ${segment.id} has no text to synthesize.');
    }

    final voiceId = character.voiceId.trim().isNotEmpty
        ? character.voiceId
        : KhmerVoicePresets.defaultVoiceForGender(character.gender);

    final bytes = await _ttsService.synthesizeSingleBytes(
      text: text,
      voiceId: voiceId,
    );
    if (bytes == null || bytes.isEmpty) {
      throw DubbingNetworkFailure('Edge-TTS returned empty audio for ${segment.id}.');
    }

    await Directory(outputDir).create(recursive: true);
    final outPath = '$outputDir/${segment.id}_${character.id}.mp3';
    await File(outPath).writeAsBytes(bytes, flush: true);
    return outPath;
  }
}
