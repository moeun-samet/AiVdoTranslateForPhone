import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../models/translation_model.dart';
import '../../services/ffmpeg_service.dart';
import '../../theme/app_theme.dart';

/// Authentic 3-track CapCut-style timeline (Video filmstrip, Audio waveform, Orange Text)
/// with fixed center white playhead and 60fps [ValueNotifier] sync.
class CapCutTimeline extends StatefulWidget {
  final List<TimedSegment> segments;
  final String? videoPath;
  final double totalDurationSec;
  final ValueNotifier<double> playheadNotifier;
  final int? selectedIndex;
  final String genderFilter; // 'ALL', 'M', 'F'
  final bool isMutedOriginal;
  final VoidCallback onToggleMuteOriginal;
  final VoidCallback onAddVoiceTap;
  final ValueChanged<bool> onScrubStateChanged;
  final ValueChanged<TimedSegment> onClipTapped;
  final void Function(int index, double newStart, double newEnd) onClipMoved;
  final String emptyAudioHint;
  final String emptyTextHint;

  const CapCutTimeline({
    super.key,
    required this.segments,
    this.videoPath,
    required this.totalDurationSec,
    required this.playheadNotifier,
    required this.selectedIndex,
    required this.genderFilter,
    required this.isMutedOriginal,
    required this.onToggleMuteOriginal,
    required this.onAddVoiceTap,
    required this.onScrubStateChanged,
    required this.onClipTapped,
    required this.onClipMoved,
    required this.emptyAudioHint,
    required this.emptyTextHint,
  });

  @override
  State<CapCutTimeline> createState() => _CapCutTimelineState();
}

class _CapCutTimelineState extends State<CapCutTimeline> {
  static const double _minPxPerSec = 6.0;
  static const double _maxPxPerSec = 160.0;
  double _pxPerSec = 52.0;
  late final ScrollController _scrollCtrl;
  bool _programmaticScroll = false;
  bool _isScrubbing = false;
  bool _isDraggingClip = false;
  int? _draggingIndex;
  double _dragDeltaPx = 0.0;

  // 2-finger pinch-to-zoom state (zero conflict with 1-finger scroll/drag)
  final Map<int, Offset> _pointers = {};
  double? _pinchStartDist;
  double _pinchStartPxPerSec = 52.0;

  final ValueNotifier<({int first, int last})> _visibleRangeNotifier =
      ValueNotifier((first: 0, last: 8));
  double _lastTrackWidth = 0;
  double _lastViewportWidth = 0;
  double _lastTrackStartInScroll = 0;
  int _lastTileCount = 1;

  @override
  void initState() {
    super.initState();
    _scrollCtrl = ScrollController();
    _scrollCtrl.addListener(_updateVisibleRange);
    widget.playheadNotifier.addListener(_syncScrollToPlayhead);
  }

  void _updateVisibleRange() {
    if (_lastTrackWidth <= 0 || _lastViewportWidth <= 0) return;
    const tileW = 54.0;
    final scrollX = _scrollCtrl.hasClients ? _scrollCtrl.offset : 0.0;
    final visStart = (scrollX - _lastTrackStartInScroll - tileW * 2)
        .clamp(0.0, _lastTrackWidth);
    final visEnd = (scrollX - _lastTrackStartInScroll + _lastViewportWidth + tileW * 2)
        .clamp(0.0, _lastTrackWidth);
    final firstIdx = (visStart / tileW).floor().clamp(0, _lastTileCount - 1);
    final lastIdx = (visEnd / tileW).ceil().clamp(firstIdx, _lastTileCount - 1);
    final cur = _visibleRangeNotifier.value;
    if (cur.first != firstIdx || cur.last != lastIdx) {
      _visibleRangeNotifier.value = (first: firstIdx, last: lastIdx);
    }
  }

  void _syncScrollToPlayhead() {
    if (_isScrubbing || _isDraggingClip || !_scrollCtrl.hasClients) return;
    final targetOffset = (widget.playheadNotifier.value * _pxPerSec)
        .clamp(0.0, _scrollCtrl.position.maxScrollExtent);
    if ((_scrollCtrl.offset - targetOffset).abs() > 0.25) {
      _programmaticScroll = true;
      _scrollCtrl.jumpTo(targetOffset);
      _programmaticScroll = false;
    }
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_updateVisibleRange);
    _visibleRangeNotifier.dispose();
    widget.playheadNotifier.removeListener(_syncScrollToPlayhead);
    _scrollCtrl.dispose();
    super.dispose();
  }

  bool _hasMissingAudio(TimedSegment seg) {
    final p = seg.audioPath;
    if (p == null || p.isEmpty) return true;
    try {
      final f = File(p);
      return !f.existsSync() || f.lengthSync() <= 300;
    } catch (_) {
      return true;
    }
  }

  void _setZoomPxPerSec(double nextPxPerSec) {
    final clamped = nextPxPerSec.clamp(_minPxPerSec, _maxPxPerSec);
    if ((clamped - _pxPerSec).abs() < 0.2) return;
    setState(() => _pxPerSec = clamped);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtrl.hasClients) return;
      final targetOffset = (widget.playheadNotifier.value * _pxPerSec)
          .clamp(0.0, _scrollCtrl.position.maxScrollExtent);
      _programmaticScroll = true;
      _scrollCtrl.jumpTo(targetOffset);
      _programmaticScroll = false;
    });
  }

  void _onPointerDown(PointerDownEvent e) {
    _pointers[e.pointer] = e.position;
    if (_pointers.length == 2) {
      final pts = _pointers.values.toList();
      _pinchStartDist = (pts[0] - pts[1]).distance;
      _pinchStartPxPerSec = _pxPerSec;
      setState(() {}); // Lock 1-finger scroll while 2-finger pinching
    }
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.position;
    if (_pointers.length == 2 && _pinchStartDist != null && _pinchStartDist! > 10.0) {
      final pts = _pointers.values.toList();
      final dist = (pts[0] - pts[1]).distance;
      final scale = dist / _pinchStartDist!;
      _setZoomPxPerSec(_pinchStartPxPerSec * scale);
    }
  }

  void _onPointerUpOrCancel(PointerEvent e) {
    final wasPinching = _pointers.length >= 2;
    _pointers.remove(e.pointer);
    if (_pointers.length < 2) {
      _pinchStartDist = null;
      if (wasPinching) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasDuration = widget.totalDurationSec > 0;
    final dur = hasDuration ? widget.totalDurationSec : 0.0;
    final trackWidth = hasDuration ? (dur * _pxPerSec).clamp(160.0, 140000.0) : 220.0;

    final visibleSegs = widget.segments.where((s) {
      if (widget.genderFilter == 'ALL') return true;
      return s.gender == widget.genderFilter;
    }).toList();

    return Container(
      color: const Color(0xFF0D0F16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final halfW = constraints.maxWidth / 2;
          const headerWidth = 116.0;
          final leftPad = math.max(0.0, halfW - headerWidth);

          return Listener(
            onPointerDown: _onPointerDown,
            onPointerMove: _onPointerMove,
            onPointerUp: _onPointerUpOrCancel,
            onPointerCancel: _onPointerUpOrCancel,
            child: Stack(
            children: [
              NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  if (_programmaticScroll || _isDraggingClip || _pointers.length >= 2) return false;
                  if (n is ScrollStartNotification && n.dragDetails != null) {
                    _isScrubbing = true;
                    widget.onScrubStateChanged(true);
                  } else if (n is ScrollUpdateNotification &&
                      n.dragDetails != null) {
                    final sec =
                        (_scrollCtrl.offset / _pxPerSec).clamp(0.0, dur);
                    widget.playheadNotifier.value = sec;
                  } else if (n is ScrollEndNotification && _isScrubbing) {
                    _isScrubbing = false;
                    widget.onScrubStateChanged(false);
                  }
                  return false;
                },
                child: SingleChildScrollView(
                  controller: _scrollCtrl,
                  scrollDirection: Axis.horizontal,
                  physics: _pointers.length >= 2
                      ? const NeverScrollableScrollPhysics()
                      : const ClampingScrollPhysics(),
                  child: Padding(
                    padding: EdgeInsets.only(left: leftPad, right: halfW),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Leading CapCut track headers (sit left of center playhead at 00:00)
                        SizedBox(
                          width: headerWidth,
                          child: Column(
                            children: [
                              const SizedBox(height: 28), // aligns under ruler
                              // Row 1: Mute clip + Cover square
                              SizedBox(
                                height: 46,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    InkWell(
                                      onTap: widget.onToggleMuteOriginal,
                                      borderRadius: BorderRadius.circular(8),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 4,
                                        ),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              widget.isMutedOriginal
                                                  ? Icons.volume_off_rounded
                                                  : Icons.volume_up_rounded,
                                              size: 16,
                                              color: widget.isMutedOriginal
                                                  ? Colors.white70
                                                  : AppTheme.primary,
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              widget.isMutedOriginal
                                                  ? 'Muted'
                                                  : 'Audio',
                                              style: const TextStyle(
                                                fontSize: 9,
                                                color: Colors.white54,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Container(
                                      width: 40,
                                      height: 40,
                                      margin: const EdgeInsets.only(right: 10),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF1A1E2E),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: Colors.white12,
                                        ),
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(5),
                                        child: widget.videoPath != null
                                            ? _AsyncThumbTile(
                                                key: ValueKey('cover_${widget.videoPath}'),
                                                videoPath: widget.videoPath!,
                                                sec: 0,
                                              )
                                            : const Icon(
                                                Icons.movie_filter_rounded,
                                                size: 18,
                                                color: Colors.white54,
                                              ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 6),
                              // Row 2: Audio icon
                              SizedBox(
                                height: 34,
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: Padding(
                                    padding: const EdgeInsets.only(right: 12),
                                    child: InkWell(
                                      onTap: widget.onAddVoiceTap,
                                      borderRadius: BorderRadius.circular(8),
                                      child: Container(
                                        width: 30,
                                        height: 30,
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF1A1E2E),
                                          borderRadius:
                                              BorderRadius.circular(7),
                                        ),
                                        child: const Icon(
                                          Icons.music_note_rounded,
                                          size: 16,
                                          color: Colors.white70,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              // Row 3: Text/Subtitle icon
                              SizedBox(
                                height: 32,
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: Padding(
                                    padding: const EdgeInsets.only(right: 12),
                                    child: Container(
                                      width: 30,
                                      height: 30,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF1A1E2E),
                                        borderRadius: BorderRadius.circular(7),
                                      ),
                                      child: const Center(
                                        child: Text(
                                          'T',
                                          style: TextStyle(
                                            color: Colors.white70,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        // Timeline tracks area
                        SizedBox(
                          width: trackWidth,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Time Ruler
                              RepaintBoundary(
                                child: SizedBox(
                                  height: 28,
                                  width: trackWidth,
                                  child: CustomPaint(
                                    painter: _CapCutRulerPainter(
                                      durationSec: dur,
                                      pxPerSec: _pxPerSec,
                                    ),
                                  ),
                                ),
                              ),
                              // Track 1: Video Filmstrip
                              RepaintBoundary(
                                child: Container(
                                  height: 46,
                                  width: hasDuration ? trackWidth : 180.0,
                                  decoration: BoxDecoration(
                                    gradient: hasDuration
                                        ? LinearGradient(
                                            colors: [
                                              AppTheme.studioIndigo
                                                  .withValues(alpha: 0.45),
                                              const Color(0xFF1E293B),
                                            ],
                                          )
                                        : null,
                                    color: hasDuration
                                        ? null
                                        : Colors.white.withValues(alpha: 0.04),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: hasDuration
                                          ? Colors.white24
                                          : Colors.white12,
                                    ),
                                  ),
                                  child: hasDuration
                                      ? (widget.videoPath != null
                                          ? ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(5),
                                              child: _buildFilmstripRow(
                                                widget.videoPath!,
                                                trackWidth,
                                                constraints.maxWidth,
                                                leftPad + headerWidth,
                                              ),
                                            )
                                          : CustomPaint(
                                              painter: _FilmstripPainter(
                                                pxPerSec: _pxPerSec,
                                              ),
                                            ))
                                      : const Center(
                                          child: Text(
                                            'No Video',
                                            style: TextStyle(
                                              color: Colors.white38,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              // Track 2: Audio / TTS Clips (Teal/Pink waveform bars)
                              SizedBox(
                                height: 34,
                                width: trackWidth,
                                child: visibleSegs.isEmpty
                                    ? GestureDetector(
                                        onTap: widget.onAddVoiceTap,
                                        child: Container(
                                          width: math.min(trackWidth, 240),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF174E5A)
                                                .withValues(alpha: 0.65),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                            border: Border.all(
                                              color: const Color(0xFF2DD4BF)
                                                  .withValues(alpha: 0.35),
                                            ),
                                          ),
                                          child: Align(
                                            alignment: Alignment.centerLeft,
                                            child: Text(
                                              widget.emptyAudioHint,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white70,
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ),
                                      )
                                    : Stack(
                                        children: visibleSegs.map((seg) {
                                          return _buildAudioClip(
                                            seg,
                                            trackWidth,
                                            dur,
                                          );
                                        }).toList(),
                                      ),
                              ),
                              const SizedBox(height: 6),
                              // Track 3: Orange Subtitle / Script Text Track
                              SizedBox(
                                height: 32,
                                width: trackWidth,
                                child: visibleSegs.isEmpty
                                    ? Container(
                                        width: math.min(trackWidth, 240),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFD97706)
                                              .withValues(alpha: 0.32),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          border: Border.all(
                                            color: const Color(0xFFF59E0B)
                                                .withValues(alpha: 0.35),
                                          ),
                                        ),
                                        child: Align(
                                          alignment: Alignment.centerLeft,
                                          child: Text(
                                            widget.emptyTextHint,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white70,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      )
                                    : Stack(
                                        children: visibleSegs.map((seg) {
                                          return _buildTextClip(seg, trackWidth);
                                        }).toList(),
                                      ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // Fixed white center vertical playhead line (authentic CapCut look)
              IgnorePointer(
                child: Center(
                  child: Container(
                    width: 1.5,
                    height: double.infinity,
                    color: Colors.white.withValues(alpha: 0.92),
                  ),
                ),
              ),
            ],
          ),
          );
        },
      ),
    );
  }

  Widget _buildFilmstripRow(
    String videoPath,
    double trackWidth,
    double viewportWidth,
    double trackStartInScroll,
  ) {
    const tileW = 54.0;
    final count = (trackWidth / tileW).ceil().clamp(1, 3000);
    final maxSec = widget.totalDurationSec.floor().clamp(0, 86400);

    _lastTrackWidth = trackWidth;
    _lastViewportWidth = viewportWidth;
    _lastTrackStartInScroll = trackStartInScroll;
    _lastTileCount = count;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updateVisibleRange();
    });

    return RepaintBoundary(
      child: SizedBox(
        width: trackWidth,
        height: 46,
        child: ValueListenableBuilder<({int first, int last})>(
          valueListenable: _visibleRangeNotifier,
          builder: (_, range, _) {
            final firstIdx = range.first.clamp(0, count - 1);
            final lastIdx = range.last.clamp(firstIdx, count - 1);

            return Stack(
              children: [
                for (int i = firstIdx; i <= lastIdx; i++)
                  Builder(
                    builder: (_) {
                      final tileStartSec = (i * tileW) / _pxPerSec;
                      final bucketSec = ((tileStartSec / 2.0).floor() * 2)
                          .clamp(0, maxSec);
                      return Positioned(
                        left: i * tileW,
                        top: 0,
                        bottom: 0,
                        width: (i == count - 1)
                            ? (trackWidth - tileW * (count - 1)).clamp(1.0, tileW)
                            : tileW,
                        child: _AsyncThumbTile(
                          key: ValueKey('${videoPath}_${i}_$bucketSec'),
                          videoPath: videoPath,
                          sec: bucketSec,
                        ),
                      );
                    },
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildAudioClip(TimedSegment seg, double trackWidth, double dur) {
    final isSelected = widget.selectedIndex == seg.index;
    final isMale = seg.gender == 'M';
    final missingAudio = _hasMissingAudio(seg);
    final dragOffset =
        (_isDraggingClip && _draggingIndex == seg.index) ? _dragDeltaPx : 0.0;
    final left = (seg.start * _pxPerSec + dragOffset).clamp(0.0, trackWidth);
    final width = (seg.duration * _pxPerSec).clamp(36.0, trackWidth);

    final baseColor = isMale
        ? const Color(0xFF175B69) // CapCut teal
        : const Color(0xFF6B2158); // Pink/plum for Sreymom
    final waveColor = isMale
        ? const Color(0xFF38BDF8)
        : const Color(0xFFF472B6);

    final label = seg.translatedText.trim().isNotEmpty
        ? seg.translatedText.trim()
        : seg.text.trim();

    return Positioned(
      left: left,
      top: 0,
      bottom: 0,
      width: width,
      child: GestureDetector(
        onTap: () => widget.onClipTapped(seg),
        onHorizontalDragStart: (_) {
          setState(() {
            _isDraggingClip = true;
            _draggingIndex = seg.index;
            _dragDeltaPx = 0.0;
          });
        },
        onHorizontalDragUpdate: (d) {
          setState(() => _dragDeltaPx += d.delta.dx);
        },
        onHorizontalDragEnd: (_) {
          final deltaSec = _dragDeltaPx / _pxPerSec;
          final newStart =
              (seg.start + deltaSec).clamp(0.0, dur - seg.duration);
          final newEnd = newStart + seg.duration;
          setState(() {
            _isDraggingClip = false;
            _draggingIndex = null;
            _dragDeltaPx = 0.0;
          });
          if (deltaSec.abs() > 0.02) {
            widget.onClipMoved(seg.index, newStart, newEnd);
          }
        },
        child: Container(
          decoration: BoxDecoration(
            color: baseColor,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: missingAudio
                  ? AppTheme.accentError
                  : (isSelected ? Colors.white : Colors.white24),
              width: (missingAudio || isSelected) ? 1.6 : 0.8,
            ),
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _WaveformPainter(
                      color: waveColor.withValues(alpha: 0.45),
                      seed: seg.index,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: Row(
                  children: [
                    if (missingAudio)
                      const Padding(
                        padding: EdgeInsets.only(right: 3),
                        child: Icon(
                          Icons.warning_amber_rounded,
                          size: 12,
                          color: Colors.white,
                        ),
                      ),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTextClip(TimedSegment seg, double trackWidth) {
    final isSelected = widget.selectedIndex == seg.index;
    final dragOffset =
        (_isDraggingClip && _draggingIndex == seg.index) ? _dragDeltaPx : 0.0;
    final left = (seg.start * _pxPerSec + dragOffset).clamp(0.0, trackWidth);
    final width = (seg.duration * _pxPerSec).clamp(36.0, trackWidth);
    final label = seg.translatedText.trim().isNotEmpty
        ? seg.translatedText.trim()
        : seg.text.trim();

    return Positioned(
      left: left,
      top: 0,
      bottom: 0,
      width: width,
      child: GestureDetector(
        onTap: () => widget.onClipTapped(seg),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: const Color(0xFFD97706), // CapCut orange text track
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: isSelected ? Colors.white : Colors.white24,
              width: isSelected ? 1.5 : 0.8,
            ),
          ),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CapCutRulerPainter extends CustomPainter {
  final double durationSec;
  final double pxPerSec;

  _CapCutRulerPainter({required this.durationSec, required this.pxPerSec});

  @override
  void paint(Canvas canvas, Size size) {
    final dotPaint = Paint()..color = Colors.white30;
    final maxSec = durationSec.ceil();

    // Adaptive interval based on zoom level so labels never overlap
    final int labelEvery;
    final int tickStep;
    if (pxPerSec >= 90) {
      labelEvery = 1;
      tickStep = 1;
    } else if (pxPerSec >= 34) {
      labelEvery = 2;
      tickStep = 1;
    } else if (pxPerSec >= 14) {
      labelEvery = 10;
      tickStep = 2;
    } else {
      labelEvery = 30;
      tickStep = 5;
    }

    for (int s = 0; s <= maxSec; s += tickStep) {
      final x = s * pxPerSec;
      if (s % labelEvery == 0) {
        final h = s ~/ 3600;
        final m = ((s % 3600) ~/ 60).toString().padLeft(2, '0');
        final rem = (s % 60).toString().padLeft(2, '0');
        final label = h > 0 ? '$h:$m:$rem' : '$m:$rem';
        final tp = TextPainter(
          text: TextSpan(
            text: label,
            style: const TextStyle(
              color: Colors.white54,
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x + 2, 7));
      } else {
        canvas.drawCircle(Offset(x, 14), 1.2, dotPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CapCutRulerPainter oldDelegate) =>
      oldDelegate.durationSec != durationSec || oldDelegate.pxPerSec != pxPerSec;
}

class _FilmstripPainter extends CustomPainter {
  final double pxPerSec;

  _FilmstripPainter({required this.pxPerSec});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.20)
      ..strokeWidth = 1.0;
    final frameW = pxPerSec * 1.2;
    for (double x = frameW; x < size.width; x += frameW) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _FilmstripPainter oldDelegate) =>
      oldDelegate.pxPerSec != pxPerSec;
}

class _WaveformPainter extends CustomPainter {
  final Color color;
  final int seed;

  _WaveformPainter({required this.color, required this.seed});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    final midY = size.height / 2;
    int i = 0;
    for (double x = 4; x < size.width - 4; x += 4.5) {
      final h = 3.0 + ((seed * 17 + i * 31) % 9);
      canvas.drawLine(Offset(x, midY - h), Offset(x, midY + h), paint);
      i++;
    }
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.seed != seed;
}

class _AsyncThumbTile extends StatefulWidget {
  final String videoPath;
  final int sec;
  const _AsyncThumbTile({
    super.key,
    required this.videoPath,
    required this.sec,
  });

  @override
  State<_AsyncThumbTile> createState() => _AsyncThumbTileState();
}

class _AsyncThumbTileState extends State<_AsyncThumbTile> {
  Uint8List? _syncBytes;
  late Future<Uint8List?> _future;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _AsyncThumbTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoPath != widget.videoPath || oldWidget.sec != widget.sec) {
      _load();
    }
  }

  void _load() {
    _syncBytes = FfmpegService.getCachedThumbSync(widget.videoPath, widget.sec);
    _future = _syncBytes != null
        ? Future.value(_syncBytes)
        : FfmpegService.getOrExtractFrameAtSec(
            videoPath: widget.videoPath,
            sec: widget.sec,
          );
  }

  @override
  Widget build(BuildContext context) {
    if (_syncBytes != null) {
      return Image.memory(
        _syncBytes!,
        key: ValueKey('${widget.videoPath}_${widget.sec}'),
        fit: BoxFit.cover,
        cacheWidth: 160,
        gaplessPlayback: true,
      );
    }
    return FutureBuilder<Uint8List?>(
      future: _future,
      builder: (_, snap) {
        final bytes = snap.data;
        if (bytes == null) {
          return const ColoredBox(color: Color(0xFF151926));
        }
        return Image.memory(
          bytes,
          key: ValueKey('${widget.videoPath}_${widget.sec}'),
          fit: BoxFit.cover,
          cacheWidth: 160,
          gaplessPlayback: true,
        );
      },
    );
  }
}
