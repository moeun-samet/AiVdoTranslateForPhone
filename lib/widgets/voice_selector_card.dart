import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/translation_model.dart';
import '../providers/translation_provider.dart';
import '../theme/app_theme.dart';

class VoiceSelectorCard extends StatelessWidget {
  const VoiceSelectorCard({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<TranslationProvider>(context);

    if (!provider.generateVoiceover) {
      return const SizedBox.shrink();
    }

    final voices = provider.targetLanguage.code == 'km'
        ? TtsVoice.defaultKhmerVoices
        : TtsVoice.defaultEnglishVoices;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Icon(Icons.spatial_audio_off, size: 15, color: AppTheme.primary),
            SizedBox(width: 6),
            Text(
              'Khmer Neural Voice',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPrimary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
            children: voices.map((voice) {
              final isSelected = provider.selectedVoice.id == voice.id;
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: InkWell(
                    onTap: provider.isProcessing ? null : () => provider.setVoice(voice),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? AppTheme.primary.withValues(alpha: 0.15)
                            : AppTheme.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isSelected ? AppTheme.primary : AppTheme.surfaceBorder,
                          width: isSelected ? 1.5 : 1.0,
                        ),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                voice.gender == 'Female' ? Icons.face_3_outlined : Icons.face_6_outlined,
                                size: 16,
                                color: isSelected ? AppTheme.primary : AppTheme.textMuted,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  voice.name,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                                    color: isSelected ? AppTheme.primary : AppTheme.textPrimary,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Neural ${voice.gender}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppTheme.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      );
  }
}
