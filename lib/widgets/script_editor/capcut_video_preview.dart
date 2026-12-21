import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../models/translation_model.dart';
import '../../theme/app_theme.dart';
import '../liquid_glass.dart';

/// CapCut-style video preview area (~32% screen height) with live subtitle overlay,
/// Play/Pause control, and timestamp synced with the timeline playhead.
class CapCutVideoPreview extends StatefulWidget {
  final String? videoPath;
  final double totalDurationSec;
  final double playheadSec;
  final bool isSeekingFromTimeline;
  final List<TimedSegment> segments;
  final ValueChanged<double> onPlaybackPositionChanged;
  final String emptyLabel;

  const CapCutVideoPreview({
    super.key,
    required this.videoPath,
    required this.totalDurationSec,
    required this.playheadSec,
    required this.isSeekingFromTimeline,
    required this.segments,
    required this.onPlaybackPositionChanged,
    required this.emptyLabel,
  });

  @override
  State<CapCutVideoPreview> createState() => _CapCutVideoPreviewState();
}

class _CapCutVideoPreviewState extends State<CapCutVideoPreview> {
  VideoPlayerController? _controller;
  String? _loadedPath;
  bool _isPlaying = false;
  DateTime _lastSeekAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _initControllerIfNeeded();
  }

  @override
  void didUpdateWidget(covariant CapCutVideoPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.videoPath != _loadedPath) {
      _initControllerIfNeeded();
    } else if (widget.isSeekingFromTimeline &&
        _controller != null &&
        _controller!.value.isInitialized) {
      final now = DateTime.now();
      if (now.difference(_lastSeekAt).inMilliseconds >= 60) {
        _lastSeekAt = now;
        final target = Duration(milliseconds: (widget.playheadSec * 1000).round());
        _controller!.seekTo(target);
      }
    }
  }

  Future<void> _initControllerIfNeeded() async {
    final path = widget.videoPath;
    if (path == _loadedPath) return;
    _loadedPath = path;

    final prev = _controller;
    _controller = null;
    if (prev != null) {
      prev.removeListener(_onVideoTick);
      await prev.dispose();
    }

    if (path == null || !File(path).existsSync()) {
      if (mounted) setState(() => _isPlaying = false);
      return;
    }

    try {
      final ctrl = VideoPlayerController.file(File(path));
      await ctrl.initialize();
      if (!mounted || _loadedPath != path) {
        await ctrl.dispose();
        return;
      }
      ctrl.addListener(_onVideoTick);
      setState(() {
        _controller = ctrl;
        _isPlaying = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isPlaying = false);
    }
  }

  void _onVideoTick() {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized || !mounted) return;
    final playing = ctrl.value.isPlaying;
    if (playing != _isPlaying) {
      setState(() => _isPlaying = playing);
    }
    if (playing && !widget.isSeekingFromTimeline) {
      final sec = ctrl.value.position.inMilliseconds / 1000.0;
      widget.onPlaybackPositionChanged(sec);
    }
  }

  @override
  void dispose() {
    _controller?.removeListener(_onVideoTick);
    _controller?.dispose();
    super.dispose();
  }

  String _fmtClock(double sec) {
    final total = sec.isFinite ? sec.round().clamp(0, 359999) : 0;
    final m = (total ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String? _activeSubtitle() {
    for (final seg in widget.segments) {
      if (widget.playheadSec >= seg.start && widget.playheadSec <= seg.end) {
        final t = seg.translatedText.trim().isNotEmpty
            ? seg.translatedText.trim()
            : seg.text.trim();
        if (t.isNotEmpty) return t;
      }
    }
    return null;
  }

  Future<void> _togglePlay() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    if (ctrl.value.isPlaying) {
      await ctrl.pause();
    } else {
      await ctrl.seekTo(
        Duration(milliseconds: (widget.playheadSec * 1000).round()),
      );
      await ctrl.play();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _controller;
    final initialized = ctrl != null && ctrl.value.isInitialized;
    final totalSec = initialized
        ? ctrl.value.duration.inMilliseconds / 1000.0
        : widget.totalDurationSec;
    final subtitle = _activeSubtitle();

    return LiquidGlassCard(
      borderRadius: 18,
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: double.infinity,
              height: double.infinity,
              color: Colors.black.withValues(alpha: 0.72),
              child: initialized
                  ? Center(
                      child: AspectRatio(
                        aspectRatio: ctrl.value.aspectRatio > 0
                            ? ctrl.value.aspectRatio
                            : 16 / 9,
                        child: VideoPlayer(ctrl),
                      ),
                    )
                  : Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.movie_creation_outlined,
                            size: 34,
                            color: Colors.white.withValues(alpha: 0.45),
                          ),
                          const SizedBox(height: 6),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            child: Text(
                              widget.emptyLabel,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.white.withValues(alpha: 0.65),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
            if (subtitle != null)
              Positioned(
                left: 14,
                right: 14,
                bottom: 40,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.68),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                    ),
                    child: Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                      ),
                    ),
                  ),
                ),
              ),
            Positioned(
              left: 10,
              right: 10,
              bottom: 6,
              child: Row(
                children: [
                  Material(
                    color: Colors.black.withValues(alpha: 0.52),
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: initialized ? _togglePlay : null,
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          _isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                          size: 20,
                          color: initialized ? AppTheme.primary : Colors.white38,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.52),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${_fmtClock(widget.playheadSec)} / ${_fmtClock(totalSec)}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
