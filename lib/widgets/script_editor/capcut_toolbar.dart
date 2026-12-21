import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

/// CapCut-style bottom contextual toolbar — fits all 6 actions cleanly on one row.
class CapCutToolbar extends StatelessWidget {
  final bool isProcessing;
  final bool hasVideo;
  final bool hasSelectedClip;
  final bool isRegeneratingClip;
  final String autoDubLabel;
  final String addVoiceLabel;
  final String editTextLabel;
  final String switchVoiceLabel;
  final String regenerateLabel;
  final String deleteLabel;
  final VoidCallback? onAutoDub;
  final VoidCallback? onAddVoice;
  final VoidCallback? onEditText;
  final VoidCallback? onSwitchVoice;
  final VoidCallback? onRegenerate;
  final VoidCallback? onDelete;

  const CapCutToolbar({
    super.key,
    required this.isProcessing,
    required this.hasVideo,
    required this.hasSelectedClip,
    required this.isRegeneratingClip,
    required this.autoDubLabel,
    required this.addVoiceLabel,
    required this.editTextLabel,
    required this.switchVoiceLabel,
    required this.regenerateLabel,
    required this.deleteLabel,
    this.onAutoDub,
    this.onAddVoice,
    this.onEditText,
    this.onSwitchVoice,
    this.onRegenerate,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      decoration: BoxDecoration(
        color: isLight
            ? Colors.white.withValues(alpha: 0.90)
            : AppTheme.surface.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isLight
              ? Colors.black.withValues(alpha: 0.08)
              : AppTheme.surfaceBorder,
        ),
      ),
      child: Row(
        children: [
          _ToolbarItem(
            icon: isProcessing
                ? Icons.hourglass_top_rounded
                : Icons.auto_awesome_rounded,
            label: autoDubLabel,
            accent: AppTheme.primary,
            onTap: hasVideo && !isProcessing ? onAutoDub : null,
          ),
          _ToolbarItem(
            icon: Icons.add_circle_outline_rounded,
            label: addVoiceLabel,
            accent: AppTheme.accentSuccess,
            onTap: !isProcessing ? onAddVoice : null,
          ),
          _ToolbarItem(
            icon: Icons.edit_note_rounded,
            label: editTextLabel,
            onTap: hasSelectedClip ? onEditText : null,
          ),
          _ToolbarItem(
            icon: Icons.swap_horiz_rounded,
            label: switchVoiceLabel,
            accent: AppTheme.studioPink,
            onTap: hasSelectedClip ? onSwitchVoice : null,
          ),
          _ToolbarItem(
            icon: isRegeneratingClip
                ? Icons.sync_rounded
                : Icons.refresh_rounded,
            label: regenerateLabel,
            accent: AppTheme.secondary,
            onTap: hasSelectedClip && !isRegeneratingClip ? onRegenerate : null,
          ),
          _ToolbarItem(
            icon: Icons.delete_outline_rounded,
            label: deleteLabel,
            accent: AppTheme.accentError,
            onTap: hasSelectedClip ? onDelete : null,
          ),
        ],
      ),
    );
  }
}

class _ToolbarItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? accent;
  final VoidCallback? onTap;

  const _ToolbarItem({
    required this.icon,
    required this.label,
    this.accent,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final enabled = onTap != null;
    final baseColor = enabled
        ? (accent ?? (isLight ? const Color(0xFF0F172A) : Colors.white))
        : (isLight ? Colors.black26 : Colors.white24);

    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 19, color: baseColor),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: enabled
                      ? (isLight ? const Color(0xFF0F172A) : AppTheme.textPrimary)
                      : (isLight ? Colors.black38 : Colors.white30),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
