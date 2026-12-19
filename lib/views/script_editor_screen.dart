import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/translation_model.dart';
import '../providers/translation_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/liquid_glass.dart';

class ScriptEditorScreen extends StatefulWidget {
  const ScriptEditorScreen({super.key});

  @override
  State<ScriptEditorScreen> createState() => _ScriptEditorScreenState();
}

class _ScriptEditorScreenState extends State<ScriptEditorScreen> {
  final _searchCtrl = TextEditingController();
  String _query = '';
  String _genderFilter = 'ALL'; // ALL, M, F

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _fmt(double sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toStringAsFixed(1).padLeft(4, '0');
    return '$m:$s';
  }

  void _editSegmentDialog(BuildContext context, TranslationProvider provider, TimedSegment seg) {
    final ctrl = TextEditingController(text: seg.translatedText);
    String gender = seg.gender;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          backgroundColor: AppTheme.surface,
          title: Text(
            'Segment #${seg.index + 1} (${_fmt(seg.start)} - ${_fmt(seg.end)})',
            style: const TextStyle(fontSize: 15),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(seg.text, style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
              const SizedBox(height: 10),
              TextField(
                controller: ctrl,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Translated Dialogue'),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Speaker Gender:', style: TextStyle(fontSize: 12)),
                  ChoiceChip(
                    label: const Text('Female'),
                    selected: gender == 'F',
                    onSelected: (_) => setState(() => gender = 'F'),
                  ),
                  ChoiceChip(
                    label: const Text('Male'),
                    selected: gender == 'M',
                    onSelected: (_) => setState(() => gender = 'M'),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                provider.updateSegment(
                  seg.index,
                  seg.copyWith(translatedText: ctrl.text.trim(), gender: gender),
                );
                Navigator.pop(ctx);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _gridActionButton({
    required String label,
    required VoidCallback? onTap,
    Gradient? gradient,
    bool active = false,
  }) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final disabled = onTap == null;
    final textColor = gradient != null
        ? Colors.white.withValues(alpha: disabled ? 0.78 : 1.0)
        : (disabled
            ? (isLight ? Colors.black38 : Colors.white54)
            : (isLight ? const Color(0xFF0F172A) : Colors.white));

    return Expanded(
      child: Opacity(
        opacity: (gradient != null && disabled) ? 0.62 : 1.0,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: Ink(
              height: 44,
              decoration: BoxDecoration(
                gradient: gradient,
                color: gradient == null
                    ? (active
                        ? AppTheme.studioIndigo.withValues(alpha: 0.28)
                        : (isLight
                            ? Colors.white.withValues(alpha: 0.75)
                            : Colors.white.withValues(alpha: 0.08)))
                    : null,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: gradient != null
                      ? Colors.white.withValues(alpha: 0.28)
                      : (active
                          ? AppTheme.studioIndigo
                          : (isLight
                              ? Colors.black.withValues(alpha: 0.12)
                              : Colors.white.withValues(alpha: 0.16))),
                ),
              ),
              child: Center(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: textColor,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<TranslationProvider>(context);
    final allSegments = provider.result?.segments ?? const <TimedSegment>[];

    final filtered = allSegments.where((seg) {
      if (_genderFilter != 'ALL' && seg.gender != _genderFilter) return false;
      if (_query.isNotEmpty) {
        final q = _query.toLowerCase();
        return seg.translatedText.toLowerCase().contains(q) || seg.text.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 108),
      children: [
        // 2x3 Quick Action Grid (matching Studio Script layout)
        Row(
          children: [
            _gridActionButton(
              label: provider.isProcessing
                  ? provider.tr('Scanning...', 'កំពុងស្កេន...')
                  : provider.tr('Auto AI Dub', 'បញ្ចូលសំឡេង AI'),
              gradient: AppTheme.brandGradient,
              onTap: (provider.selectedVideo == null || provider.isProcessing)
                  ? null
                  : () async {
                      await provider.startTranslation();
                      if (!context.mounted) return;
                      if (provider.status == AppStateStatus.error &&
                          (provider.errorMessage ?? '').isNotEmpty) {
                        showLiquidToast(context, provider.errorMessage!, isError: true);
                      }
                    },
            ),
            const SizedBox(width: 8),
            _gridActionButton(
              label: provider.isExporting
                  ? provider.tr('Exporting...', 'កំពុងនាំចេញ...')
                  : provider.tr('Export MP4', 'នាំចេញ MP4'),
              gradient: AppTheme.exportGradient,
              onTap: (provider.result == null || provider.isExporting)
                  ? null
                  : () => provider.exportVideo(),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _gridActionButton(
              label: provider.tr('Import .SRT', 'នាំចូល .SRT'),
              onTap: provider.isProcessing
                  ? null
                  : () async {
                      final res = await FilePicker.platform.pickFiles(
                        type: FileType.custom,
                        allowedExtensions: ['srt', 'txt'],
                      );
                      if (res != null && res.files.single.path != null) {
                        await provider.importSrtFile(res.files.single.path!, res.files.single.name);
                      }
                    },
            ),
            const SizedBox(width: 8),
            _gridActionButton(
              label: provider.tr('Save .SRT', 'រក្សាទុក .SRT'),
              onTap: provider.result == null ? null : () => provider.exportSrt(),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _gridActionButton(
              label: provider.settings.enableSyncVoice
                  ? provider.tr('Sync Voice: ON', 'Sync Voice: បើក')
                  : provider.tr('Sync Voice: OFF', 'Sync Voice: បិទ'),
              active: provider.settings.enableSyncVoice,
              onTap: provider.isProcessing
                  ? null
                  : () => provider.updateSettings(
                        provider.settings.copyWith(enableSyncVoice: !provider.settings.enableSyncVoice),
                      ),
            ),
            const SizedBox(width: 8),
            _gridActionButton(
              label: provider.tr('Reset Script', 'កំណត់ឡើងវិញ'),
              onTap: provider.result == null ? null : provider.reset,
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Search input
        TextField(
          controller: _searchCtrl,
          onChanged: (v) => setState(() => _query = v.trim()),
          decoration: InputDecoration(
            hintText: provider.tr('Search Khmer text...', 'ស្វែងរកអត្ថបទខ្មែរ...'),
            prefixIcon: const Icon(Icons.search, size: 18, color: AppTheme.textMuted),
            suffixIcon: _query.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.clear, size: 16),
                    onPressed: () {
                      _searchCtrl.clear();
                      setState(() => _query = '');
                    },
                  )
                : null,
            isDense: true,
          ),
          style: const TextStyle(fontSize: 13),
        ),
        if (provider.result != null && provider.result!.attributionSource.isNotEmpty) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: provider.result!.attributionSource.contains('GTX')
                    ? Colors.amber.withValues(alpha: 0.16)
                    : AppTheme.accentSuccess.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '♂ ${provider.result!.segments.where((s) => TimedSegment.normalizeGender(s.gender) == 'M').length}  •  '
                '♀ ${provider.result!.segments.where((s) => TimedSegment.normalizeGender(s.gender) == 'F').length}  •  '
                '${provider.result!.attributionSource}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: provider.result!.attributionSource.contains('GTX')
                      ? Colors.amber.shade300
                      : AppTheme.accentSuccess,
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 10),

        // Filter Pills: All | Piseth | Sreymom
        Row(
          children: [
            _filterPill(provider.tr('All', 'ទាំងអស់'), 'ALL'),
            const SizedBox(width: 8),
            _filterPill(provider.tr('♂ Piseth', '♂ ពិសិដ្ឋ'), 'M'),
            const SizedBox(width: 8),
            _filterPill(provider.tr('♀ Sreymom', '♀ ស្រីមុំ'), 'F'),
          ],
        ),
        const SizedBox(height: 12),

        if (filtered.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 20),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.surfaceBorder),
            ),
            child: Column(
              children: [
                Icon(
                  allSegments.isEmpty ? Icons.subtitles_off_outlined : Icons.search_off_rounded,
                  size: 38,
                  color: AppTheme.textMuted,
                ),
                const SizedBox(height: 10),
                Text(
                  allSegments.isEmpty
                      ? 'No Khmer lines yet. Tap "Auto AI Dub" or "Start AI Translation" in Studio or Import an .SRT file.'
                      : 'No matching segments found.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13, color: AppTheme.textSecondary),
                ),
              ],
            ),
          )
        else
          ...filtered.map((seg) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: InkWell(
                onTap: () => _editSegmentDialog(context, provider, seg),
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.surfaceBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppTheme.studioIndigo.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '#${seg.index + 1} • ${_fmt(seg.start)} → ${_fmt(seg.end)}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.primary,
                              ),
                            ),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: (seg.gender == 'M' ? AppTheme.secondary : AppTheme.studioPink)
                                  .withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              seg.gender == 'M' ? '♂ Male' : '♀ Female',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: seg.gender == 'M' ? AppTheme.secondary : AppTheme.studioPink,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        seg.text,
                        style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        seg.translatedText,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _filterPill(String label, String value) {
    final active = _genderFilter == value;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _genderFilter = value),
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: active ? AppTheme.studioIndigo : AppTheme.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: active ? AppTheme.studioIndigo : AppTheme.surfaceBorder,
            ),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: active ? Colors.white : AppTheme.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
