import 'dart:convert';
import '../models/character_profile.dart';
import '../models/character_registry.dart';
import '../models/dialogue_segment.dart';
import '../models/dubbing_failure.dart';

/// Bundle returned when importing a dubbing project JSON file.
class DubbingProjectBundle {
  final CharacterRegistry registry;
  final List<DialogueSegment> segments;

  const DubbingProjectBundle({
    required this.registry,
    required this.segments,
  });
}

/// Handles JSON & SRT import/export compatible with desktop/mobile dubbing pipelines.
class DubbingExportService {
  const DubbingExportService();

  /// Exports [registry] and [segments] as formatted JSON for the dubbing audio worker.
  String exportToJson({
    required CharacterRegistry registry,
    required List<DialogueSegment> segments,
  }) {
    const encoder = JsonEncoder.withIndent('  ');
    return encoder.convert({
      'schema_version': 1,
      'characters': registry.toJsonList(),
      'segments': segments.map((s) => s.toJson()).toList(growable: false),
    });
  }

  /// Imports a previously exported dubbing project JSON string.
  DubbingProjectBundle importFromJson(String rawJson) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(rawJson);
    } on FormatException catch (e) {
      throw MalformedJsonFailure(
        'Invalid dubbing project JSON.',
        rawPayload: rawJson,
        cause: e,
      );
    }

    if (decoded is! Map<String, dynamic>) {
      throw MalformedJsonFailure(
        'Dubbing project JSON root must be an object.',
        rawPayload: rawJson,
      );
    }

    final rawChars = decoded['characters'];
    final rawSegs = decoded['segments'];
    if (rawChars is! List || rawSegs is! List) {
      throw MalformedJsonFailure(
        'Dubbing project JSON must contain "characters" and "segments" lists.',
        rawPayload: rawJson,
      );
    }

    final registry = CharacterRegistry.fromJsonList(rawChars);
    final segments = rawSegs
        .whereType<Map<String, dynamic>>()
        .map(DialogueSegment.fromJson)
        .toList();

    return DubbingProjectBundle(registry: registry, segments: segments);
  }

  /// Exports [segments] to standard SubRip (`.srt`) format using Khmer text when available.
  String exportToSrt(List<DialogueSegment> segments, {bool includeCharacterTag = false}) {
    final buf = StringBuffer();
    for (int i = 0; i < segments.length; i++) {
      final seg = segments[i];
      final text = seg.translatedKhmerText.trim().isNotEmpty
          ? seg.translatedKhmerText.trim()
          : seg.sourceText.trim();
      if (text.isEmpty) continue;

      buf.writeln(i + 1);
      buf.writeln('${_formatSrtMs(seg.startMs)} --> ${_formatSrtMs(seg.endMs)}');
      if (includeCharacterTag) {
        buf.writeln('[${seg.characterId}:${seg.gender.wireValue}] $text');
      } else {
        buf.writeln(text);
      }
      buf.writeln();
    }
    return buf.toString().trimRight();
  }

  /// Imports an `.srt` file into [DialogueSegment]s (supports optional `[C1:male]` prefix).
  List<DialogueSegment> importFromSrt(String srtContent) {
    final blocks = srtContent.replaceAll('\r\n', '\n').trim().split(RegExp(r'\n\s*\n'));
    final out = <DialogueSegment>[];
    final timePattern = RegExp(
      r'(\d{2}):(\d{2}):(\d{2})[,.](\d{3})\s*-->\s*(\d{2}):(\d{2}):(\d{2})[,.](\d{3})',
    );
    final tagPattern = RegExp(r'^\[([^:\]]+):([^\]]+)\]\s*(.*)$', dotAll: true);

    for (final block in blocks) {
      final lines = block.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
      if (lines.length < 2) continue;

      int timeLineIdx = lines.indexWhere((l) => timePattern.hasMatch(l));
      if (timeLineIdx == -1) continue;

      final match = timePattern.firstMatch(lines[timeLineIdx])!;
      final startMs = _toMs(match.group(1)!, match.group(2)!, match.group(3)!, match.group(4)!);
      final endMs = _toMs(match.group(5)!, match.group(6)!, match.group(7)!, match.group(8)!);
      if (endMs <= startMs) continue;

      var body = lines.sublist(timeLineIdx + 1).join('\n').trim();
      var charId = CharacterRegistry.narratorId;
      var gender = CharacterGender.unknown;

      final tagMatch = tagPattern.firstMatch(body);
      if (tagMatch != null) {
        charId = tagMatch.group(1)!.trim();
        gender = CharacterGender.fromWire(tagMatch.group(2));
        body = tagMatch.group(3)!.trim();
      }

      out.add(
        DialogueSegment(
          id: 'seg_${out.length + 1}',
          startMs: startMs,
          endMs: endMs,
          speakerLabel: charId,
          characterId: charId,
          gender: gender,
          sourceText: body,
          translatedKhmerText: body,
          confidence: 1.0,
          needsReview: false,
        ),
      );
    }

    if (out.isEmpty) {
      throw const InvalidSegmentsFailure('No valid SRT cues found in imported content.');
    }
    return out;
  }

  String _formatSrtMs(int ms) {
    final safe = ms < 0 ? 0 : ms;
    final h = safe ~/ 3600000;
    final m = (safe % 3600000) ~/ 60000;
    final s = (safe % 60000) ~/ 1000;
    final rem = safe % 1000;
    return '${h.toString().padLeft(2, '0')}:'
        '${m.toString().padLeft(2, '0')}:'
        '${s.toString().padLeft(2, '0')},'
        '${rem.toString().padLeft(3, '0')}';
  }

  int _toMs(String h, String m, String s, String ms) {
    return int.parse(h) * 3600000 +
        int.parse(m) * 60000 +
        int.parse(s) * 1000 +
        int.parse(ms);
  }
}
