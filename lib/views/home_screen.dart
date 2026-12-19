import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/translation_model.dart';
import '../providers/translation_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/video_overlay_card.dart';
import '../widgets/video_upload_card.dart';
import 'my_videos_screen.dart';
import 'script_editor_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tabIndex = 0;
  double? _dragFraction; // 0.0 .. 3.0 while dragging finger across dock
  bool _dockPressed = false;
  bool _apiKeyDialogOpen = false;

  void _maybePromptMissingApiKeys(TranslationProvider provider) {
    if (_apiKeyDialogOpen || !provider.initialized || !provider.licenseStatus.isValid) return;
    final s = provider.settings;
    if (s.enableSyncVoice) return;
    if (s.geminiApiKeys.isNotEmpty && s.groqApiKeys.isNotEmpty) return;

    _apiKeyDialogOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => _MandatoryApiKeyDialog(provider: provider),
      );
      if (mounted) _apiKeyDialogOpen = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<TranslationProvider>(context);
    final lic = provider.licenseStatus;
    _maybePromptMissingApiKeys(provider);

    return LiquidBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        extendBody: true,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          titleSpacing: 12,
          title: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.asset(
                  'assets/app_icon.png',
                  width: 30,
                  height: 30,
                  cacheWidth: 96,
                  cacheHeight: 96,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 8),
              const Flexible(
                child: Text(
                  'AI Video Translator',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: -0.3),
                ),
              ),
              const SizedBox(width: 6),
              GestureDetector(
                onTap: () => setState(() => _tabIndex = 3),
                child: LiquidGlassCard(
                  borderRadius: 10,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  tintColor: lic.isValid ? AppTheme.accentSuccess : AppTheme.accentWarning,
                  rimColor: lic.isValid ? AppTheme.accentSuccess : AppTheme.accentWarning,
                  glowing: lic.isValid,
                  child: Text(
                    lic.isValid ? 'PRO' : 'Activate',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: lic.isValid ? AppTheme.accentSuccess : AppTheme.accentWarning,
                    ),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            GestureDetector(
              onTap: provider.toggleUiLang,
              child: LiquidGlassCard(
                borderRadius: 14,
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                child: Text(
                  provider.isKhmerUi ? 'ខ្មែរ' : 'EN',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: provider.isDarkMode ? AppTheme.primary : AppTheme.studioIndigo,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: GestureDetector(
                onTap: provider.toggleThemeMode,
                child: LiquidGlassCard(
                  borderRadius: 10,
                  padding: const EdgeInsets.all(7),
                  child: Icon(
                    provider.isDarkMode ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                    size: 16,
                    color: provider.isDarkMode ? Colors.white70 : const Color(0xFF0F172A),
                  ),
                ),
              ),
            ),
          ],
        ),
        body: SafeArea(
          bottom: false,
          child: IndexedStack(
            index: _tabIndex,
            children: [
              TickerMode(enabled: _tabIndex == 0, child: RepaintBoundary(child: _buildStudioTab(context, provider))),
              TickerMode(enabled: _tabIndex == 1, child: const RepaintBoundary(child: ScriptEditorScreen())),
              TickerMode(enabled: _tabIndex == 2, child: const RepaintBoundary(child: MyVideosScreen())),
              TickerMode(enabled: _tabIndex == 3, child: const RepaintBoundary(child: SettingsScreen())),
            ],
          ),
        ),
        bottomNavigationBar: _buildFloatingLiquidDock(),
      ),
    );
  }

  Widget _buildFloatingLiquidDock() {
    final provider = Provider.of<TranslationProvider>(context);
    final isLight = !provider.isDarkMode;
    final items = [
      (icon: Icons.movie_filter_outlined, active: Icons.movie_filter_rounded, label: provider.tr('Studio', 'ស្ទូឌីយោ')),
      (icon: Icons.subtitles_outlined, active: Icons.subtitles_rounded, label: provider.tr('Script', 'អត្ថបទ')),
      (icon: Icons.video_library_outlined, active: Icons.video_library_rounded, label: provider.tr('My Video', 'វីដេអូខ្ញុំ')),
      (icon: Icons.tune_outlined, active: Icons.tune_rounded, label: provider.tr('Settings', 'ការកំណត់')),
    ];

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        child: LiquidGlassCard(
          borderRadius: 34,
          padding: const EdgeInsets.all(6),
          blurSigma: 10,
          enableBlur: true,
          glowing: true,
          rimColor: Colors.white,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final totalW = constraints.maxWidth;
              final itemW = totalW / items.length;
              final activePos = (_dragFraction ?? _tabIndex.toDouble()).clamp(0.0, items.length - 1.0);
              final isDragging = _dragFraction != null;
              final isExpanded = _dockPressed || isDragging;

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (_) => setState(() => _dockPressed = true),
                onTapUp: (_) => setState(() => _dockPressed = false),
                onTapCancel: () => setState(() => _dockPressed = false),
                onHorizontalDragStart: (details) {
                  final frac = ((details.localPosition.dx - itemW * 0.5) / itemW)
                      .clamp(0.0, items.length - 1.0);
                  setState(() {
                    _dockPressed = true;
                    _dragFraction = frac;
                  });
                },
                onHorizontalDragUpdate: (details) {
                  final frac = ((details.localPosition.dx - itemW * 0.5) / itemW)
                      .clamp(0.0, items.length - 1.0);
                  setState(() {
                    _dragFraction = frac;
                    final nearest = frac.round().clamp(0, items.length - 1);
                    if (nearest != _tabIndex) {
                      _tabIndex = nearest;
                    }
                  });
                },
                onHorizontalDragEnd: (_) {
                  setState(() {
                    _tabIndex = activePos.round().clamp(0, items.length - 1);
                    _dragFraction = null;
                    _dockPressed = false;
                  });
                },
                onHorizontalDragCancel: () => setState(() {
                  _dragFraction = null;
                  _dockPressed = false;
                }),
                child: SizedBox(
                  height: 48,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // iOS Liquid Glass Droplet Pill (expands smoothly on press & glides on drag)
                      AnimatedPositioned(
                        duration: isDragging ? Duration.zero : const Duration(milliseconds: 300),
                        curve: Curves.easeOutCubic,
                        left: activePos * itemW,
                        top: 0,
                        bottom: 0,
                        width: itemW,
                        child: AnimatedScale(
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOutBack,
                          scale: isExpanded ? 1.14 : 1.0,
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(28),
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  AppTheme.primary.withValues(alpha: isExpanded ? 0.46 : 0.34),
                                  AppTheme.primaryGradientEnd.withValues(alpha: isExpanded ? 0.34 : 0.24),
                                ],
                              ),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: isExpanded ? 0.72 : 0.42),
                                width: isExpanded ? 1.5 : 1.2,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: AppTheme.primary.withValues(alpha: isExpanded ? 0.45 : 0.24),
                                  blurRadius: isExpanded ? 20 : 12,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Row(
                        children: List.generate(items.length, (idx) {
                          final item = items[idx];
                          final active = (isDragging ? activePos.round() : _tabIndex) == idx;
                          return Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => setState(() {
                                _dragFraction = null;
                                _dockPressed = false;
                                _tabIndex = idx;
                              }),
                              child: Center(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        active ? item.active : item.icon,
                                        size: 18,
                                        color: active
                                            ? (isLight ? const Color(0xFF1E1B4B) : Colors.white)
                                            : (isLight ? const Color(0xFF475569) : AppTheme.textSecondary),
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        item.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                                          color: active
                                              ? (isLight ? const Color(0xFF1E1B4B) : Colors.white)
                                              : (isLight ? const Color(0xFF475569) : AppTheme.textSecondary),
                                        ),
                                      ),
                                    ],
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
        ),
      ),
    );
  }

  Widget _buildPipelineStepPills(TranslationProvider provider) {
    final isLight = !provider.isDarkMode;
    final labels = [
      provider.tr('1 Analyze', '១ វិភាគ'),
      provider.tr('2 Translate', '២ បកប្រែ'),
      provider.tr('3 Voice', '៣ សំឡេង'),
      provider.tr('4 Export', '៤ នាំចេញ'),
    ];
    final steps = provider.steps;
    return Row(
      children: List.generate(labels.length, (i) {
        final isExportStep = i == 3;
        final isDone = isExportStep
            ? provider.lastExportResult != null
            : (i < steps.length && steps[i].status.name == 'completed');
        final isActive = isExportStep
            ? provider.isExporting
            : (i < steps.length && steps[i].status.name == 'processing');
        final isError = !isExportStep && i < steps.length && steps[i].status.name == 'failed';

        final tint = isError
            ? AppTheme.accentError
            : isDone
                ? AppTheme.accentSuccess
                : isActive
                    ? AppTheme.primary
                    : Colors.white;

        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(right: i < 3 ? 6 : 0),
            child: LiquidGlassCard(
              borderRadius: 20,
              padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
              tintColor: tint,
              rimColor: tint,
              glowing: isActive || isDone,
              child: Center(
                child: Text(
                  labels[i],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: isDone || isActive ? FontWeight.w700 : FontWeight.w600,
                    color: isDone
                        ? (isLight ? const Color(0xFF047857) : AppTheme.accentSuccess)
                        : isActive
                            ? (isLight ? const Color(0xFF1E1B4B) : Colors.white)
                            : (isLight ? const Color(0xFF334155) : AppTheme.textSecondary),
                  ),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }

  Future<void> _pickVideoDirect(BuildContext context, TranslationProvider provider) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.video,
      allowMultiple: false,
    );
    if (result != null && result.files.single.path != null) {
      final file = result.files.single;
      await provider.selectVideo(
        VideoFileDetails(
          path: file.path!,
          name: file.name,
          sizeInBytes: file.size,
        ),
      );
      if (context.mounted) {
        showLiquidToast(
          context,
          provider.tr('Video imported successfully!', 'ទាញយកវីដេអូបានជោគជ័យ!'),
          isSuccess: true,
        );
      }
    }
  }

  Widget _buildStudioTab(BuildContext context, TranslationProvider provider) {
    final isLight = !provider.isDarkMode;
    final textPrimary = isLight ? const Color(0xFF0F172A) : Colors.white;
    final pct = provider.isExporting
        ? provider.exportProgress
        : (provider.isProcessing
            ? provider.overallProgress
            : (provider.status == AppStateStatus.completed ? 1.0 : 0.0));
    final statusText =
        provider.isProcessing || provider.isExporting || provider.status != AppStateStatus.idle
            ? provider.statusMessage
            : provider.tr('Ready', 'រួចរាល់');

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 108),
      physics: const BouncingScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top 4-Step Pipeline Pill Bar (Liquid Glass UI)
          _buildPipelineStepPills(provider),
          const SizedBox(height: 10),

          // 1. Video Player & Import Card (Liquid Glass)
          const VideoUploadCard(),
          const SizedBox(height: 10),

          // 2. Video Edit: Blur Mask & Add Logo right below Video (restored)
          const VideoOverlayCard(),
          const SizedBox(height: 12),

          // 3. Staged Liquid Glass CTA (Import -> Translate Video -> Processing Scene -> Export MP4)
          if (provider.isProcessing || provider.isExporting)
            LiquidGlassCard(
              borderRadius: 20,
              padding: const EdgeInsets.all(14),
              tintColor: provider.isExporting ? const Color(0xFF10B981) : const Color(0xFF7C3AED),
              rimColor: provider.isExporting ? const Color(0xFF34D399) : AppTheme.primary,
              glowing: true,
              child: Row(
                children: [
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        provider.isExporting ? const Color(0xFF10B981) : AppTheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          provider.isExporting
                              ? provider.tr('Rendering Final MP4...', 'កំពុងផលិត MP4...')
                              : provider.tr('AI Processing Scene...', 'កំពុងដំណើរការ AI...'),
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$statusText • ${(pct * 100).round()}%',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isLight ? const Color(0xFF475569) : AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (provider.isProcessing || provider.isExporting)
                    TextButton.icon(
                      onPressed: provider.cancelProcessing,
                      icon: const Icon(Icons.stop_circle_outlined, size: 16, color: AppTheme.accentError),
                      label: Text(
                        provider.tr('Stop', 'បញ្ឈប់'),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.accentError,
                        ),
                      ),
                    ),
                ],
              ),
            )
          else if (provider.selectedVideo == null)
            InkWell(
              onTap: () => _pickVideoDirect(context, provider),
              borderRadius: BorderRadius.circular(18),
              child: LiquidGlassCard(
                borderRadius: 18,
                padding: const EdgeInsets.symmetric(vertical: 14),
                tintColor: const Color(0xFF635BFF),
                rimColor: const Color(0xFF8B7CFF),
                glowing: true,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.folder_open_rounded, size: 19, color: textPrimary),
                    const SizedBox(width: 8),
                    Text(
                      provider.tr('Import Video', 'បញ្ចូលវីដេអូ'),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else if (provider.result == null && provider.dubbedAudioPath == null)
            InkWell(
              onTap: () async {
                await provider.startTranslation();
                if (!context.mounted) return;
                if (provider.status == AppStateStatus.completed) {
                  showLiquidToast(
                    context,
                    provider.tr(
                      'Translation & dubbing complete! Ready to export.',
                      'បកប្រែ និងបញ្ចូលសំឡេងជោគជ័យ! រួចរាល់សម្រាប់នាំចេញ។',
                    ),
                    isSuccess: true,
                  );
                } else if (provider.status == AppStateStatus.error &&
                    (provider.errorMessage ?? '').isNotEmpty) {
                  showLiquidToast(context, provider.errorMessage!, isError: true);
                }
              },
              borderRadius: BorderRadius.circular(18),
              child: LiquidGlassCard(
                borderRadius: 18,
                padding: const EdgeInsets.symmetric(vertical: 14),
                tintColor: const Color(0xFF8B5CF6),
                rimColor: const Color(0xFFEC4899),
                glowing: true,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.auto_awesome, size: 19, color: textPrimary),
                    const SizedBox(width: 8),
                    Text(
                      provider.tr('Translate Video', 'បកប្រែវីដេអូ'),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () async {
                      try {
                        final res = await provider.exportVideo();
                        if (res != null && context.mounted) {
                          showLiquidToast(
                            context,
                            provider.tr(
                              'Video exported to Gallery successfully!',
                              'នាំចេញវីដេអូទៅ Gallery ជោគជ័យ!',
                            ),
                            isSuccess: true,
                          );
                        }
                      } catch (e) {
                        if (context.mounted) {
                          showLiquidToast(context, 'Export error: $e', isError: true);
                        }
                      }
                    },
                    borderRadius: BorderRadius.circular(18),
                    child: LiquidGlassCard(
                      borderRadius: 18,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      tintColor: const Color(0xFF10B981),
                      rimColor: const Color(0xFF34D399),
                      glowing: true,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.download_rounded, size: 19, color: textPrimary),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              provider.tr('Export MP4 (Original Quality)', 'នាំចេញ MP4 (គុណភាពដើម)'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (provider.lastExportResult != null) ...[
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: () => SharePlus.instance.share(
                      ShareParams(files: [XFile(provider.lastExportResult!.filePath, mimeType: 'video/mp4')]),
                    ),
                    borderRadius: BorderRadius.circular(18),
                    child: LiquidGlassCard(
                      borderRadius: 18,
                      padding: const EdgeInsets.all(14),
                      tintColor: const Color(0xFF0EA5E9),
                      rimColor: const Color(0xFF38BDF8),
                      child: Icon(Icons.share_rounded, size: 20, color: textPrimary),
                    ),
                  ),
                ],
                const SizedBox(width: 8),
                InkWell(
                  onTap: provider.reset,
                  borderRadius: BorderRadius.circular(18),
                  child: LiquidGlassCard(
                    borderRadius: 18,
                    padding: const EdgeInsets.all(14),
                    child: Icon(Icons.refresh_rounded, size: 20, color: textPrimary),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _MandatoryApiKeyDialog extends StatefulWidget {
  final TranslationProvider provider;

  const _MandatoryApiKeyDialog({required this.provider});

  @override
  State<_MandatoryApiKeyDialog> createState() => _MandatoryApiKeyDialogState();
}

class _MandatoryApiKeyDialogState extends State<_MandatoryApiKeyDialog> {
  final _geminiCtrl = TextEditingController();
  final _groqCtrl = TextEditingController();
  String? _err;

  @override
  void dispose() {
    _geminiCtrl.dispose();
    _groqCtrl.dispose();
    super.dispose();
  }

  Future<void> _openPortal(String url) async {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  Future<void> _saveAndContinue() async {
    final s = widget.provider.settings;
    final gKey = _geminiCtrl.text.trim();
    final qKey = _groqCtrl.text.trim();

    final nextGemini = gKey.isNotEmpty ? [gKey, ...s.geminiApiKeys] : s.geminiApiKeys;
    final nextGroq = qKey.isNotEmpty ? [qKey, ...s.groqApiKeys] : s.groqApiKeys;

    if (nextGemini.isEmpty || nextGroq.isEmpty) {
      setState(() {
        _err = 'សូមបញ្ចូលទាំង Gemini API Key និង Groq API Key ជាមុនសិន!';
      });
      return;
    }

    await widget.provider.updateSettings(
      s.copyWith(geminiApiKeys: nextGemini, groqApiKeys: nextGroq),
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.provider.settings;
    final hasGemini = s.geminiApiKeys.isNotEmpty;
    final hasGroq = s.groqApiKeys.isNotEmpty;

    return AlertDialog(
      backgroundColor: const Color(0xFF0D172A),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: AppTheme.primary.withValues(alpha: 0.45)),
      ),
      title: const Row(
        children: [
          Icon(Icons.vpn_key_rounded, color: AppTheme.primary, size: 22),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'តម្រូវឱ្យបញ្ចូល API Keys',
              style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'ដើម្បីបកប្រែលឿន និងច្បាស់ សូមបញ្ចូល Gemini + Groq API Key (ឥតគិតថ្លៃ)៖',
              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
            ),
            const SizedBox(height: 12),
            if (!hasGemini) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Gemini API Key', style: TextStyle(fontSize: 12, color: Colors.white)),
                  TextButton(
                    onPressed: () => _openPortal('https://aistudio.google.com/apikey'),
                    style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: Size.zero),
                    child: const Text('Get Key ↗', style: TextStyle(fontSize: 11.5)),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              TextField(
                controller: _geminiCtrl,
                decoration: const InputDecoration(hintText: 'AIza...', isDense: true),
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
            ],
            if (!hasGroq) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Groq API Key (Fast STT)', style: TextStyle(fontSize: 12, color: Colors.white)),
                  TextButton(
                    onPressed: () => _openPortal('https://console.groq.com/keys'),
                    style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: Size.zero),
                    child: const Text('Get Key ↗', style: TextStyle(fontSize: 11.5)),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              TextField(
                controller: _groqCtrl,
                decoration: const InputDecoration(hintText: 'gsk_...', isDense: true),
                style: const TextStyle(fontSize: 13),
              ),
            ],
            if (_err != null) ...[
              const SizedBox(height: 10),
              Text(_err!, style: const TextStyle(fontSize: 11.5, color: AppTheme.accentError)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            await widget.provider.updateSettings(s.copyWith(enableSyncVoice: true));
            if (context.mounted) Navigator.of(context).pop();
          },
          child: const Text('Use Sync Voice (No Key)', style: TextStyle(fontSize: 12)),
        ),
        ElevatedButton(
          onPressed: _saveAndContinue,
          child: const Text('Save Keys'),
        ),
      ],
    );
  }
}
