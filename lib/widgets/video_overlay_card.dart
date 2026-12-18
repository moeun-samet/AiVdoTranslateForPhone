import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/translation_provider.dart';
import '../theme/app_theme.dart';
import 'liquid_glass.dart';

class VideoOverlayCard extends StatelessWidget {
  const VideoOverlayCard({super.key});

  Future<void> _pickLogo(BuildContext context, TranslationProvider provider) async {
    try {
      final res = await FilePicker.platform.pickFiles(type: FileType.image, allowMultiple: false);
      if (res != null && res.files.single.path != null) {
        await provider.updateSettings(
          provider.settings.copyWith(logoPath: res.files.single.path!),
        );
        if (context.mounted) {
          showLiquidToast(
            context,
            provider.tr('Logo added successfully!', 'បន្ថែម Logo បានជោគជ័យ!'),
            isSuccess: true,
          );
        }
      }
    } catch (e) {
      if (!context.mounted) return;
      showLiquidToast(context, 'Logo pick error: $e', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<TranslationProvider>(context);
    final s = provider.settings;
    final hasLogo = s.logoPath != null && File(s.logoPath!).existsSync();
    final isLight = !provider.isDarkMode;
    final textPrimary = isLight ? const Color(0xFF0F172A) : Colors.white;
    final textSub = isLight ? const Color(0xFF475569) : AppTheme.textSecondary;

    return LiquidGlassCard(
      borderRadius: 20,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.layers_rounded, size: 16,
                    color: isLight ? AppTheme.studioIndigo : AppTheme.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    provider.tr('Blur Mask & Logo', 'របាំង (Blur) & Logo'),
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: textPrimary),
                  ),
                ),
                InkWell(
                  onTap: provider.isProcessing
                      ? null
                      : () => provider.updateSettings(s.copyWith(enableBlurMask: !s.enableBlurMask)),
                  borderRadius: BorderRadius.circular(18),
                  child: LiquidGlassCard(
                    borderRadius: 18,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    tintColor: s.enableBlurMask ? AppTheme.primary : null,
                    rimColor: s.enableBlurMask ? AppTheme.primary : null,
                    glowing: s.enableBlurMask,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.blur_on_rounded,
                          size: 14,
                          color: s.enableBlurMask
                              ? (isLight ? AppTheme.studioIndigo : AppTheme.primary)
                              : textSub,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          s.enableBlurMask
                              ? provider.tr('Blur: ON', 'របាំង: បើក')
                              : provider.tr('Blur', 'របាំង'),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: s.enableBlurMask ? textPrimary : textSub,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  onTap: provider.isProcessing ? null : () => _pickLogo(context, provider),
                  borderRadius: BorderRadius.circular(18),
                  child: LiquidGlassCard(
                    borderRadius: 18,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    tintColor: hasLogo ? AppTheme.studioIndigo : null,
                    rimColor: hasLogo ? AppTheme.studioIndigo : null,
                    glowing: hasLogo,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.image_outlined,
                          size: 14,
                          color: hasLogo ? (isLight ? AppTheme.studioIndigo : Colors.white) : textSub,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          hasLogo ? 'Logo' : provider.tr('Add Logo', 'បន្ថែម Logo'),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: hasLogo ? textPrimary : textSub,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (s.enableBlurMask) ...[
              const SizedBox(height: 8),
              Text('Position (Y): ${(s.blurMaskY * 100).round()}%  •  Height: ${(s.blurMaskHeight * 100).round()}%',
                  style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary)),
              Slider(
                value: s.blurMaskY.clamp(0.0, 0.90),
                min: 0.0,
                max: 0.90,
                divisions: 30,
                onChanged: provider.isProcessing
                    ? null
                    : (v) => provider.updateSettings(s.copyWith(blurMaskY: v)),
              ),
              Slider(
                value: s.blurMaskHeight.clamp(0.05, 0.30),
                min: 0.05,
                max: 0.30,
                divisions: 25,
                onChanged: provider.isProcessing
                    ? null
                    : (v) => provider.updateSettings(s.copyWith(blurMaskHeight: v)),
              ),
            ],
            if (hasLogo) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  const Text('Logo Ready', style: TextStyle(fontSize: 11.5, color: AppTheme.primary)),
                  const Spacer(),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close, size: 16, color: AppTheme.accentError),
                    onPressed: provider.isProcessing
                        ? null
                        : () => provider.updateSettings(s.copyWith(clearLogo: true)),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(child: _posChip(provider, 'top_right', 'Top-R')),
                  const SizedBox(width: 4),
                  Expanded(child: _posChip(provider, 'top_left', 'Top-L')),
                  const SizedBox(width: 4),
                  Expanded(child: _posChip(provider, 'bottom_right', 'Bot-R')),
                  const SizedBox(width: 4),
                  Expanded(child: _posChip(provider, 'bottom_left', 'Bot-L')),
                ],
              ),
              const SizedBox(height: 4),
              Text('Logo Size: ${(s.logoScale * 100).round()}%',
                  style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary)),
              Slider(
                value: s.logoScale.clamp(0.08, 0.35),
                min: 0.08,
                max: 0.35,
                divisions: 27,
                onChanged: provider.isProcessing
                    ? null
                    : (v) => provider.updateSettings(s.copyWith(logoScale: v)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _posChip(TranslationProvider provider, String pos, String label) {
    final selected = provider.settings.logoPosition == pos;
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 11)),
      selected: selected,
      onSelected: provider.isProcessing
          ? null
          : (_) {
              double x = 0.78;
              double y = 0.04;
              if (pos == 'top_left') {
                x = 0.04;
                y = 0.04;
              } else if (pos == 'bottom_left') {
                x = 0.04;
                y = 0.80;
              } else if (pos == 'bottom_right') {
                x = 0.78;
                y = 0.80;
              }
              provider.updateSettings(provider.settings.copyWith(
                logoPosition: pos,
                logoX: x,
                logoY: y,
              ));
            },
    );
  }
}
