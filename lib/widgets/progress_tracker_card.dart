import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/translation_model.dart';
import '../providers/translation_provider.dart';
import '../theme/app_theme.dart';
import 'liquid_glass.dart';

class ProgressTrackerCard extends StatelessWidget {
  const ProgressTrackerCard({super.key});

  Future<void> _handleExportVideo(BuildContext context) async {
    final provider = Provider.of<TranslationProvider>(context, listen: false);
    try {
      final res = await provider.exportVideo();
      if (res != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Saved to Gallery: ${res.displayLocation ?? res.filePath}'),
            backgroundColor: AppTheme.accentSuccess,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Export error: $e'),
            backgroundColor: AppTheme.accentError,
          ),
        );
      }
    }
  }

  Future<void> _handleExportSrt(BuildContext context) async {
    final provider = Provider.of<TranslationProvider>(context, listen: false);
    try {
      final res = await provider.exportSrt();
      if (res != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('SRT saved: ${res.displayLocation ?? res.filePath}'),
            backgroundColor: AppTheme.secondary,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('SRT error: $e'),
            backgroundColor: AppTheme.accentError,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<TranslationProvider>(context);

    if (provider.status == AppStateStatus.idle &&
        provider.steps.every((s) => s.status == TranslationStepStatus.pending)) {
      return const SizedBox.shrink();
    }

    return LiquidGlassCard(
      borderRadius: 24,
      padding: const EdgeInsets.all(18),
      rimColor: provider.isProcessing
          ? AppTheme.primary
          : (provider.status == AppStateStatus.completed ? AppTheme.accentSuccess : Colors.white),
      glowing: provider.isProcessing,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (provider.isProcessing)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(AppTheme.primary),
                  ),
                )
              else if (provider.status == AppStateStatus.completed)
                const Icon(Icons.check_circle_rounded, color: AppTheme.accentSuccess, size: 20)
              else if (provider.status == AppStateStatus.error)
                const Icon(Icons.error_outline_rounded, color: AppTheme.accentError, size: 20)
              else
                const Icon(Icons.hourglass_empty, color: AppTheme.textMuted, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  provider.isProcessing
                      ? (provider.statusMessage.isNotEmpty ? provider.statusMessage : 'Processing...')
                      : provider.status == AppStateStatus.completed
                          ? 'Translation Ready'
                          : provider.status == AppStateStatus.error
                              ? 'Pipeline Error'
                              : 'Processing Status',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${(provider.overallProgress * 100).toInt()}%',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: provider.overallProgress,
              minHeight: 7,
              backgroundColor: AppTheme.surfaceElevated,
              valueColor: AlwaysStoppedAnimation<Color>(
                provider.status == AppStateStatus.error ? AppTheme.accentError : AppTheme.primary,
              ),
            ),
          ),
          const SizedBox(height: 14),
          ...provider.steps.map((step) => _buildStepRow(step)),

          if (provider.status == AppStateStatus.error && provider.errorMessage != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.accentError.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.accentError.withValues(alpha: 0.35)),
              ),
              child: Text(
                provider.errorMessage!,
                style: const TextStyle(color: AppTheme.accentError, fontSize: 12),
              ),
            ),
          ],

          if (provider.status == AppStateStatus.completed && provider.result != null) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.surfaceElevated,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.surfaceBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${provider.result!.segments.length} segments'
                    '${provider.voiceResult != null ? ' • ${provider.voiceResult!.synthesizedCount}/${provider.voiceResult!.totalCount} voiced' : ''}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.accentSuccess,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    provider.result!.translatedText,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, color: AppTheme.textPrimary),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: provider.isExporting ? null : AppTheme.brandGradient,
                      color: provider.isExporting ? AppTheme.surfaceElevated : null,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                      ),
                      onPressed: provider.isExporting ? null : () => _handleExportVideo(context),
                      icon: provider.isExporting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.movie_creation_rounded, size: 18),
                      label: Text(provider.isExporting ? 'Rendering...' : 'Export MP4'),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: provider.isExporting ? null : () => _handleExportSrt(context),
                    icon: const Icon(Icons.subtitles_outlined, size: 18),
                    label: const Text('Export SRT'),
                  ),
                ),
              ],
            ),
            if (provider.lastExportResult != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppTheme.accentSuccess.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.accentSuccess.withValues(alpha: 0.35)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle, size: 16, color: AppTheme.accentSuccess),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        provider.lastExportResult!.displayLocation ?? provider.lastExportResult!.filePath,
                        style: const TextStyle(fontSize: 11, color: AppTheme.textPrimary),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.share_rounded, size: 18, color: AppTheme.primary),
                      onPressed: () {
                        SharePlus.instance.share(
                          ShareParams(files: [XFile(provider.lastExportResult!.filePath)]),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildStepRow(ProcessingStep step) {
    IconData icon;
    Color color;
    switch (step.status) {
      case TranslationStepStatus.completed:
        icon = Icons.check_circle_rounded;
        color = AppTheme.accentSuccess;
        break;
      case TranslationStepStatus.processing:
        icon = Icons.radar_rounded;
        color = AppTheme.primary;
        break;
      case TranslationStepStatus.failed:
        icon = Icons.error_rounded;
        color = AppTheme.accentError;
        break;
      case TranslationStepStatus.pending:
        icon = Icons.radio_button_unchecked_rounded;
        color = AppTheme.textMuted;
        break;
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  step.title,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: step.status == TranslationStepStatus.pending
                        ? AppTheme.textMuted
                        : AppTheme.textPrimary,
                  ),
                ),
                Text(
                  step.description,
                  style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
