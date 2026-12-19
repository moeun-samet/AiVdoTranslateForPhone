import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/translation_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/developer_contact_card.dart';
import '../widgets/liquid_glass.dart';

class LicenseGateScreen extends StatefulWidget {
  const LicenseGateScreen({super.key});

  @override
  State<LicenseGateScreen> createState() => _LicenseGateScreenState();
}

class _LicenseGateScreenState extends State<LicenseGateScreen> {
  final _keyController = TextEditingController();
  bool _activating = false;
  bool _restoring = false;

  @override
  void dispose() {
    _keyController.dispose();
    super.dispose();
  }

  Future<void> _activate(TranslationProvider provider) async {
    final key = _keyController.text.trim();
    if (key.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('សូមបញ្ចូល Phone Key (PHN-...) ជាមុនសិន!'),
          backgroundColor: AppTheme.accentWarning,
        ),
      );
      return;
    }
    setState(() => _activating = true);
    final res = await provider.activateLicenseKey(key);
    if (!mounted) return;
    setState(() => _activating = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(res.message),
        backgroundColor: res.isValid ? AppTheme.accentSuccess : AppTheme.accentError,
      ),
    );
  }

  Future<void> _restore(TranslationProvider provider) async {
    setState(() => _restoring = true);
    final ok = await provider.backupAndRestoreNow();
    if (!mounted) return;
    setState(() => _restoring = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok && provider.licenseStatus.isValid
              ? 'License restored successfully!'
              : 'No active license found for this Device ID.',
        ),
        backgroundColor: ok && provider.licenseStatus.isValid
            ? AppTheme.accentSuccess
            : AppTheme.accentWarning,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<TranslationProvider>(context);

    return LiquidBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: LiquidGlassCard(
                borderRadius: 28,
                padding: const EdgeInsets.all(24),
                blurSigma: 26,
                glowing: true,
                rimColor: AppTheme.primary,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    LiquidGlassCard(
                      borderRadius: 20,
                      padding: const EdgeInsets.all(16),
                      tintColor: AppTheme.primary,
                      rimColor: AppTheme.primary,
                      glowing: true,
                      child: const Icon(Icons.lock_person_rounded, size: 36, color: Colors.white),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'AI Video Translator',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'សូមបញ្ចូល Phone License Key (PHN-...) ដើម្បីចូលប្រើប្រាស់កម្មវិធីលើទូរស័ព្ទ',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: AppTheme.textSecondary),
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      controller: _keyController,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        hintText: 'PHN-LIFE-XXXX-0-XXXXXXXXXXXX',
                        prefixIcon: Icon(Icons.vpn_key_rounded, color: AppTheme.primary),
                      ),
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 18),

                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: AppTheme.brandGradient,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
                            ),
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.transparent,
                                shadowColor: Colors.transparent,
                              ),
                              onPressed: _activating ? null : () => _activate(provider),
                              icon: _activating
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                    )
                                  : const Icon(Icons.verified_rounded, color: Colors.white),
                              label: Text(
                                _activating ? 'Verifying...' : 'Activate & Unlock App',
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextButton.icon(
                      onPressed: _restoring ? null : () => _restore(provider),
                      icon: _restoring
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.primary),
                            )
                          : const Icon(Icons.cloud_download_outlined, size: 16, color: AppTheme.primary),
                      label: const Text(
                        'Restore Existing Device License',
                        style: TextStyle(fontSize: 12.5, color: AppTheme.primary),
                      ),
                    ),
                    const SizedBox(height: 12),
                    const DeveloperContactCard(compact: true),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
