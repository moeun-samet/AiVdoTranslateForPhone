import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../theme/app_theme.dart';
import 'liquid_glass.dart';

/// Attractive Liquid Glass developer contact card for buying/renewing keys
/// and commissioning custom tools or systems via Telegram (`@sametmoeun`).
class DeveloperContactCard extends StatelessWidget {
  static const String telegramUsername = '@sametmoeun';
  static const String telegramUrl = 'https://t.me/sametmoeun';

  final bool isKhmer;
  final bool compact;

  const DeveloperContactCard({
    super.key,
    this.isKhmer = false,
    this.compact = false,
  });

  static Future<void> openTelegram(BuildContext context) async {
    final uri = Uri.parse(telegramUrl);
    try {
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched && context.mounted) {
        await Clipboard.setData(const ClipboardData(text: telegramUrl));
        if (context.mounted) {
          showLiquidToast(context, 'Copied Telegram link: $telegramUsername');
        }
      }
    } catch (_) {
      if (context.mounted) {
        await Clipboard.setData(const ClipboardData(text: telegramUrl));
        if (context.mounted) {
          showLiquidToast(context, 'Copied Telegram link: $telegramUsername');
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final subColor = isLight ? const Color(0xFF475569) : AppTheme.textMuted;
    const tgBlue = Color(0xFF229ED9);
    const tgDeep = Color(0xFF0088CC);

    if (compact) {
      return LiquidGlassCard(
        borderRadius: 16,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [tgBlue, tgDeep]),
                borderRadius: BorderRadius.circular(10),
                boxShadow: [
                  BoxShadow(
                    color: tgBlue.withValues(alpha: 0.35),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: const Icon(Icons.send_rounded, color: Colors.white, size: 18),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Need a Key or Custom Tool?',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    'Telegram: $telegramUsername',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: tgBlue,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => openTelegram(context),
                child: Ink(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [tgBlue, tgDeep]),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    'Contact',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return LiquidGlassCard(
      borderRadius: 20,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF38B6FF), tgDeep],
                  ),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: tgBlue.withValues(alpha: 0.40),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: const Icon(Icons.send_rounded, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isKhmer ? 'ទំនាក់ទំនង Developer' : 'Developer & Support',
                      style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isKhmer
                          ? 'ទិញ / បន្ត Key • បង្កើត Tools & System'
                          : 'Buy / Renew Key • Custom Tools & Systems',
                      style: TextStyle(fontSize: 11.5, color: subColor),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: tgBlue.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: tgBlue.withValues(alpha: 0.45)),
                ),
                child: const Text(
                  telegramUsername,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: tgBlue,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _featureChip(
                icon: Icons.vpn_key_rounded,
                label: isKhmer ? 'ទិញ / បន្ត License' : 'Buy / Renew License',
                isLight: isLight,
              ),
              _featureChip(
                icon: Icons.build_circle_outlined,
                label: isKhmer ? 'បង្កើត Tools / System' : 'Custom Tools & Systems',
                isLight: isLight,
              ),
              _featureChip(
                icon: Icons.support_agent_rounded,
                label: isKhmer ? 'ជំនួយរហ័ស' : 'Fast Support',
                isLight: isLight,
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF38B6FF), tgDeep],
                ),
                borderRadius: BorderRadius.circular(13),
                boxShadow: [
                  BoxShadow(
                    color: tgBlue.withValues(alpha: 0.35),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
                onPressed: () => openTelegram(context),
                icon: const Icon(Icons.send_rounded, color: Colors.white, size: 17),
                label: Text(
                  isKhmer
                      ? 'ឆាតទៅ Telegram ($telegramUsername)'
                      : 'Chat on Telegram ($telegramUsername)',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _featureChip({
    required IconData icon,
    required String label,
    required bool isLight,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: isLight
            ? Colors.black.withValues(alpha: 0.05)
            : Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(
          color: isLight
              ? Colors.black.withValues(alpha: 0.08)
              : Colors.white.withValues(alpha: 0.12),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: const Color(0xFF229ED9)),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: isLight ? const Color(0xFF1E293B) : Colors.white.withValues(alpha: 0.9),
            ),
          ),
        ],
      ),
    );
  }
}
