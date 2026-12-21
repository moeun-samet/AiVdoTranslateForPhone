import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:video_player/video_player.dart';

import '../../models/translation_model.dart';
import '../../theme/app_theme.dart';

/// CapCut-style pure-black video preview + transport bar (timestamp left, centered Play/Pause).
class CapCutVideoPreview extends StatefulWidget {
  final String? videoPath;
  final double totalDurationSec;
  final ValueNotifier<double> playheadNotifier;
  final bool isSeekingFromTimeline;
  final List<TimedSegment> segments;
  final Widget? trailingTransportWidget;
  final String emptyLabel;

  const CapCutVideoPreview({
    super.key,
    required this.videoPath,
    required this.totalDurationSec,
    required this.playheadNotifier,
    required this.isSeekingFromTimeline,
    required this.segments,
    this.trailingTransportWidget,
    required this.emptyLabel,
  });

  @override
  State<CapCutVideoPreview> createState() => _CapCutVideoPreviewState();
}

class _CapCutVideoPreviewState extends State<CapCutVideoPreview>
    with SingleTickerProviderStateMixin {
  VideoPlayerController? _controller;
  String? _loadedPath;
  bool _isPlaying = false;
  DateTime _lastSeekAt = DateTime.fromMillisecondsSinceEpoch(0);
  late final Ticker _ticker;
  Duration _lastElapsed = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onFrameTick);
    widget.playheadNotifier.addListener(_onExternalPlayheadChanged);
    _initControllerIfNeeded();
  }

  void _onFrameTick(Duration elapsed) {
    if (!_isPlaying || widget.isSeekingFromTimeline) {
      _lastElapsed = elapsed;
      return;
    }
    final dt = (elapsed - _lastElapsed).inMicroseconds / 1000000.0;
    _lastElapsed = elapsed;
    if (dt <= 0 || dt > 0.25) return;

    final maxDur = (_controller != null && _controller!.value.isInitialized)
        ? _controller!.value.duration.inMilliseconds / 1000.0
        : widget.totalDurationSec;
    widget.playheadNotifier.value =
        (widget.playheadNotifier.value + dt).clamp(0.0, maxDur > 0 ? maxDur : 0.0);
  }

  @override
  void didUpdateWidget(covariant CapCutVideoPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.videoPath != _loadedPath) {
      _initControllerIfNeeded();
    } else if (oldWidget.isSeekingFromTimeline && !widget.isSeekingFromTimeline) {
      final ctrl = _controller;
      if (ctrl != null && ctrl.value.isInitialized) {
        ctrl.seekTo(
          Duration(milliseconds: (widget.playheadNotifier.value * 1000).round()),
        );
      }
    }
  }

  void _onExternalPlayheadChanged() {
    if (!widget.isSeekingFromTimeline) return;
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final now = DateTime.now();
    if (now.difference(_lastSeekAt).inMilliseconds >= 80) {
      _lastSeekAt = now;
      ctrl.seekTo(
        Duration(milliseconds: (widget.playheadNotifier.value * 1000).round()),
      );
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
      if (playing) {
        _lastElapsed = Duration.zero;
        if (!_ticker.isActive) _ticker.start();
      } else {
        if (_ticker.isActive) _ticker.stop();
        widget.playheadNotifier.value =
            (ctrl.value.position.inMilliseconds / 1000.0)
                .clamp(0.0, widget.totalDurationSec);
      }
    }
    if (playing && !widget.isSeekingFromTimeline) {
      final playerSec = ctrl.value.position.inMilliseconds / 1000.0;
      // Only snap if ticker drifted >150ms from native decoder position
      if ((playerSec - widget.playheadNotifier.value).abs() > 0.15) {
        widget.playheadNotifier.value =
            playerSec.clamp(0.0, widget.totalDurationSec);
      }
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    widget.playheadNotifier.removeListener(_onExternalPlayheadChanged);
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

  String? _activeSubtitle(double sec) {
    for (final seg in widget.segments) {
      if (sec >= seg.start && sec <= seg.end) {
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
        Duration(milliseconds: (widget.playheadNotifier.value * 1000).round()),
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

    return Column(
      children: [
        // Pure dark CapCut video canvas
        Expanded(
          child: Container(
            width: double.infinity,
            color: const Color(0xFF07080C),
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (initialized)
                  Center(
                    child: AspectRatio(
                      aspectRatio: ctrl.value.aspectRatio > 0
                          ? ctrl.value.aspectRatio
                          : 16 / 9,
                      child: VideoPlayer(ctrl),
                    ),
                  )
                else
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.movie_creation_outlined,
                          size: 32,
                          color: Colors.white.withValues(alpha: 0.35),
                        ),
                        const SizedBox(height: 6),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Text(
                            widget.emptyLabel,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.white.withValues(alpha: 0.55),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ValueListenableBuilder<double>(
                  valueListenable: widget.playheadNotifier,
                  builder: (_, sec, _) {
                    final subtitle = _activeSubtitle(sec);
                    if (subtitle == null) return const SizedBox.shrink();
                    return Positioned(
                      left: 16,
                      right: 16,
                      bottom: 10,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(6),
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
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        // CapCut Transport Strip: Timestamp on left, Play/Pause centered, filter/actions on right
        Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          color: const Color(0xFF0D0F16),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Row(
                children: [
                  ValueListenableBuilder<double>(
                    valueListenable: widget.playheadNotifier,
                    builder: (_, sec, _) {
                      final safeMax = totalSec > 0 ? totalSec : 1.0;
                      final clamped = sec.clamp(0.0, safeMax);
                      return Text(
                        '${_fmtClock(clamped)} / ${_fmtClock(totalSec)}',
                        style: const TextStyle(
                          color: AppTheme.textSecondary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      );
                    },
                  ),
                  const Spacer(),
                  if (widget.trailingTransportWidget != null)
                    widget.trailingTransportWidget!,
                ],
              ),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: initialized ? _togglePlay : null,
                  borderRadius: BorderRadius.circular(18),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Icon(
                      _isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      size: 24,
                      color: initialized ? Colors.white : Colors.white24,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
