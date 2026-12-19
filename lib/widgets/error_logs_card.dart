import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/error_log_service.dart';
import '../theme/app_theme.dart';
import 'liquid_glass.dart';

/// Compact Liquid Glass viewer in Settings showing only the most recent error logs
/// with one-tap Copy & Clear buttons for fast troubleshooting.
class RecentErrorLogsCard extends StatelessWidget {
  final bool isKhmer;

  const RecentErrorLogsCard({super.key, this.isKhmer = false});

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final subColor = isLight ? const Color(0xFF475569) : AppTheme.textMuted;

    return ValueListenableBuilder<int>(
      valueListenable: ErrorLogService.instance.version,
      builder: (context, _, _) {
        final logs = ErrorLogService.instance.entries;
        final hasErrors = logs.isNotEmpty;

        return LiquidGlassCard(
          borderRadius: 18,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    hasErrors ? Icons.bug_report_rounded : Icons.check_circle_outline_rounded,
                    size: 19,
                    color: hasErrors ? AppTheme.accentError : AppTheme.accentSuccess,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isKhmer ? 'Log Error ថ្មីៗ' : 'Recent Error Logs',
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: (hasErrors ? AppTheme.accentError : AppTheme.accentSuccess)
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                        color: (hasErrors ? AppTheme.accentError : AppTheme.accentSuccess)
                            .withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      '${logs.length}/${ErrorLogService.maxEntries}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: hasErrors ? AppTheme.accentError : AppTheme.accentSuccess,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (!hasErrors)
                Text(
                  isKhmer
                      ? 'មិនមាន error ថ្មីៗទេ — កម្មវិធីដំណើរការល្អ ✅'
                      : 'No recent errors recorded — everything looks healthy ✅',
                  style: TextStyle(fontSize: 11.5, color: subColor),
                )
              else ...[
                Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(maxHeight: 170),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: isLight
                        ? Colors.black.withValues(alpha: 0.05)
                        : Colors.black.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isLight
                          ? Colors.black.withValues(alpha: 0.08)
                          : Colors.white.withValues(alpha: 0.10),
                    ),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      logs.map((e) => e.toLine()).join('\n\n'),
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10.8,
                        height: 1.38,
                        color: isLight ? const Color(0xFF0F172A) : const Color(0xFFFCA5A5),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                        ),
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: ErrorLogService.instance.formatAll()),
                          );
                          if (context.mounted) {
                            showLiquidToast(
                              context,
                              isKhmer ? 'បាន Copy logs ថ្មីៗ!' : 'Copied ${logs.length} recent logs!',
                            );
                          }
                        },
                        icon: const Icon(Icons.copy_rounded, size: 15),
                        label: Text(
                          isKhmer ? 'Copy Logs' : 'Copy Logs',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.accentError,
                        side: BorderSide(color: AppTheme.accentError.withValues(alpha: 0.55)),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                      ),
                      onPressed: () {
                        ErrorLogService.instance.clear();
                        showLiquidToast(
                          context,
                          isKhmer ? 'បានសម្អាត logs!' : 'Logs cleared!',
                        );
                      },
                      icon: const Icon(Icons.delete_outline_rounded, size: 16),
                      label: Text(
                        isKhmer ? 'លុប' : 'Clear',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
