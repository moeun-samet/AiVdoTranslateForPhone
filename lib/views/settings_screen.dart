import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/translation_model.dart';
import '../providers/translation_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/developer_contact_card.dart';
import '../widgets/language_selector_card.dart';
import '../widgets/liquid_glass.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _licenseController = TextEditingController();
  final _geminiKeyController = TextEditingController();
  final _groqKeyController = TextEditingController();
  int _subTab = 0; // 0: AI Engine, 1: Voice, 2: API Key, 3: License
  double? _subDragFraction;
  bool _subPressed = false;
  bool _activating = false;
  bool _showChangeKeyInput = false;
  Timer? _ticker;
  int _nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  int _tempCacheBytes = 0;
  int _whisperModelBytes = 0;
  bool _clearingCache = false;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      });
    });
    _refreshStorageStats();
  }

  Future<void> _refreshStorageStats() async {
    final provider = Provider.of<TranslationProvider>(context, listen: false);
    final stats = await provider.getStorageStats();
    if (!mounted) return;
    setState(() {
      _tempCacheBytes = stats.tempBytes;
      _whisperModelBytes = stats.whisperBytes;
    });
  }

  String _fmtMb(int bytes) => '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  @override
  void dispose() {
    _ticker?.cancel();
    _licenseController.dispose();
    _geminiKeyController.dispose();
    _groqKeyController.dispose();
    super.dispose();
  }

  Future<void> _openKeyPortal(String url) async {
    final uri = Uri.parse(url);
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      showLiquidToast(context, 'Could not open $url', isError: true);
    }
  }

  String _maskLicenseKey(String? key) {
    if (key == null || key.length < 10) return 'PHN-••••-••••';
    return '${key.substring(0, 8)}••••${key.substring(key.length - 4)}';
  }

  Future<void> _activateKey(TranslationProvider provider) async {
    final key = _licenseController.text.trim();
    if (key.isEmpty) return;
    setState(() => _activating = true);
    final res = await provider.activateLicenseKey(key);
    if (!mounted) return;
    setState(() => _activating = false);
    if (res.isValid) {
      _licenseController.clear();
      setState(() => _showChangeKeyInput = false);
    }
    showLiquidToast(
      context,
      res.message,
      isSuccess: res.isValid,
      isError: !res.isValid,
    );
  }

  void _addGeminiKey(TranslationProvider provider) {
    final key = _geminiKeyController.text.trim();
    if (key.isEmpty) return;
    final list = List<String>.from(provider.settings.geminiApiKeys);
    if (!list.contains(key)) {
      list.add(key);
      provider.updateSettings(provider.settings.copyWith(geminiApiKeys: list));
    }
    _geminiKeyController.clear();
  }

  void _addGroqKey(TranslationProvider provider) {
    final key = _groqKeyController.text.trim();
    if (key.isEmpty) return;
    final list = List<String>.from(provider.settings.groqApiKeys);
    if (!list.contains(key)) {
      list.add(key);
      provider.updateSettings(provider.settings.copyWith(groqApiKeys: list));
    }
    _groqKeyController.clear();
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<TranslationProvider>(context);
    final settings = provider.settings;
    final lic = provider.licenseStatus;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 108),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // iOS Liquid Glass Draggable Sub-Navbar (AI Engine | Voice | API Key | License)
          _buildLiquidSubNavbar(),
          const SizedBox(height: 14),

          if (_subTab == 0) _buildAiEngineTab(context, provider, settings),
          if (_subTab == 1) _buildVoiceTab(context, provider, settings),
          if (_subTab == 2) _buildApiKeyTab(provider, settings),
          if (_subTab == 3) _buildLicenseTab(context, provider, lic),
        ],
      ),
    );
  }

  Widget _buildLiquidSubNavbar() {
    final provider = Provider.of<TranslationProvider>(context);
    final labels = [
      provider.tr('AI Engine', 'ម៉ាស៊ីន AI'),
      provider.tr('Voice', 'សំឡេង'),
      provider.tr('API Key', 'កូនសោ API'),
      provider.tr('License', 'អាជ្ញាប័ណ្ណ'),
    ];
    final isLight = Theme.of(context).brightness == Brightness.light;

    return LiquidGlassCard(
      borderRadius: 24,
      padding: const EdgeInsets.all(5),
      blurSigma: 10,
      enableBlur: true,
      glowing: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final totalW = constraints.maxWidth;
          final itemW = totalW / labels.length;
          final activePos = (_subDragFraction ?? _subTab.toDouble()).clamp(0.0, labels.length - 1.0);
          final isDragging = _subDragFraction != null;
          final isExpanded = _subPressed || isDragging;

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _subPressed = true),
            onTapUp: (_) => setState(() => _subPressed = false),
            onTapCancel: () => setState(() => _subPressed = false),
            onHorizontalDragStart: (d) {
              final frac = ((d.localPosition.dx - itemW * 0.5) / itemW)
                  .clamp(0.0, labels.length - 1.0);
              setState(() {
                _subPressed = true;
                _subDragFraction = frac;
              });
            },
            onHorizontalDragUpdate: (d) {
              final frac = ((d.localPosition.dx - itemW * 0.5) / itemW)
                  .clamp(0.0, labels.length - 1.0);
              setState(() {
                _subDragFraction = frac;
                final nearest = frac.round().clamp(0, labels.length - 1);
                if (nearest != _subTab) _subTab = nearest;
              });
            },
            onHorizontalDragEnd: (_) {
              setState(() {
                _subTab = activePos.round().clamp(0, labels.length - 1);
                _subDragFraction = null;
                _subPressed = false;
              });
            },
            onHorizontalDragCancel: () => setState(() {
              _subDragFraction = null;
              _subPressed = false;
            }),
            child: SizedBox(
              height: 40,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  AnimatedPositioned(
                    duration: isDragging ? Duration.zero : const Duration(milliseconds: 280),
                    curve: Curves.easeOutCubic,
                    left: activePos * itemW,
                    top: 0,
                    bottom: 0,
                    width: itemW,
                    child: AnimatedScale(
                      duration: const Duration(milliseconds: 170),
                      curve: Curves.easeOutBack,
                      scale: isExpanded ? 1.12 : 1.0,
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              AppTheme.primary.withValues(alpha: isExpanded ? 0.44 : 0.32),
                              AppTheme.primaryGradientEnd.withValues(alpha: isExpanded ? 0.32 : 0.22),
                            ],
                          ),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: isExpanded ? 0.72 : 0.42),
                            width: isExpanded ? 1.4 : 1.1,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Row(
                    children: List.generate(labels.length, (i) {
                      final active = (isDragging ? activePos.round() : _subTab) == i;
                      return Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => setState(() {
                            _subDragFraction = null;
                            _subPressed = false;
                            _subTab = i;
                          }),
                          child: Center(
                            child: Text(
                              labels[i],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                                color: active
                                    ? (isLight ? const Color(0xFF0F172A) : Colors.white)
                                    : (isLight ? const Color(0xFF475569) : AppTheme.textSecondary),
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildAiEngineTab(BuildContext context, TranslationProvider provider, dynamic settings) {
    return Column(
      children: [
        _sectionCard(
          icon: Icons.palette_outlined,
          title: provider.tr('Appearance & Language', 'រូបរាង និងភាសា'),
          child: Column(
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(
                  provider.isDarkMode ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
                  color: AppTheme.primary,
                ),
                title: Text(
                  provider.tr('Dark Liquid Glass Mode', 'ទម្រង់ងងឹត (Dark Mode)'),
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                ),
                value: provider.isDarkMode,
                onChanged: (_) => provider.toggleThemeMode(),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.translate_rounded, color: AppTheme.primary),
                title: Text(
                  provider.tr('Khmer Interface (ភាសាខ្មែរ)', 'ភាសាខ្មែរ (Khmer UI)'),
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                ),
                value: provider.isKhmerUi,
                onChanged: (_) => provider.toggleUiLang(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const LanguageSelectorCard(),
        const SizedBox(height: 14),
        _sectionCard(
          icon: Icons.auto_awesome_outlined,
          title: 'Dubbing Engine & Shield',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Sync Voice (No API Key Needed)', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                subtitle: const Text(
                  'Keyless Whisper Tiny + GTX + Edge-TTS lip-sync',
                  style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                ),
                value: settings.enableSyncVoice as bool,
                onChanged: (v) => provider.updateSettings(settings.copyWith(enableSyncVoice: v)),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Anti-Copyright 2026 Shield', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                subtitle: const Text(
                  'Ultra ContentID Shield 2026 (High Quality)',
                  style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                ),
                value: (settings.antiCopyrightStyle as String) != 'none',
                onChanged: (v) => provider.updateSettings(
                  settings.copyWith(antiCopyrightStyle: v ? 'ultra_2026' : 'none'),
                ),
              ),
              const SizedBox(height: 12),
              const Text('Original Audio / Vocal Removal', style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                initialValue: settings.vocalRemovalMode as String,
                isExpanded: true,
                decoration: const InputDecoration(isDense: true),
                items: const [
                  DropdownMenuItem(value: 'mute_original', child: Text('Mute Original Audio (100% Dubbed)')),
                  DropdownMenuItem(value: 'acoustic_suppress', child: Text('Acoustic Vocal Suppress (Keep BGM)')),
                  DropdownMenuItem(value: 'duck_only', child: Text('Duck Original Audio Volume')),
                ],
                onChanged: (val) {
                  if (val != null) provider.updateSettings(settings.copyWith(vocalRemovalMode: val));
                },
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Mux Soft SRT Track into MP4', style: TextStyle(fontSize: 13)),
                value: settings.muxSubtitles as bool,
                onChanged: (v) => provider.updateSettings(settings.copyWith(muxSubtitles: v)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _sectionCard(
          icon: Icons.cleaning_services_outlined,
          title: 'Storage & Clear Data (សម្អាតទិន្នន័យ)',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Temp Cache (TTS / Audio / Preview)', style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                  Text(_fmtMb(_tempCacheBytes),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.primary)),
                ],
              ),
              if (_whisperModelBytes > 0) ...[
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Offline Whisper AI Model', style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                    Text(_fmtMb(_whisperModelBytes),
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _clearingCache
                          ? null
                          : () async {
                              setState(() => _clearingCache = true);
                              await provider.clearAppCache(includeWhisperModel: false);
                              await _refreshStorageStats();
                              if (!context.mounted) return;
                              setState(() => _clearingCache = false);
                              showLiquidToast(
                                context,
                                'សម្អាត Cache រួចរាល់! (Key & My Video ត្រូវបានរក្សាទុក)',
                                isSuccess: true,
                              );
                            },
                      icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                      label: const Text('Clear Cache'),
                    ),
                  ),
                  if (_whisperModelBytes > 0) ...[
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _clearingCache
                          ? null
                          : () async {
                              setState(() => _clearingCache = true);
                              await provider.clearAppCache(includeWhisperModel: true);
                              await _refreshStorageStats();
                              if (!context.mounted) return;
                              setState(() => _clearingCache = false);
                              showLiquidToast(
                                context,
                                'លុប Cache & Whisper Model រួចរាល់!',
                                isSuccess: true,
                              );
                            },
                      icon: const Icon(Icons.auto_delete_outlined, size: 16),
                      label: const Text('Clear All'),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Keeps License, API Keys, and saved videos in My Video.',
                style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildVoiceTab(BuildContext context, TranslationProvider provider, dynamic settings) {
    final curVoice = provider.selectedVoice;
    return _sectionCard(
      icon: Icons.graphic_eq,
      title: 'Khmer Neural Voices, Dubbing & Subtitles',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.record_voice_over_rounded, color: AppTheme.primary),
            title: const Text('AI Voiceover Dubbing',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
            subtitle: const Text('Sreymom / Piseth slot-synced Khmer dubbing',
                style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary)),
            value: provider.generateVoiceover,
            onChanged: provider.isProcessing ? null : provider.toggleVoiceover,
            activeTrackColor: AppTheme.primary,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.subtitles_outlined, color: AppTheme.primary),
            title: const Text('Generate SRT Subtitles',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
            subtitle: const Text('Timed subtitles & soft-muxed track',
                style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary)),
            value: provider.generateSubtitles,
            onChanged: provider.isProcessing ? null : provider.toggleSubtitles,
            activeTrackColor: AppTheme.primary,
          ),
          if (provider.generateVoiceover && (settings.enableSyncVoice as bool)) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: provider.isProcessing
                        ? null
                        : () async {
                            final res = await FilePicker.platform.pickFiles(
                              type: FileType.custom,
                              allowedExtensions: ['srt'],
                            );
                            if (res != null && res.files.single.path != null) {
                              final count = await provider.importSrtFile(
                                  res.files.single.path!, res.files.single.name);
                              if (context.mounted) {
                                showLiquidToast(context, 'Loaded $count SRT segments', isSuccess: true);
                              }
                            }
                          },
                    icon: const Icon(Icons.subtitles_outlined, size: 15),
                    label: Text(
                      provider.importedSrtName ?? 'Import SRT',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: provider.isProcessing
                        ? null
                        : () async {
                            final res = await FilePicker.platform.pickFiles(type: FileType.audio);
                            if (res != null && res.files.single.path != null) {
                              provider.importExternalAudio(
                                  res.files.single.path!, res.files.single.name);
                              if (context.mounted) {
                                showLiquidToast(context, 'Loaded voice: ${res.files.single.name}', isSuccess: true);
                              }
                            }
                          },
                    icon: const Icon(Icons.audiotrack_outlined, size: 15),
                    label: Text(
                      provider.importedAudioName ?? 'Import Voice',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
              ],
            ),
          ],
          const Divider(height: 20),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.wc_rounded, color: AppTheme.primary),
            title: Text(
              provider.tr('Auto Gender Voice (♂ Piseth / ♀ Sreymom)', 'បំបែកភេទស្វ័យប្រវត្តិ (♂ ពិសិដ្ឋ / ♀ ស្រីមុំ)'),
              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              (settings.enableSyncVoice as bool)
                  ? provider.tr(
                      'Sync Voice ON: uses 1 pure voice for speed & clarity',
                      'Sync Voice បើក៖ ប្រើ ១ សំឡេងសុទ្ធ ដើម្បីល្បឿនលឿន និងច្បាស់',
                    )
                  : provider.tr(
                      'API Key mode: male -> Piseth, female -> Sreymom',
                      'ប្រើ API Key៖ តួប្រុស→ពិសិដ្ឋ, តួស្រី→ស្រីមុំ',
                    ),
              style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
            ),
            value: !(settings.enableSyncVoice as bool) && (settings.autoGenderVoice as bool),
            onChanged: (provider.isProcessing || (settings.enableSyncVoice as bool))
                ? null
                : (v) => provider.updateSettings(settings.copyWith(autoGenderVoice: v)),
            activeTrackColor: AppTheme.primary,
          ),
          const Divider(height: 16),
          if (!(settings.enableSyncVoice as bool) && (settings.autoGenderVoice as bool))
            LiquidGlassCard(
              borderRadius: 14,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              tintColor: AppTheme.primary,
              rimColor: AppTheme.primary,
              child: Row(
                children: [
                  const Icon(Icons.record_voice_over_rounded, size: 17, color: AppTheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      provider.tr(
                        'Active Voices: ♂ Piseth (Male) + ♀ Sreymom (Female)',
                        'សំឡេងកំពុងប្រើ៖ ♂ ពិសិដ្ឋ (ប្រុស) + ♀ ស្រីមុំ (ស្រី)',
                      ),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: provider.isDarkMode ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            Text(
              provider.tr('Active Dubbing Voice', 'ជ្រើសរើសសំឡេងបញ្ចូល (១ សំឡេង)'),
              style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _voiceChoiceTile(
                    label: '♀ ស្រីមុំ (Sreymom)',
                    selected: curVoice.id == TtsVoice.sreymom.id,
                    onTap: () => provider.setVoice(TtsVoice.sreymom),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _voiceChoiceTile(
                    label: '♂ ពិសិដ្ឋ (Piseth)',
                    selected: curVoice.id == TtsVoice.piseth.id,
                    onTap: () => provider.setVoice(TtsVoice.piseth),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Text(
            provider.tr(
              'Auto Adaptive Speed & Mute Original Audio enabled by default for clear Khmer dubbing.',
              'ល្បឿននិយាយបត់បែនស្វ័យប្រវត្តិ និងបិទសំឡេងដើមដោយស្វ័យប្រវត្តិ ដើម្បីឱ្យស្ដាប់ច្បាស់។',
            ),
            style: const TextStyle(fontSize: 11.5, color: AppTheme.textMuted),
          ),
        ],
      ),
    );
  }

  Widget _voiceChoiceTile({required String label, required bool selected, required VoidCallback onTap}) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: LiquidGlassCard(
        borderRadius: 14,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
        tintColor: selected ? AppTheme.studioIndigo : null,
        rimColor: selected ? AppTheme.studioIndigo : null,
        glowing: selected,
        child: Center(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected
                  ? (isLight ? const Color(0xFF1E1B4B) : Colors.white)
                  : (isLight ? const Color(0xFF475569) : AppTheme.textSecondary),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildApiKeyTab(TranslationProvider provider, dynamic settings) {
    final gKeys = settings.geminiApiKeys as List<String>;
    final qKeys = settings.groqApiKeys as List<String>;
    final syncOn = settings.enableSyncVoice as bool;

    return _sectionCard(
      icon: Icons.vpn_key_outlined,
      title: provider.tr('AI API Keys (Gemini & Groq)', 'កូនសោ AI API (Gemini & Groq)'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (syncOn) ...[
            LiquidGlassCard(
              borderRadius: 14,
              padding: const EdgeInsets.all(10),
              tintColor: AppTheme.accentSuccess,
              rimColor: AppTheme.accentSuccess,
              child: Row(
                children: [
                  const Icon(Icons.lock_open_rounded, size: 17, color: AppTheme.accentSuccess),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      provider.tr(
                        'Sync Voice is ON (Keys are optional — you can manage or get keys below).',
                        'Sync Voice កំពុងបើក (មិនបាច់ប្រើ Key ក៏បាន — អាចបន្ថែម ឬយក Key ខាងក្រោម)។',
                      ),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: provider.isDarkMode ? AppTheme.accentSuccess : const Color(0xFF047857),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          _keyHeaderRow(
            title: 'Gemini AI API Keys (${gKeys.length})',
            onGetKey: () => _openKeyPortal('https://aistudio.google.com/apikey'),
          ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _geminiKeyController,
                        obscureText: true,
                        decoration: const InputDecoration(hintText: 'AIza...', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(onPressed: () => _addGeminiKey(provider), icon: const Icon(Icons.add)),
                  ],
                ),
                if (gKeys.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: gKeys.asMap().entries.map((e) {
                      final masked = e.value.length > 10
                          ? '${e.value.substring(0, 6)}...${e.value.substring(e.value.length - 4)}'
                          : '****';
                      return Chip(
                        label: Text(masked, style: const TextStyle(fontSize: 11)),
                        onDeleted: () {
                          final list = List<String>.from(gKeys)..removeAt(e.key);
                          provider.updateSettings(settings.copyWith(geminiApiKeys: list));
                        },
                      );
                    }).toList(),
                  ),
                ],
                const SizedBox(height: 16),
                _keyHeaderRow(
                  title: 'Groq API Keys (Fast Whisper STT: ${qKeys.length})',
                  onGetKey: () => _openKeyPortal('https://console.groq.com/keys'),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _groqKeyController,
                        obscureText: true,
                        decoration: const InputDecoration(hintText: 'gsk_...', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(onPressed: () => _addGroqKey(provider), icon: const Icon(Icons.add)),
                  ],
                ),
                if (qKeys.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: qKeys.asMap().entries.map((e) {
                      final masked = e.value.length > 10
                          ? '${e.value.substring(0, 6)}...${e.value.substring(e.value.length - 4)}'
                          : '****';
                      return Chip(
                        label: Text(masked, style: const TextStyle(fontSize: 11)),
                        onDeleted: () {
                          final list = List<String>.from(qKeys)..removeAt(e.key);
                          provider.updateSettings(settings.copyWith(groqApiKeys: list));
                        },
                      );
                    }).toList(),
                  ),
                ],
              ],
            ),
    );
  }

  Widget _keyHeaderRow({required String title, required VoidCallback onGetKey}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(child: Text(title, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary))),
        InkWell(
          onTap: onGetKey,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: AppTheme.primary.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppTheme.primary.withValues(alpha: 0.4)),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.open_in_new, size: 12, color: AppTheme.primary),
                SizedBox(width: 4),
                Text('Get Key', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppTheme.primary)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLicenseTab(BuildContext context, TranslationProvider provider, dynamic lic) {
    final isValid = lic.isValid as bool;
    return Column(
      children: [
        _sectionCard(
          icon: Icons.verified_user_outlined,
          title: 'Pro License',
          child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 2x2 Pro License Info Grid (matching Image 6)
          Row(
            children: [
              Expanded(
                child: _licenseGridTile(
                  label: 'Plan',
                  value: isValid ? (lic.durCode == 'LIFE' ? 'Pro Lifetime' : 'Pro Active') : 'Not Activated',
                  valueColor: isValid ? AppTheme.accentSuccess : AppTheme.accentWarning,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _licenseGridTile(
                  label: 'Expires',
                  value: isValid ? (lic.formatRemainingAt(_nowSec) as String) : '—',
                  valueColor: isValid
                      ? (Theme.of(context).brightness == Brightness.light
                          ? const Color(0xFF0F172A)
                          : Colors.white)
                      : AppTheme.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _licenseGridTile(
            label: 'Key Lock',
            value: isValid ? _maskLicenseKey(lic.key as String?) : 'Locked',
            valueColor: Theme.of(context).brightness == Brightness.light ? const Color(0xFF0F172A) : Colors.white,
          ),
          const SizedBox(height: 12),
          if (isValid && !_showChangeKeyInput)
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: Text(provider.tr('Change License Key?', 'ប្តូរកូនសោអាជ្ញាប័ណ្ណ?')),
                          content: Text(provider.tr(
                            'Are you sure you want to enter a new license key?',
                            'តើអ្នកប្រាកដជាចង់បញ្ចូលកូនសោអាជ្ញាប័ណ្ណថ្មីមែនទេ?',
                          )),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              child: Text(provider.tr('Cancel', 'បោះបង់')),
                            ),
                            ElevatedButton(
                              onPressed: () => Navigator.pop(ctx, true),
                              child: Text(provider.tr('Continue', 'បន្ត')),
                            ),
                          ],
                        ),
                      );
                      if (ok == true && mounted) {
                        setState(() => _showChangeKeyInput = true);
                      }
                    },
                    child: Text(provider.tr('Change Key', 'ប្តូរ Key')),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.accentError,
                      side: BorderSide(color: AppTheme.accentError.withValues(alpha: 0.55)),
                    ),
                    onPressed: () async {
                      bool confirmed = false;
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => StatefulBuilder(
                          builder: (ctx, setDialogState) => AlertDialog(
                            title: Text(provider.tr('Delete License Key?', 'លុបកូនសោអាជ្ញាប័ណ្ណ?')),
                            content: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(provider.tr(
                                  'This will remove your active license key from this device.',
                                  'សកម្មភាពនេះនឹងលុបកូនសោអាជ្ញាប័ណ្ណចេញពីទូរស័ព្ទនេះ។',
                                )),
                                const SizedBox(height: 10),
                                CheckboxListTile(
                                  contentPadding: EdgeInsets.zero,
                                  value: confirmed,
                                  onChanged: (v) => setDialogState(() => confirmed = v ?? false),
                                  title: Text(
                                    provider.tr('Yes, I confirm deleting this key', 'បាទ/ចាស ខ្ញុំយល់ព្រមលុប Key នេះ'),
                                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ],
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: Text(provider.tr('Cancel', 'បោះបង់')),
                              ),
                              ElevatedButton(
                                style: ElevatedButton.styleFrom(backgroundColor: AppTheme.accentError),
                                onPressed: confirmed ? () => Navigator.pop(ctx, true) : null,
                                child: Text(provider.tr('Delete', 'លុប')),
                              ),
                            ],
                          ),
                        ),
                      );
                      if (ok == true) {
                        await provider.clearLicense();
                      }
                    },
                    child: Text(provider.tr('Delete Key', 'លុប Key')),
                  ),
                ),
              ],
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _licenseController,
                    decoration: const InputDecoration(hintText: 'PHN-LIFE-XXXX-0-XXXXXXXXXXXX', isDense: true),
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _activating ? null : () => _activateKey(provider),
                  child: _activating
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('Activate'),
                ),
              ],
            ),
          ],
        ],
      ),
    ),
    const SizedBox(height: 14),
    DeveloperContactCard(isKhmer: provider.uiLang == 'km'),
      ],
    );
  }

  Widget _licenseGridTile({required String label, required String value, required Color valueColor}) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    return LiquidGlassCard(
      borderRadius: 14,
      padding: const EdgeInsets.all(11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: isLight ? const Color(0xFF475569) : AppTheme.textMuted,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: valueColor),
          ),
        ],
      ),
    );
  }

  Widget _sectionCard({required IconData icon, required String title, required Widget child}) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    return LiquidGlassCard(
      borderRadius: 20,
      padding: const EdgeInsets.all(16),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: isLight ? AppTheme.studioIndigo : AppTheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: isLight ? const Color(0xFF0F172A) : Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}
