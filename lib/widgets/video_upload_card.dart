import 'dart:io';
import 'dart:ui';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';
import '../models/translation_model.dart';
import '../providers/translation_provider.dart';
import '../theme/app_theme.dart';
import 'liquid_glass.dart';
import 'video_scan_overlay.dart';

class VideoUploadCard extends StatefulWidget {
  const VideoUploadCard({super.key});

  @override
  State<VideoUploadCard> createState() => _VideoUploadCardState();
}

class _VideoUploadCardState extends State<VideoUploadCard> {
  VideoPlayerController? _controller;
  String? _loadedPath;
  bool _useDubbedPreview = true;
  double? _dragBlurY;
  double? _dragBlurH;
  double? _dragLogoX;
  double? _dragLogoY;
  double? _dragLogoScale;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _syncPreview(String? path) async {
    if (path == _loadedPath) return;
    _loadedPath = path;
    await _controller?.dispose();
    _controller = null;

    if (path != null && File(path).existsSync()) {
      final ctrl = VideoPlayerController.file(File(path));
      try {
        await ctrl.initialize();
        if (mounted) {
          setState(() => _controller = ctrl);
        } else {
          await ctrl.dispose();
        }
      } catch (_) {
        await ctrl.dispose();
      }
    } else if (mounted) {
      setState(() {});
    }
  }

  String _fmtDuration(Duration d) {
    final total = d.inSeconds;
    final m = (total ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _openFullscreenEditor(TranslationProvider provider) async {
    if (_controller == null || !_controller!.value.isInitialized) return;
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.92),
      builder: (ctx) => _FullscreenVideoOverlayEditor(
        controller: _controller!,
        provider: provider,
        fmtDuration: _fmtDuration,
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _pickVideo(BuildContext context) async {
    final provider = Provider.of<TranslationProvider>(context, listen: false);
    try {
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
    } catch (e) {
      if (!context.mounted) return;
      showLiquidToast(context, 'File selection error: $e', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<TranslationProvider>(context);
    final selectedVideo = provider.selectedVideo;
    final isScanning = provider.isProcessing || provider.isExporting;
    final hasDubPreview = provider.previewVideoPath != null && File(provider.previewVideoPath!).existsSync();
    final effectivePath = (hasDubPreview && _useDubbedPreview) ? provider.previewVideoPath : selectedVideo?.path;

    if (isScanning && _controller != null && _controller!.value.isPlaying) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _controller?.pause();
      });
    }

    if (effectivePath != _loadedPath) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _syncPreview(effectivePath);
      });
    }

    return LiquidGlassCard(
      borderRadius: 24,
      padding: const EdgeInsets.all(12),
      rimColor: isScanning ? AppTheme.primary : Colors.white,
      glowing: isScanning || selectedVideo != null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (selectedVideo == null)
            Container(
              height: 175,
              width: double.infinity,
              decoration: BoxDecoration(
                color: provider.isDarkMode
                    ? Colors.black.withValues(alpha: 0.30)
                    : Colors.white.withValues(alpha: 0.38),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: provider.isDarkMode
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.white.withValues(alpha: 0.65),
                ),
              ),
              child: Stack(
                children: [
                  Positioned(
                    top: 8,
                    left: 8,
                    child: InkWell(
                      onTap: provider.isProcessing ? null : () => _pickVideo(context),
                      borderRadius: BorderRadius.circular(8),
                      child: LiquidGlassCard(
                        borderRadius: 8,
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          Icons.open_in_full_rounded,
                          size: 15,
                          color: provider.isDarkMode ? Colors.white70 : const Color(0xFF334155),
                        ),
                      ),
                    ),
                  ),
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: provider.isDarkMode
                                ? const Color(0xFF1E1B3A)
                                : const Color(0xFF635BFF).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: const Color(0xFF6D5DF6).withValues(alpha: 0.55),
                            ),
                          ),
                          child: const Icon(
                            Icons.movie_creation_outlined,
                            size: 24,
                            color: Color(0xFF6D5DF6),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          provider.tr('Tap below to import a video from your phone',
                              'ចុចខាងក្រោម ដើម្បីជ្រើសវីដេអូពីទូរស័ព្ទ'),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: provider.isDarkMode
                                ? AppTheme.textSecondary
                                : const Color(0xFF334155),
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 10),
                        InkWell(
                          onTap: provider.isProcessing ? null : () => _pickVideo(context),
                          borderRadius: BorderRadius.circular(12),
                          child: LiquidGlassCard(
                            borderRadius: 12,
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
                            tintColor: const Color(0xFF635BFF),
                            rimColor: const Color(0xFF8B7CFF),
                            glowing: true,
                            child: Text(
                              provider.tr('Import Video', 'បញ្ចូលវីដេអូ'),
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: provider.isDarkMode ? Colors.white : const Color(0xFF1E1B4B),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Stack(
                  children: [
                    if (_controller != null && _controller!.value.isInitialized)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          color: Colors.black,
                          constraints: const BoxConstraints(maxHeight: 260),
                          width: double.infinity,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              AspectRatio(
                                aspectRatio: _controller!.value.aspectRatio,
                                child: LayoutBuilder(
                                  builder: (ctx, box) {
                                    final s = provider.settings;
                                    final hasLogo = s.logoPath != null && File(s.logoPath!).existsSync();
                                    final blurH = (_dragBlurH ?? s.blurMaskHeight).clamp(0.05, 0.35);
                                    final blurY = (_dragBlurY ?? s.blurMaskY).clamp(0.0, 1.0 - blurH);
                                    final logoScale = (_dragLogoScale ?? s.logoScale).clamp(0.08, 0.35);
                                    final logoW = (box.maxWidth * logoScale).clamp(24.0, 120.0);
                                    final lx = (_dragLogoX ?? s.logoX).clamp(0.0, 0.92);
                                    final ly = (_dragLogoY ?? s.logoY).clamp(0.0, 0.92);
                                    final logoLeft = (lx * box.maxWidth).clamp(0.0, (box.maxWidth - logoW).clamp(0.0, box.maxWidth));
                                    final logoTop = (ly * box.maxHeight).clamp(0.0, (box.maxHeight - 24.0).clamp(0.0, box.maxHeight));

                                    return Stack(
                                      children: [
                                        GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: isScanning
                                              ? null
                                              : () {
                                                  setState(() {
                                                    _controller!.value.isPlaying
                                                        ? _controller!.pause()
                                                        : _controller!.play();
                                                  });
                                                },
                                          child: VideoPlayer(_controller!),
                                        ),
                                        if (s.enableBlurMask)
                                          Positioned(
                                            left: 0,
                                            right: 0,
                                            top: blurY * box.maxHeight,
                                            height: blurH * box.maxHeight,
                                            child: GestureDetector(
                                              behavior: HitTestBehavior.opaque,
                                              onVerticalDragUpdate: isScanning
                                                  ? null
                                                  : (d) {
                                                      setState(() {
                                                        final cur = _dragBlurY ?? s.blurMaskY;
                                                        _dragBlurY = (cur + d.delta.dy / box.maxHeight)
                                                            .clamp(0.0, 1.0 - blurH);
                                                      });
                                                    },
                                              onVerticalDragEnd: isScanning
                                                  ? null
                                                  : (_) {
                                                      if (_dragBlurY != null) {
                                                        provider.updateSettings(s.copyWith(blurMaskY: _dragBlurY));
                                                        setState(() => _dragBlurY = null);
                                                      }
                                                    },
                                              child: ClipRect(
                                                child: BackdropFilter(
                                                  filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                                                  child: Container(
                                                    decoration: BoxDecoration(
                                                      color: Colors.black.withValues(alpha: 0.22),
                                                      border: isScanning
                                                          ? null
                                                          : Border.symmetric(
                                                              horizontal: BorderSide(
                                                                color: AppTheme.primary.withValues(alpha: 0.7),
                                                                width: 1.2,
                                                              ),
                                                            ),
                                                    ),
                                                    child: isScanning
                                                        ? null
                                                        : Align(
                                                            alignment: Alignment.bottomCenter,
                                                            child: GestureDetector(
                                                              behavior: HitTestBehavior.opaque,
                                                              onVerticalDragUpdate: (d) {
                                                                if (box.maxHeight <= 0) return;
                                                                setState(() {
                                                                  final curH = _dragBlurH ?? s.blurMaskHeight;
                                                                  _dragBlurH = (curH + d.delta.dy / box.maxHeight)
                                                                      .clamp(0.05, 0.35);
                                                                });
                                                              },
                                                              onVerticalDragEnd: (_) {
                                                                if (_dragBlurH != null) {
                                                                  provider.updateSettings(
                                                                      s.copyWith(blurMaskHeight: _dragBlurH));
                                                                  setState(() => _dragBlurH = null);
                                                                }
                                                              },
                                                              onVerticalDragCancel: () {
                                                                if (_dragBlurH != null) {
                                                                  setState(() => _dragBlurH = null);
                                                                }
                                                              },
                                                              child: Padding(
                                                                padding: const EdgeInsets.symmetric(
                                                                    horizontal: 14, vertical: 6),
                                                                child: Container(
                                                                  width: 52,
                                                                  height: 12,
                                                                  decoration: BoxDecoration(
                                                                    color: AppTheme.primary.withValues(alpha: 0.85),
                                                                    borderRadius: BorderRadius.circular(6),
                                                                  ),
                                                                  child: const Center(
                                                                    child: Icon(Icons.drag_handle,
                                                                        size: 11, color: Colors.black),
                                                                  ),
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        if (hasLogo)
                                          Positioned(
                                            left: logoLeft,
                                            top: logoTop,
                                            child: GestureDetector(
                                              behavior: HitTestBehavior.opaque,
                                              onPanUpdate: isScanning
                                                  ? null
                                                  : (d) {
                                                      setState(() {
                                                        final curX = _dragLogoX ?? s.logoX;
                                                        final curY = _dragLogoY ?? s.logoY;
                                                        _dragLogoX = (curX + d.delta.dx / box.maxWidth)
                                                            .clamp(0.0, 0.88);
                                                        _dragLogoY = (curY + d.delta.dy / box.maxHeight)
                                                            .clamp(0.0, 0.88);
                                                      });
                                                    },
                                              onPanEnd: isScanning
                                                  ? null
                                                  : (_) {
                                                      if (_dragLogoX != null || _dragLogoY != null) {
                                                        provider.updateSettings(s.copyWith(
                                                          logoX: _dragLogoX ?? s.logoX,
                                                          logoY: _dragLogoY ?? s.logoY,
                                                        ));
                                                        setState(() {
                                                          _dragLogoX = null;
                                                          _dragLogoY = null;
                                                        });
                                                      }
                                                    },
                                              child: isScanning
                                                  ? Image.file(
                                                      File(s.logoPath!),
                                                      width: logoW,
                                                    )
                                                  : Stack(
                                                      children: [
                                                        Container(
                                                          margin: const EdgeInsets.only(right: 10, bottom: 10),
                                                          decoration: BoxDecoration(
                                                            border: Border.all(
                                                              color: AppTheme.primary.withValues(alpha: 0.75),
                                                              width: 1.2,
                                                            ),
                                                            borderRadius: BorderRadius.circular(6),
                                                          ),
                                                          child: Image.file(
                                                            File(s.logoPath!),
                                                            width: logoW,
                                                          ),
                                                        ),
                                                        Positioned(
                                                          right: 0,
                                                          bottom: 0,
                                                          child: GestureDetector(
                                                            behavior: HitTestBehavior.opaque,
                                                            onPanUpdate: (d) {
                                                              if (box.maxWidth <= 0) return;
                                                              setState(() {
                                                                final curW = (_dragLogoScale ?? s.logoScale) * box.maxWidth;
                                                                final nextW = curW + (d.delta.dx + d.delta.dy) * 0.65;
                                                                _dragLogoScale = (nextW / box.maxWidth).clamp(0.08, 0.35);
                                                              });
                                                            },
                                                            onPanEnd: (_) {
                                                              if (_dragLogoScale != null) {
                                                                provider.updateSettings(
                                                                    s.copyWith(logoScale: _dragLogoScale));
                                                                setState(() => _dragLogoScale = null);
                                                              }
                                                            },
                                                            onPanCancel: () {
                                                              if (_dragLogoScale != null) {
                                                                setState(() => _dragLogoScale = null);
                                                              }
                                                            },
                                                            child: Container(
                                                              width: 22,
                                                              height: 22,
                                                              alignment: Alignment.center,
                                                              child: Container(
                                                                width: 15,
                                                                height: 15,
                                                                decoration: BoxDecoration(
                                                                  color: AppTheme.primary,
                                                                  shape: BoxShape.circle,
                                                                  border: Border.all(color: Colors.black, width: 1.2),
                                                                ),
                                                                child: const Icon(
                                                                  Icons.open_in_full,
                                                                  size: 9,
                                                                  color: Colors.black,
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                            ),
                                          ),
                                        if (!isScanning &&
                                            (_dragBlurY != null ||
                                                _dragBlurH != null ||
                                                _dragLogoX != null ||
                                                _dragLogoY != null ||
                                                _dragLogoScale != null))
                                          Positioned(
                                            top: 6,
                                            left: 6,
                                            right: 6,
                                            child: IgnorePointer(
                                              child: Center(
                                                child: Container(
                                                  padding: const EdgeInsets.symmetric(
                                                      horizontal: 8, vertical: 3),
                                                  decoration: BoxDecoration(
                                                    color: Colors.black.withValues(alpha: 0.78),
                                                    borderRadius: BorderRadius.circular(10),
                                                    border: Border.all(
                                                      color: AppTheme.primary.withValues(alpha: 0.65),
                                                      width: 0.8,
                                                    ),
                                                  ),
                                                  child: Text(
                                                    (_dragBlurY != null || _dragBlurH != null)
                                                        ? 'Blur Y:${(blurY * 100).round()}% H:${(blurH * 100).round()}%'
                                                        : 'Logo X:${(lx * 100).round()}% Y:${(ly * 100).round()}% (${(logoScale * 100).round()}%)',
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 10,
                                                      fontWeight: FontWeight.w600,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    );
                                  },
                                ),
                              ),
                              if (!isScanning && hasDubPreview)
                                Positioned(
                                  top: 8,
                                  left: 8,
                                  child: InkWell(
                                    onTap: () => setState(() => _useDubbedPreview = !_useDubbedPreview),
                                    borderRadius: BorderRadius.circular(10),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: _useDubbedPreview
                                            ? AppTheme.accentSuccess.withValues(alpha: 0.85)
                                            : Colors.black.withValues(alpha: 0.72),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: _useDubbedPreview
                                              ? AppTheme.accentSuccess
                                              : Colors.white.withValues(alpha: 0.3),
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            _useDubbedPreview ? Icons.volume_up_rounded : Icons.videocam_outlined,
                                            size: 13,
                                            color: _useDubbedPreview ? Colors.black : Colors.white,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            _useDubbedPreview ? 'Dubbed Voice' : 'Original',
                                            style: TextStyle(
                                              color: _useDubbedPreview ? Colors.black : Colors.white,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              if (!isScanning)
                                Positioned(
                                  top: 8,
                                  right: 8,
                                  child: InkWell(
                                    onTap: () => _openFullscreenEditor(provider),
                                    borderRadius: BorderRadius.circular(10),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(alpha: 0.72),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: AppTheme.primary.withValues(alpha: 0.65)),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.open_in_full_rounded, size: 13, color: AppTheme.primary),
                                          SizedBox(width: 4),
                                          Text(
                                            'Edit',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      )
                    else
                      Container(
                        height: 150,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceElevated,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Center(
                          child: Icon(Icons.movie_creation_outlined, size: 44, color: AppTheme.primary),
                        ),
                      ),
                    VideoScanOverlay(
                      isActive: isScanning,
                      progress: provider.isExporting ? provider.exportProgress : provider.overallProgress,
                      statusText: provider.statusMessage,
                      badgeLabel: provider.isExporting ? 'RENDERING MP4' : 'AI SCANNING',
                      onCancel: (provider.isProcessing || provider.isExporting)
                          ? provider.cancelProcessing
                          : null,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(Icons.video_file_rounded, color: AppTheme.primary, size: 17),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        selectedVideo.name,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
                    _metaPill(selectedVideo.formattedSize),
                    const SizedBox(width: 4),
                    _metaPill(selectedVideo.formattedDuration),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                      icon: const Icon(Icons.close_rounded, color: AppTheme.textMuted, size: 18),
                      onPressed: isScanning ? null : provider.clearVideo,
                    ),
                  ],
                ),
              ],
            ),
          const SizedBox(height: 6),
          _buildReferencePlayerBar(context, provider, hasDubPreview, isScanning),
        ],
      ),
    );
  }

  Widget _buildReferencePlayerBar(
    BuildContext context,
    TranslationProvider provider,
    bool hasDubPreview,
    bool isScanning,
  ) {
    final ctrl = _controller;
    final ready = ctrl != null && ctrl.value.isInitialized && !isScanning;

    Widget buildBar(Duration pos, Duration dur, bool playing) {
      final durMs = dur.inMilliseconds.clamp(1, 86400000);
      final posMs = pos.inMilliseconds.clamp(0, durMs);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
            ),
            child: Slider(
              value: ready ? posMs.toDouble() : 0.0,
              min: 0.0,
              max: ready ? durMs.toDouble() : 1.0,
              activeColor: const Color(0xFF7C5CFF),
              inactiveColor: Colors.white.withValues(alpha: 0.85),
              onChanged: ready
                  ? (v) => ctrl.seekTo(Duration(milliseconds: v.round()))
                  : null,
            ),
          ),
          Row(
            children: [
              InkWell(
                onTap: ready
                    ? () => playing ? ctrl.pause() : ctrl.play()
                    : (provider.selectedVideo == null && !isScanning
                        ? () => _pickVideo(context)
                        : null),
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [Color(0xFF38BDF8), Color(0xFF6366F1)],
                    ),
                  ),
                  child: Icon(
                    playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${_fmtDuration(pos)}  /  ${_fmtDuration(dur)}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: provider.isDarkMode ? AppTheme.textSecondary : const Color(0xFF334155),
                ),
              ),
              const Spacer(),
              InkWell(
                onTap: provider.isProcessing
                    ? null
                    : () => provider.toggleSubtitles(!provider.generateSubtitles),
                borderRadius: BorderRadius.circular(10),
                child: LiquidGlassCard(
                  borderRadius: 10,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  tintColor: provider.generateSubtitles ? const Color(0xFF0EA5E9) : null,
                  rimColor: provider.generateSubtitles ? const Color(0xFF38BDF8) : null,
                  glowing: provider.generateSubtitles,
                  child: Text(
                    'CC',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: provider.generateSubtitles
                          ? (provider.isDarkMode ? const Color(0xFF38BDF8) : const Color(0xFF0369A1))
                          : (provider.isDarkMode ? Colors.white70 : const Color(0xFF334155)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              InkWell(
                onTap: hasDubPreview
                    ? () => setState(() => _useDubbedPreview = !_useDubbedPreview)
                    : () {
                        showLiquidToast(
                          context,
                          provider.tr(
                            'Tap "Translate Video" first to preview dubbed audio.',
                            'សូមចុច "បកប្រែវីដេអូ" ជាមុនសិន ដើម្បីស្ដាប់សាកល្បង។',
                          ),
                        );
                      },
                borderRadius: BorderRadius.circular(10),
                child: LiquidGlassCard(
                  borderRadius: 10,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  tintColor: (hasDubPreview && _useDubbedPreview) ? const Color(0xFF7C3AED) : null,
                  rimColor: (hasDubPreview && _useDubbedPreview) ? const Color(0xFFA855F7) : null,
                  glowing: hasDubPreview && _useDubbedPreview,
                  child: Text(
                    (hasDubPreview && _useDubbedPreview)
                        ? provider.tr('Dubbed', 'សំឡេងខ្មែរ')
                        : provider.tr('Preview Dub', 'ស្ដាប់សាកល្បង'),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: (hasDubPreview && _useDubbedPreview)
                          ? (provider.isDarkMode ? Colors.white : const Color(0xFF4C1D95))
                          : (provider.isDarkMode ? AppTheme.textSecondary : const Color(0xFF334155)),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      );
    }

    if (!ready) {
      return buildBar(Duration.zero, Duration.zero, false);
    }
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: ctrl,
      builder: (_, val, _) => buildBar(val.position, val.duration, val.isPlaying),
    );
  }

  Widget _metaPill(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: AppTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppTheme.surfaceBorder),
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: AppTheme.textSecondary),
      ),
    );
  }
}

class _FullscreenVideoOverlayEditor extends StatefulWidget {
  final VideoPlayerController controller;
  final TranslationProvider provider;
  final String Function(Duration) fmtDuration;

  const _FullscreenVideoOverlayEditor({
    required this.controller,
    required this.provider,
    required this.fmtDuration,
  });

  @override
  State<_FullscreenVideoOverlayEditor> createState() => _FullscreenVideoOverlayEditorState();
}

class _FullscreenVideoOverlayEditorState extends State<_FullscreenVideoOverlayEditor> {
  double? _dragBlurY;
  double? _dragBlurH;
  double? _dragLogoX;
  double? _dragLogoY;
  double? _dragLogoScale;

  @override
  Widget build(BuildContext context) {
    final s = widget.provider.settings;
    final hasLogo = s.logoPath != null && File(s.logoPath!).existsSync();
    final blurH = (_dragBlurH ?? s.blurMaskHeight).clamp(0.05, 0.35);
    final blurY = (_dragBlurY ?? s.blurMaskY).clamp(0.0, 1.0 - blurH);
    final logoScale = (_dragLogoScale ?? s.logoScale).clamp(0.08, 0.35);
    final lx = (_dragLogoX ?? s.logoX).clamp(0.0, 0.92);
    final ly = (_dragLogoY ?? s.logoY).clamp(0.0, 0.92);

    return Dialog.fullscreen(
      backgroundColor: const Color(0xFF070D18),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  const Icon(Icons.tune_rounded, color: AppTheme.primary, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Edit Blur Mask & Logo',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.check_rounded, size: 16),
                    label: const Text('Done'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.primary,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: AspectRatio(
                    aspectRatio: widget.controller.value.aspectRatio,
                    child: LayoutBuilder(
                      builder: (ctx, box) {
                        final logoW = (box.maxWidth * logoScale).clamp(32.0, 220.0);
                        final logoLeft = (lx * box.maxWidth).clamp(0.0, (box.maxWidth - logoW).clamp(0.0, box.maxWidth));
                        final logoTop = (ly * box.maxHeight).clamp(0.0, (box.maxHeight - 32.0).clamp(0.0, box.maxHeight));

                        return Stack(
                          children: [
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                setState(() {
                                  widget.controller.value.isPlaying
                                      ? widget.controller.pause()
                                      : widget.controller.play();
                                });
                              },
                              child: VideoPlayer(widget.controller),
                            ),
                            if (s.enableBlurMask)
                              Positioned(
                                left: 0,
                                right: 0,
                                top: blurY * box.maxHeight,
                                height: blurH * box.maxHeight,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onVerticalDragUpdate: (d) {
                                    setState(() {
                                      final cur = _dragBlurY ?? s.blurMaskY;
                                      _dragBlurY = (cur + d.delta.dy / box.maxHeight).clamp(0.0, 1.0 - blurH);
                                    });
                                  },
                                  onVerticalDragEnd: (_) {
                                    if (_dragBlurY != null) {
                                      widget.provider.updateSettings(s.copyWith(blurMaskY: _dragBlurY));
                                      setState(() => _dragBlurY = null);
                                    }
                                  },
                                  child: ClipRect(
                                    child: BackdropFilter(
                                      filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                                      child: Container(
                                        decoration: BoxDecoration(
                                          color: Colors.black.withValues(alpha: 0.22),
                                          border: Border.symmetric(
                                            horizontal: BorderSide(
                                              color: AppTheme.primary.withValues(alpha: 0.85),
                                              width: 1.5,
                                            ),
                                          ),
                                        ),
                                        child: Align(
                                          alignment: Alignment.bottomCenter,
                                          child: GestureDetector(
                                            behavior: HitTestBehavior.opaque,
                                            onVerticalDragUpdate: (d) {
                                              if (box.maxHeight <= 0) return;
                                              setState(() {
                                                final curH = _dragBlurH ?? s.blurMaskHeight;
                                                _dragBlurH = (curH + d.delta.dy / box.maxHeight).clamp(0.05, 0.35);
                                              });
                                            },
                                            onVerticalDragEnd: (_) {
                                              if (_dragBlurH != null) {
                                                widget.provider.updateSettings(s.copyWith(blurMaskHeight: _dragBlurH));
                                                setState(() => _dragBlurH = null);
                                              }
                                            },
                                            child: Padding(
                                              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                                              child: Container(
                                                width: 68,
                                                height: 16,
                                                decoration: BoxDecoration(
                                                  color: AppTheme.primary,
                                                  borderRadius: BorderRadius.circular(8),
                                                ),
                                                child: const Center(
                                                  child: Icon(Icons.drag_handle, size: 13, color: Colors.black),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (hasLogo)
                              Positioned(
                                left: logoLeft,
                                top: logoTop,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onPanUpdate: (d) {
                                    setState(() {
                                      final curX = _dragLogoX ?? s.logoX;
                                      final curY = _dragLogoY ?? s.logoY;
                                      _dragLogoX = (curX + d.delta.dx / box.maxWidth).clamp(0.0, 0.88);
                                      _dragLogoY = (curY + d.delta.dy / box.maxHeight).clamp(0.0, 0.88);
                                    });
                                  },
                                  onPanEnd: (_) {
                                    if (_dragLogoX != null || _dragLogoY != null) {
                                      widget.provider.updateSettings(s.copyWith(
                                        logoX: _dragLogoX ?? s.logoX,
                                        logoY: _dragLogoY ?? s.logoY,
                                      ));
                                      setState(() {
                                        _dragLogoX = null;
                                        _dragLogoY = null;
                                      });
                                    }
                                  },
                                  child: Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      Container(
                                        margin: const EdgeInsets.all(8),
                                        decoration: BoxDecoration(
                                          border: Border.all(color: AppTheme.primary, width: 1.5),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Image.file(File(s.logoPath!), width: logoW),
                                      ),
                                      // 4-corner resize handles (standard CapCut-style)
                                      _logoCornerHandle(top: 0, left: 0, dxSign: -1, dySign: -1, box: box, s: s),
                                      _logoCornerHandle(top: 0, right: 0, dxSign: 1, dySign: -1, box: box, s: s),
                                      _logoCornerHandle(bottom: 0, left: 0, dxSign: -1, dySign: 1, box: box, s: s),
                                      _logoCornerHandle(bottom: 0, right: 0, dxSign: 1, dySign: 1, box: box, s: s),
                                    ],
                                  ),
                                ),
                              ),
                            Positioned(
                              top: 8,
                              left: 8,
                              right: 8,
                              child: IgnorePointer(
                                child: Center(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: 0.72),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: AppTheme.primary.withValues(alpha: 0.5)),
                                    ),
                                    child: Text(
                                      'Blur Y:${(blurY * 100).round()}% H:${(blurH * 100).round()}%'
                                      '${hasLogo ? '  •  Logo ${(logoScale * 100).round()}%' : ''}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
              child: ValueListenableBuilder<VideoPlayerValue>(
                valueListenable: widget.controller,
                builder: (ctx, val, _) {
                  final durMs = val.duration.inMilliseconds.clamp(1, 86400000);
                  final posMs = val.position.inMilliseconds.clamp(0, durMs);
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          icon: Icon(
                            val.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                            color: AppTheme.primary,
                          ),
                          onPressed: () {
                            val.isPlaying ? widget.controller.pause() : widget.controller.play();
                          },
                        ),
                        Text(
                          widget.fmtDuration(val.position),
                          style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                        ),
                        Expanded(
                          child: Slider(
                            value: posMs.toDouble(),
                            min: 0.0,
                            max: durMs.toDouble(),
                            activeColor: AppTheme.primary,
                            inactiveColor: Colors.white.withValues(alpha: 0.2),
                            onChanged: (v) {
                              widget.controller.seekTo(Duration(milliseconds: v.round()));
                            },
                          ),
                        ),
                        Text(
                          widget.fmtDuration(val.duration),
                          style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _logoCornerHandle({
    double? top,
    double? bottom,
    double? left,
    double? right,
    required double dxSign,
    required double dySign,
    required BoxConstraints box,
    required dynamic s,
  }) {
    return Positioned(
      top: top,
      bottom: bottom,
      left: left,
      right: right,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanUpdate: (d) {
          if (box.maxWidth <= 0) return;
          setState(() {
            final curW = (_dragLogoScale ?? (s.logoScale as double)) * box.maxWidth;
            final delta = (d.delta.dx * dxSign + d.delta.dy * dySign) * 0.65;
            final nextW = curW + delta;
            _dragLogoScale = (nextW / box.maxWidth).clamp(0.08, 0.40);
          });
        },
        onPanEnd: (_) {
          if (_dragLogoScale != null) {
            widget.provider.updateSettings(s.copyWith(logoScale: _dragLogoScale));
            setState(() => _dragLogoScale = null);
          }
        },
        child: Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          child: Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: AppTheme.primary, width: 2),
              boxShadow: [
                BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 4),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
