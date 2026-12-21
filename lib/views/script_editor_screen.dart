import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/translation_model.dart';
import '../providers/translation_provider.dart';
import '../services/ffmpeg_service.dart';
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
  final ValueNotifier<double> _playheadNotifier = ValueNotifier<double>(0.0);
  String _genderFilter = 'ALL'; // ALL, M, F
  bool _isScrubbing = false;
  int? _selectedClipIndex;
  bool _regeneratingClip = false;
  String? _thumbVideoPath;

  @override
  void dispose() {
    _playheadNotifier.dispose();
    super.dispose();
  }

  double _resolveDurationSec(TranslationProvider provider, List<TimedSegment> segs) {
    final probeDur = provider.probeInfo?.durationSec ?? 0.0;
    if (probeDur > 0) return probeDur;
    if (segs.isNotEmpty) {
      return segs.map((s) => s.end).reduce((a, b) => a > b ? a : b) + 2.0;
    }
    return 0.0;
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

  void _cycleFilter() {
    setState(() {
      if (_genderFilter == 'ALL') {
        _genderFilter = 'M';
      } else if (_genderFilter == 'M') {
        _genderFilter = 'F';
      } else {
        _genderFilter = 'ALL';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<TranslationProvider>(context);
    final allSegments = provider.result?.segments ?? const <TimedSegment>[];
    final totalDurationSec = _resolveDurationSec(provider, allSegments);
    final selectedSeg = _selectedSegment(allSegments);
    final previewPath = provider.previewVideoPath ?? provider.selectedVideo?.path;
    final selectedVideoPath = provider.selectedVideo?.path;
    if (selectedVideoPath != _thumbVideoPath) {
      FfmpegService.clearTimelineThumbnailsCache(_thumbVideoPath);
      _thumbVideoPath = selectedVideoPath;
    }
    final isLight = Theme.of(context).brightness == Brightness.light;
    final isMutedOriginal = provider.settings.vocalRemovalMode == 'mute_original';

    final filterLabel = _genderFilter == 'ALL'
        ? '${provider.tr('All', 'ទាំងអស់')} (${allSegments.length})'
        : (_genderFilter == 'M'
            ? 'Piseth (${allSegments.where((s) => s.gender == 'M').length})'
            : 'Sreymom (${allSegments.where((s) => s.gender == 'F').length})');

    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 2, 0, 88),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Compact CapCut Top Bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    provider.tr('Script Studio', 'កាត់តស្គ្រីប & សំឡេង'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      color: isLight ? const Color(0xFF0F172A) : AppTheme.textPrimary,
                    ),
                  ),
                ),
                // Compact Piseth/Sreymom quick filter pill
                GestureDetector(
                  onTap: _cycleFilter,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: Text(
                      filterLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: _genderFilter == 'M'
                            ? const Color(0xFF38BDF8)
                            : (_genderFilter == 'F'
                                ? AppTheme.studioPink
                                : AppTheme.textSecondary),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _CompactExportButton(
                  label: provider.isExporting
                      ? provider.tr('Exporting...', 'កំពុងនាំចេញ...')
                      : provider.tr('Export MP4', 'នាំចេញ'),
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
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert_rounded, size: 20),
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
          ),

          // 2. Pure-Black CapCut Video Preview + Transport Strip (~45% height)
          Expanded(
            child: CapCutVideoPreview(
              videoPath: previewPath,
              totalDurationSec: totalDurationSec,
              playheadNotifier: _playheadNotifier,
              isSeekingFromTimeline: _isScrubbing,
              segments: allSegments,
              emptyLabel: provider.tr(
                'Select a video in Studio to preview & edit timeline',
                'ជ្រើសរើសវីដេអូក្នុង Studio ដើម្បីមើល និងកាត់ត',
              ),
              trailingTransportWidget: selectedSeg != null
                  ? GestureDetector(
                      onTap: () => _openClipSheet(context, provider, selectedSeg),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.primary.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          'Clip #${selectedSeg.index + 1}',
                          style: const TextStyle(
                            color: AppTheme.primary,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    )
                  : null,
            ),
          ),

          // 3. Authentic 3-Track CapCut Timeline (Video + Audio Waveform + Orange Subtitle)
          SizedBox(
            height: 170,
            child: CapCutTimeline(
              segments: allSegments,
              videoPath: selectedVideoPath,
              totalDurationSec: totalDurationSec,
              playheadNotifier: _playheadNotifier,
              selectedIndex: _selectedClipIndex,
              genderFilter: _genderFilter,
              isMutedOriginal: isMutedOriginal,
              onToggleMuteOriginal: () {
                provider.updateSettings(
                  provider.settings.copyWith(
                    vocalRemovalMode: isMutedOriginal ? 'acoustic_suppress' : 'mute_original',
                  ),
                );
              },
              onAddVoiceTap: () {
                final insertedIdx = provider.addSegmentAt(
                  _playheadNotifier.value,
                  translatedText: provider.tr('បន្ថែមអត្ថបទ...', 'បន្ថែមអត្ថបទ...'),
                  gender: TimedSegment.normalizeGender(provider.selectedVoice.gender),
                );
                setState(() => _selectedClipIndex = insertedIdx);
                final segs = provider.result?.segments ?? const <TimedSegment>[];
                if (insertedIdx >= 0 && insertedIdx < segs.length) {
                  _openClipSheet(context, provider, segs[insertedIdx]);
                }
              },
              onScrubStateChanged: (scrubbing) => setState(() => _isScrubbing = scrubbing),
              onClipTapped: (seg) {
                setState(() => _selectedClipIndex = seg.index);
                _playheadNotifier.value = seg.start;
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
              emptyAudioHint: provider.tr('Extracted Audio / + Tap to add voice', 'សំឡេងដើម / + ចុចបន្ថែមសំឡេង'),
              emptyTextHint: provider.tr('Khmer Subtitles (Auto Dub)', 'អក្សរខ្មែរ (ចុច Auto Dub)'),
            ),
          ),
          const SizedBox(height: 6),

          // 4. Bottom Contextual Toolbar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: CapCutToolbar(
              isProcessing: provider.isProcessing,
              hasVideo: provider.selectedVideo != null,
              hasSelectedClip: selectedSeg != null,
              isRegeneratingClip: _regeneratingClip,
              autoDubLabel: provider.isProcessing
                  ? provider.tr('Scanning', 'កំពុងស្កេន')
                  : provider.tr('Auto Dub', 'បញ្ចូល AI'),
              addVoiceLabel: provider.tr('+ Voice', '+ សំឡេង'),
              editTextLabel: provider.tr('Edit', 'កែអត្ថបទ'),
              switchVoiceLabel: provider.tr('Voice', 'ប្ដូរសំឡេង'),
              regenerateLabel: provider.tr('Regen', 'បង្កើតថ្មី'),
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
                  _playheadNotifier.value,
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
          borderRadius: BorderRadius.circular(18),
          child: Ink(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
            decoration: BoxDecoration(
              color: AppTheme.primary,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Text(
              label,
              style: const TextStyle(
                color: Color(0xFF04101A),
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
