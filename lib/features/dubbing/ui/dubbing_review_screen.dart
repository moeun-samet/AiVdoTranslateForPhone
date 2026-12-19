import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../models/character_profile.dart';
import '../models/character_registry.dart';
import '../models/dialogue_segment.dart';
import '../models/dubbing_failure.dart';
import '../services/dubbing_export_service.dart';
import '../services/speaker_lock_engine.dart';

/// Windows 11 Desktop & Mobile Review/Override Screen for Character-Aware Khmer Dubbing.
/// Allows editors to inspect timestamps, confidence badges, Khmer dialogue, reassign
/// [CharacterProfile]s, lock characters across the entire story, and import/export JSON/SRT.
class DubbingReviewScreen extends StatefulWidget {
  final CharacterRegistry registry;
  final List<DialogueSegment> initialSegments;
  final ValueChanged<List<DialogueSegment>>? onSegmentsChanged;
  final DubbingExportService exportService;
  final SpeakerLockEngine lockEngine;

  const DubbingReviewScreen({
    super.key,
    required this.registry,
    required this.initialSegments,
    this.onSegmentsChanged,
    this.exportService = const DubbingExportService(),
    this.lockEngine = const SpeakerLockEngine(),
  });

  @override
  State<DubbingReviewScreen> createState() => _DubbingReviewScreenState();
}

class _DubbingReviewScreenState extends State<DubbingReviewScreen> {
  late CharacterRegistry _registry;
  late List<DialogueSegment> _segments;
  bool _onlyNeedsReview = false;

  static const List<String> _khmerFallbacks = [
    'Noto Sans Khmer',
    'Khmer OS Battambang',
    'Khmer OS Siemreap',
    'Leelawadee UI',
  ];

  TextStyle _khmerTextStyle({
    double fontSize = 15,
    FontWeight fontWeight = FontWeight.w500,
    Color? color,
  }) {
    return GoogleFonts.notoSansKhmer(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: 1.55,
    ).copyWith(fontFamilyFallback: _khmerFallbacks);
  }

  @override
  void initState() {
    super.initState();
    _registry = widget.registry;
    _registry.ensureNarrator();
    _segments = List<DialogueSegment>.from(widget.initialSegments);
  }

  void _notifyChanged() {
    widget.onSegmentsChanged?.call(List<DialogueSegment>.unmodifiable(_segments));
  }

  void _assignCharacter(int segIndex, String newCharId) {
    final profile = _registry.getById(newCharId);
    if (profile == null) return;
    setState(() {
      _segments[segIndex] = _segments[segIndex].copyWith(
        characterId: profile.id,
        gender: profile.gender,
        needsReview: false,
      );
    });
    _notifyChanged();
  }

  void _lockCharacterAcrossStory(String characterId) {
    final existing = _registry.getById(characterId);
    if (existing == null) return;

    final nextLocked = !existing.locked;
    setState(() {
      final updated = _registry.setLocked(characterId, nextLocked)!;
      for (int i = 0; i < _segments.length; i++) {
        if (_segments[i].characterId == characterId) {
          _segments[i] = _segments[i].copyWith(
            gender: updated.gender,
            needsReview: nextLocked ? false : _segments[i].needsReview,
          );
        }
      }
      _segments = widget.lockEngine.stabilize(
        segments: _segments,
        registry: _registry,
      );
    });
    _notifyChanged();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          nextLocked
              ? 'បានចាក់សោតួអង្គ ${existing.name} (${existing.gender.khmerLabel}) ពេញរឿង!'
              : 'បានដោះសោតួអង្គ ${existing.name}!',
          style: _khmerTextStyle(fontSize: 13),
        ),
      ),
    );
  }

  Future<void> _editSegmentText(int segIndex) async {
    final seg = _segments[segIndex];
    final controller = TextEditingController(text: seg.translatedKhmerText);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'កែសម្រួលអត្ថបទខ្មែរ (${_formatMs(seg.startMs)})',
          style: _khmerTextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        content: SizedBox(
          width: 480,
          child: TextField(
            controller: controller,
            maxLines: 4,
            style: _khmerTextStyle(fontSize: 15),
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              labelText: 'Khmer Dubbing Text',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (saved != null && saved.isNotEmpty) {
      setState(() {
        _segments[segIndex] = seg.copyWith(
          translatedKhmerText: saved,
          needsReview: false,
        );
      });
      _notifyChanged();
    }
  }

  Future<void> _showExportDialog({required bool asSrt}) async {
    final payload = asSrt
        ? widget.exportService.exportToSrt(_segments, includeCharacterTag: true)
        : widget.exportService.exportToJson(registry: _registry, segments: _segments);

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(asSrt ? 'Export SRT' : 'Export Dubbing JSON'),
        content: SizedBox(
          width: 600,
          height: 360,
          child: SingleChildScrollView(
            child: SelectableText(
              payload,
              style: _khmerTextStyle(fontSize: 13),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: payload));
              if (ctx.mounted) {
                Navigator.pop(ctx);
              }
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(asSrt ? 'SRT copied!' : 'JSON copied!')),
              );
            },
            child: const Text('Copy to Clipboard'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _showImportDialog() async {
    final ctrl = TextEditingController();
    bool isSrt = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Import JSON / SRT'),
          content: SizedBox(
            width: 560,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('JSON Bundle')),
                    ButtonSegment(value: true, label: Text('SRT Subtitles')),
                  ],
                  selected: {isSrt},
                  onSelectionChanged: (s) => setDialogState(() => isSrt = s.first),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ctrl,
                  maxLines: 8,
                  style: _khmerTextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    hintText: isSrt ? 'Paste SRT content...' : 'Paste Dubbing JSON...',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                try {
                  if (isSrt) {
                    final imported = widget.exportService.importFromSrt(ctrl.text);
                    setState(() => _segments = imported);
                  } else {
                    final bundle = widget.exportService.importFromJson(ctrl.text);
                    setState(() {
                      _registry = bundle.registry;
                      _registry.ensureNarrator();
                      _segments = bundle.segments;
                    });
                  }
                  _notifyChanged();
                  Navigator.pop(ctx);
                } on DubbingFailure catch (e) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(e.message)),
                  );
                }
              },
              child: const Text('Import'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visibleIndices = <int>[];
    for (int i = 0; i < _segments.length; i++) {
      if (!_onlyNeedsReview || _segments[i].needsReview) {
        visibleIndices.add(i);
      }
    }

    final reviewCount = _segments.where((s) => s.needsReview).length;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'ពិនិត្យតួអង្គ និងសំឡេងខ្មែរ (Character Attribution)',
          style: _khmerTextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        actions: [
          FilterChip(
            label: Text('Needs Review ($reviewCount)'),
            selected: _onlyNeedsReview,
            onSelected: (v) => setState(() => _onlyNeedsReview = v),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Import JSON / SRT',
            icon: const Icon(Icons.file_open_outlined),
            onPressed: _showImportDialog,
          ),
          IconButton(
            tooltip: 'Export JSON',
            icon: const Icon(Icons.data_object),
            onPressed: () => _showExportDialog(asSrt: false),
          ),
          IconButton(
            tooltip: 'Export SRT',
            icon: const Icon(Icons.subtitles_outlined),
            onPressed: () => _showExportDialog(asSrt: true),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: visibleIndices.isEmpty
          ? Center(
              child: Text(
                'មិនមានជួរសន្ទនាត្រូវពិនិត្យទេ',
                style: _khmerTextStyle(fontSize: 15),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: visibleIndices.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, listPos) {
                final idx = visibleIndices[listPos];
                final seg = _segments[idx];
                final activeChar = _registry.getById(seg.characterId);
                final isLocked = activeChar?.locked ?? false;

                return Card(
                  elevation: seg.needsReview ? 2 : 0.5,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: seg.needsReview
                          ? Colors.amber.shade600
                          : Theme.of(context).dividerColor,
                      width: seg.needsReview ? 1.4 : 0.8,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Chip(
                              visualDensity: VisualDensity.compact,
                              label: Text(
                                '${_formatMs(seg.startMs)} → ${_formatMs(seg.endMs)}',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                            _GenderColorBadge(
                              gender: seg.gender,
                              characterId: seg.characterId,
                            ),
                            _ConfidenceBadge(
                              confidence: seg.confidence,
                              needsReview: seg.needsReview,
                            ),
                            DropdownButton<String>(
                              value: _registry.contains(seg.characterId)
                                  ? seg.characterId
                                  : CharacterRegistry.narratorId,
                              underline: const SizedBox.shrink(),
                              items: _registry.profiles.values.map((char) {
                                return DropdownMenuItem<String>(
                                  value: char.id,
                                  child: Text(
                                    '${char.name} (${char.gender.khmerLabel})',
                                    style: _khmerTextStyle(fontSize: 13),
                                  ),
                                );
                              }).toList(),
                              onChanged: (val) {
                                if (val != null) _assignCharacter(idx, val);
                              },
                            ),
                            OutlinedButton.icon(
                              onPressed: () => _lockCharacterAcrossStory(seg.characterId),
                              icon: Icon(
                                isLocked ? Icons.lock : Icons.lock_open,
                                size: 16,
                              ),
                              label: Text(
                                isLocked ? 'បានចាក់សោពេញរឿង' : 'ចាក់សោតួអង្គពេញរឿង',
                                style: _khmerTextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (seg.sourceText.isNotEmpty)
                          Text(
                            seg.sourceText,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        const SizedBox(height: 4),
                        InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: () => _editSegmentText(idx),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    seg.translatedKhmerText.isNotEmpty
                                        ? seg.translatedKhmerText
                                        : '(ចុចដើម្បីបញ្ចូលអត្ថបទខ្មែរ)',
                                    style: _khmerTextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                const Icon(Icons.edit_outlined, size: 16),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }

  String _formatMs(int ms) {
    final totalSec = ms ~/ 1000;
    final min = totalSec ~/ 60;
    final sec = totalSec % 60;
    final remMs = (ms % 1000) ~/ 10;
    return '${min.toString().padLeft(2, '0')}:'
        '${sec.toString().padLeft(2, '0')}.'
        '${remMs.toString().padLeft(2, '0')}';
  }
}

class _GenderColorBadge extends StatelessWidget {
  final CharacterGender gender;
  final String characterId;

  const _GenderColorBadge({
    required this.gender,
    required this.characterId,
  });

  @override
  Widget build(BuildContext context) {
    final Color color;
    final String icon;
    switch (gender) {
      case CharacterGender.male:
        color = Colors.blue.shade600;
        icon = '♂';
      case CharacterGender.female:
        color = Colors.pink.shade500;
        icon = '♀';
      case CharacterGender.narrator:
        color = Colors.teal.shade600;
        icon = '🎙️';
      case CharacterGender.unknown:
        color = Colors.grey.shade600;
        icon = '?';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        '$icon $characterId • ${gender.khmerLabel}',
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _ConfidenceBadge extends StatelessWidget {
  final double confidence;
  final bool needsReview;

  const _ConfidenceBadge({
    required this.confidence,
    required this.needsReview,
  });

  @override
  Widget build(BuildContext context) {
    final pct = (confidence * 100).round();
    final Color bg;
    final Color fg;
    if (needsReview || confidence < 0.70) {
      bg = Colors.red.withValues(alpha: 0.14);
      fg = Colors.red.shade700;
    } else if (confidence < 0.85) {
      bg = Colors.amber.withValues(alpha: 0.16);
      fg = Colors.amber.shade800;
    } else {
      bg = Colors.green.withValues(alpha: 0.14);
      fg = Colors.green.shade700;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        needsReview ? 'Review • $pct%' : '$pct%',
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}
