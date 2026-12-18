import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';
import '../providers/translation_provider.dart';
import '../services/ffmpeg_service.dart';
import '../theme/app_theme.dart';
import '../widgets/liquid_glass.dart';

class MyVideosScreen extends StatefulWidget {
  const MyVideosScreen({super.key});

  @override
  State<MyVideosScreen> createState() => _MyVideosScreenState();
}

class _MyVideosScreenState extends State<MyVideosScreen> {
  final FfmpegService _ffmpeg = FfmpegService();
  final Map<String, Future<String?>> _thumbFutures = {};

  Future<String?> _getThumb(String path) {
    return _thumbFutures.putIfAbsent(path, () => _ffmpeg.generateThumbnail(path));
  }

  String _formatDate(int ms) {
    if (ms <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${dt.year}-$m-$d $hh:$mm';
  }

  void _previewVideo(BuildContext context, ExportedVideoItem item) {
    showDialog(
      context: context,
      builder: (_) => _VideoPreviewDialog(item: item),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<TranslationProvider>(context);
    final videos = provider.myVideos;
    final isLight = !provider.isDarkMode;
    final textPrimary = isLight ? const Color(0xFF0F172A) : Colors.white;
    final textSub = isLight ? const Color(0xFF475569) : AppTheme.textSecondary;

    if (videos.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: LiquidGlassCard(
            borderRadius: 26,
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.video_library_outlined, size: 48,
                    color: isLight ? AppTheme.studioIndigo : AppTheme.primary),
                const SizedBox(height: 12),
                Text(
                  provider.tr('No Generated Videos Yet', 'មិនទាន់មានវីដេអូដែលបាននាំចេញទេ'),
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: textPrimary),
                ),
                const SizedBox(height: 6),
                Text(
                  provider.tr(
                    'Translated & exported MP4 videos will appear here so you can play or share them anytime.',
                    'វីដេអូ MP4 ដែលបានបកប្រែ និងនាំចេញរួច នឹងបង្ហាញនៅទីនេះសម្រាប់ចាក់មើល ឬចែករំលែក។',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: textSub),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 108),
      physics: const BouncingScrollPhysics(),
      itemCount: videos.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, idx) {
        final item = videos[idx];
        return LiquidGlassCard(
          borderRadius: 22,
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              InkWell(
                onTap: () => _previewVideo(context, item),
                borderRadius: BorderRadius.circular(14),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(
                    width: 96,
                    height: 62,
                    child: FutureBuilder<String?>(
                      future: _getThumb(item.filePath),
                      builder: (context, snap) {
                        final thumbPath = snap.data;
                        return Stack(
                          fit: StackFit.expand,
                          children: [
                            if (thumbPath != null && File(thumbPath).existsSync())
                              Image.file(File(thumbPath), fit: BoxFit.cover)
                            else
                              Container(
                                decoration: const BoxDecoration(gradient: AppTheme.brandGradient),
                              ),
                            Container(
                              color: Colors.black.withValues(alpha: 0.28),
                              child: const Center(
                                child: Icon(Icons.play_circle_filled, color: Colors.white, size: 30),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: InkWell(
                  onTap: () => _previewVideo(context, item),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.fileName,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${item.formattedSize} • ${_formatDate(item.createdAtMs)}',
                        style: TextStyle(fontSize: 11.5, color: textSub),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Share video',
                icon: const Icon(Icons.share_rounded, color: AppTheme.primary, size: 20),
                onPressed: () {
                  SharePlus.instance.share(
                    ShareParams(
                      files: [XFile(item.filePath)],
                      text: item.fileName,
                    ),
                  );
                },
              ),
              IconButton(
                tooltip: 'Delete video',
                icon: const Icon(Icons.delete_outline_rounded, color: AppTheme.accentError, size: 20),
                onPressed: () => provider.deleteMyVideo(item),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _VideoPreviewDialog extends StatefulWidget {
  final ExportedVideoItem item;

  const _VideoPreviewDialog({required this.item});

  @override
  State<_VideoPreviewDialog> createState() => _VideoPreviewDialogState();
}

class _VideoPreviewDialogState extends State<_VideoPreviewDialog> {
  VideoPlayerController? _controller;

  @override
  void initState() {
    super.initState();
    if (File(widget.item.filePath).existsSync()) {
      final ctrl = VideoPlayerController.file(File(widget.item.filePath));
      ctrl.initialize().then((_) {
        if (!mounted) {
          ctrl.dispose();
          return;
        }
        setState(() => _controller = ctrl);
        ctrl.play();
      });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      child: LiquidGlassCard(
        borderRadius: 24,
        padding: const EdgeInsets.all(14),
        glowing: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.item.fileName,
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Colors.white),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, color: Colors.white70),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_controller != null && _controller!.value.isInitialized)
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 360),
                  child: AspectRatio(
                    aspectRatio: _controller!.value.aspectRatio,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        VideoPlayer(_controller!),
                        IconButton(
                          iconSize: 48,
                          color: Colors.white.withValues(alpha: 0.85),
                          icon: Icon(
                            _controller!.value.isPlaying
                                ? Icons.pause_circle_filled
                                : Icons.play_circle_filled,
                          ),
                          onPressed: () {
                            setState(() {
                              _controller!.value.isPlaying
                                  ? _controller!.pause()
                                  : _controller!.play();
                            });
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              const SizedBox(
                height: 180,
                child: Center(child: CircularProgressIndicator(color: AppTheme.primary)),
              ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () {
                  SharePlus.instance.share(
                    ShareParams(files: [XFile(widget.item.filePath)], text: widget.item.fileName),
                  );
                },
                icon: const Icon(Icons.share_rounded, size: 18),
                label: const Text('Share Video'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
