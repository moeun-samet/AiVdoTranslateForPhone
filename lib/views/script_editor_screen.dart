import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/translation_model.dart';
import '../providers/translation_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/script_editor/capcut_timeline.dart';
import '../widgets/script_editor/capcut_toolbar.dart';
import '../widgets/script_editor/capcut_video_preview.dart';
import '../widgets/script_editor/clip_edit_sheet.dart';

class ScriptEditorScreen extends StatefulWidget {
  const ScriptEditorScreen({super.key});

  @override
  State<ScriptEditorScreen> createState() => _ScriptEditorScreenState();
}

class _ScriptEditorScreenState extends State<ScriptEditorScreen> {
  String _genderFilter = 'ALL'; // ALL, M, F
  double _playheadSec = 0.0;
  bool _isScrubbing = false;
  int? _selectedClipIndex;
  bool _regeneratingClip = false;

  double _resolveDurationSec(TranslationProvider provider, List<TimedSegment> segs) {
    final probeDur = provider.probeInfo?.durationSec ?? 0.0;
    if (probeDur > 0) return probeDur;
    if (segs.isNotEmpty) {
      return segs.map((s) => s.end).reduce((a, b) => a > b ? a : b) + 2.0;
    }
    return 30.0;
  }

  TimedSegment? _selectedSegment(List<TimedSegment> segs) {
    final idx = _selectedClipIndex;
    if (idx == null || idx < 0 || idx >= segs.length) return null;
    return segs[idx];
  }

  void _openClipSheet(BuildContext context, TranslationProvider provider, TimedSegment seg) {
    final allSegs = provider.result?.segments ?? const <TimedSegment>[];
    final maxDur = _resolveDurationSec(provider, allSegs);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ClipEditSheet(
        segment: seg,
        maxDurationSec: maxDur,
        onRegenerateTts: (idx) async {
          final ok = await provider.regenerateSegmentTts(idx);
          if (context.mounted) {
            showLiquidToast(
              context,
              ok
                  ? provider.tr('Clip voice regenerated!', 'បានបង្កើតសំឡេងឈុតឡើងវិញ!')
                  : provider.tr('Failed to regenerate clip voice.', 'បរាជ័យក្នុងការបង្កើតសំឡេងឡើងវិញ'),
              isError: !ok,
            );
          }
          return ok;
        },
        onSave: (updated) {
          provider.updateSegment(seg.index, updated);
        },
      ),
    );
  }

  Future<void> _handleImportSrt(BuildContext context, TranslationProvider provider) async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['srt', 'txt'],
    );
    if (res != null && res.files.single.path != null) {
      final count = await provider.importSrtFile(
        res.files.single.path!,
        res.files.single.name,
      );
      if (context.mounted) {
        showLiquidToast(
          context,
          provider.tr('Imported $count SRT lines', 'បាននាំចូល $count បន្ទាត់ .SRT'),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<TranslationProvider>(context);
    final allSegments = provider.result?.segments ?? const <TimedSegment>[];
    final totalDurationSec = _resolveDurationSec(provider, allSegments);
    final selectedSeg = _selectedSegment(allSegments);
    final previewPath = provider.previewVideoPath ?? provider.selectedVideo?.path;
    final screenH = MediaQuery.of(context).size.height;
    final previewHeight = (screenH * 0.30).clamp(168.0, 260.0);

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 96),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Compact Top Bar: Title on left, Export MP4 + More menu on right
          Row(
            children: [
              Expanded(
                child: Text(
                  provider.tr('Script Studio', 'កាត់តស្គ្រីប & សំឡេង'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                    color: Theme.of(context).brightness == Brightness.light
                        ? const Color(0xFF0F172A)
                        : AppTheme.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _CompactExportButton(
                label: provider.isExporting
                    ? provider.tr('Exporting...', 'កំពុងនាំចេញ...')
                    : provider.tr('Export MP4', 'នាំចេញ MP4'),
                onTap: (provider.result == null || provider.isExporting)
                    ? null
                    : () async {
                        final res = await provider.exportVideo();
                        if (!context.mounted) return;
                        if (res != null && res.isSuccess) {
                          showLiquidToast(
                            context,
                            provider.tr(
                              'Video exported to Gallery successfully!',
                              'បាននាំចេញវីដេអូទៅ Gallery ជោគជ័យ!',
                            ),
                          );
                        }
                      },
              ),
              const SizedBox(width: 4),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert_rounded),
                color: AppTheme.surface,
                onSelected: (value) async {
                  switch (value) {
                    case 'import_srt':
                      await _handleImportSrt(context, provider);
                      break;
                    case 'save_srt':
                      await provider.exportSrt();
                      if (context.mounted) {
                        showLiquidToast(
                          context,
                          provider.tr('Saved .SRT subtitle file!', 'បានរក្សាទុកឯកសារ .SRT!'),
                        );
                      }
                      break;
                    case 'sync_voice':
                      await provider.updateSettings(
                        provider.settings.copyWith(
                          enableSyncVoice: !provider.settings.enableSyncVoice,
                        ),
                      );
                      break;
                    case 'reset':
                      setState(() => _selectedClipIndex = null);
                      provider.reset();
                      break;
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'import_srt',
                    enabled: !provider.isProcessing,
                    child: Text(provider.tr('Import .SRT', 'នាំចូល .SRT')),
                  ),
                  PopupMenuItem(
                    value: 'save_srt',
                    enabled: provider.result != null,
                    child: Text(provider.tr('Save .SRT', 'រក្សាទុក .SRT')),
                  ),
                  PopupMenuItem(
                    value: 'sync_voice',
                    enabled: !provider.isProcessing,
                    child: Text(
                      provider.settings.enableSyncVoice
                          ? provider.tr('Sync Voice: ON', 'Sync Voice: បើក')
                          : provider.tr('Sync Voice: OFF', 'Sync Voice: បិទ'),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'reset',
                    enabled: provider.result != null,
                    child: Text(provider.tr('Reset Script', 'កំណត់ឡើងវិញ')),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),

          // 2. Video Preview Area (~30-32% screen height)
          SizedBox(
            height: previewHeight,
            child: CapCutVideoPreview(
              videoPath: previewPath,
              totalDurationSec: totalDurationSec,
              playheadSec: _playheadSec,
              isSeekingFromTimeline: _isScrubbing,
              segments: allSegments,
              emptyLabel: provider.tr(
                'Select a video in Studio to preview & edit timeline',
                'ជ្រើសរើសវីដេអូក្នុង Studio ដើម្បីមើល និងកាត់ត',
              ),
              onPlaybackPositionChanged: (sec) {
                if (mounted && !_isScrubbing) {
                  setState(() => _playheadSec = sec.clamp(0.0, totalDurationSec));
                }
              },
            ),
          ),
          const SizedBox(height: 10),

          // 3. Interactive CapCut-Style Timeline + Filter Chips
          Expanded(
            child: CapCutTimeline(
              segments: allSegments,
              totalDurationSec: totalDurationSec,
              playheadSec: _playheadSec,
              selectedIndex: _selectedClipIndex,
              genderFilter: _genderFilter,
              onFilterChanged: (f) => setState(() => _genderFilter = f),
              onScrubChanged: (sec) => setState(() => _playheadSec = sec),
              onScrubStateChanged: (scrubbing) => setState(() => _isScrubbing = scrubbing),
              onClipTapped: (seg) {
                setState(() {
                  _selectedClipIndex = seg.index;
                  _playheadSec = seg.start;
                });
                _openClipSheet(context, provider, seg);
              },
              onClipMoved: (index, newStart, newEnd) {
                if (index >= 0 && index < allSegments.length) {
                  final seg = allSegments[index];
                  provider.updateSegment(
                    index,
                    seg.copyWith(start: newStart, end: newEnd),
                  );
                }
              },
              emptyTimelineLabel: provider.tr(
                'No voice clips yet. Tap Auto Dub or + Add Voice below.',
                'មិនទាន់មានឈុតសំឡេងទេ។ ចុច Auto Dub ឬ + Add Voice ខាងក្រោម។',
              ),
              allLabel: provider.tr('All', 'ទាំងអស់'),
              pisethLabel: 'Piseth',
              sreymomLabel: 'Sreymom',
            ),
          ),
          const SizedBox(height: 8),

          // 4. Bottom Contextual Toolbar
          CapCutToolbar(
            isProcessing: provider.isProcessing,
            hasVideo: provider.selectedVideo != null,
            hasSelectedClip: selectedSeg != null,
            isRegeneratingClip: _regeneratingClip,
            autoDubLabel: provider.isProcessing
                ? provider.tr('Scanning...', 'កំពុងស្កេន...')
                : provider.tr('Auto Dub', 'បញ្ចូល AI'),
            addVoiceLabel: provider.tr('+ Add Voice', '+ បន្ថែមសំឡេង'),
            editTextLabel: provider.tr('Edit Text', 'កែអត្ថបទ'),
            switchVoiceLabel: provider.tr('Switch Voice', 'ប្ដូរសំឡេង'),
            regenerateLabel: provider.tr('Regenerate', 'បង្កើតឡើងវិញ'),
            deleteLabel: provider.tr('Delete', 'លុប'),
            onAutoDub: () async {
              await provider.startTranslation();
              if (!context.mounted) return;
              if (provider.status == AppStateStatus.error &&
                  (provider.errorMessage ?? '').isNotEmpty) {
                showLiquidToast(context, provider.errorMessage!, isError: true);
              }
            },
            onAddVoice: () {
              final insertedIdx = provider.addSegmentAt(
                _playheadSec,
                translatedText: provider.tr('បន្ថែមអត្ថបទ...', 'បន្ថែមអត្ថបទ...'),
                gender: TimedSegment.normalizeGender(provider.selectedVoice.gender),
              );
              setState(() => _selectedClipIndex = insertedIdx);
              final segs = provider.result?.segments ?? const <TimedSegment>[];
              if (insertedIdx >= 0 && insertedIdx < segs.length) {
                _openClipSheet(context, provider, segs[insertedIdx]);
              }
            },
            onEditText: selectedSeg == null
                ? null
                : () => _openClipSheet(context, provider, selectedSeg),
            onSwitchVoice: selectedSeg == null
                ? null
                : () {
                    final nextG = selectedSeg.gender == 'M' ? 'F' : 'M';
                    provider.updateSegment(
                      selectedSeg.index,
                      selectedSeg.copyWith(gender: nextG),
                    );
                  },
            onRegenerate: selectedSeg == null
                ? null
                : () async {
                    setState(() => _regeneratingClip = true);
                    final ok = await provider.regenerateSegmentTts(selectedSeg.index);
                    if (!context.mounted) return;
                    setState(() => _regeneratingClip = false);
                    showLiquidToast(
                      context,
                      ok
                          ? provider.tr('Clip voice regenerated!', 'បានបង្កើតសំឡេងឈុតឡើងវិញ!')
                          : provider.tr('Failed to regenerate clip.', 'បរាជ័យក្នុងការបង្កើតសំឡេង'),
                      isError: !ok,
                    );
                  },
            onDelete: selectedSeg == null
                ? null
                : () {
                    provider.deleteSegment(selectedSeg.index);
                    setState(() => _selectedClipIndex = null);
                  },
          ),
        ],
      ),
    );
  }
}

class _CompactExportButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;

  const _CompactExportButton({required this.label, this.onTap});

  @override
  Widget build(BuildContext context) {
    final disabled = onTap == null;
    return Opacity(
      opacity: disabled ? 0.50 : 1.0,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Ink(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
            decoration: BoxDecoration(
              gradient: AppTheme.exportGradient,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
            ),
            child: Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
