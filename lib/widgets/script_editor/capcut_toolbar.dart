import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';
import '../liquid_glass.dart';

/// CapCut-style horizontal scrollable contextual toolbar at the bottom of the Script editor.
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
    return LiquidGlassCard(
      borderRadius: 18,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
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

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: baseColor),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: enabled
                    ? (isLight ? const Color(0xFF0F172A) : AppTheme.textPrimary)
                    : (isLight ? Colors.black38 : Colors.white30),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
