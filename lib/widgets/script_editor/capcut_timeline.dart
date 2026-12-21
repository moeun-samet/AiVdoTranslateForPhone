import 'dart:io';

import 'package:flutter/material.dart';

import '../../models/translation_model.dart';
import '../../theme/app_theme.dart';
import '../liquid_glass.dart';

/// Interactive CapCut-style multi-track timeline with fixed center playhead,
/// time ruler, Video filmstrip track, and draggable/tappable Voice/TTS clips.
class CapCutTimeline extends StatefulWidget {
  final List<TimedSegment> segments;
  final double totalDurationSec;
  final double playheadSec;
  final int? selectedIndex;
  final String genderFilter; // 'ALL', 'M', 'F'
  final ValueChanged<String> onFilterChanged;
  final ValueChanged<double> onScrubChanged;
  final ValueChanged<bool> onScrubStateChanged;
  final ValueChanged<TimedSegment> onClipTapped;
  final void Function(int index, double newStart, double newEnd) onClipMoved;
  final String emptyTimelineLabel;
  final String allLabel;
  final String pisethLabel;
  final String sreymomLabel;

  const CapCutTimeline({
    super.key,
    required this.segments,
    required this.totalDurationSec,
    required this.playheadSec,
    required this.selectedIndex,
    required this.genderFilter,
    required this.onFilterChanged,
    required this.onScrubChanged,
    required this.onScrubStateChanged,
    required this.onClipTapped,
    required this.onClipMoved,
    required this.emptyTimelineLabel,
    required this.allLabel,
    required this.pisethLabel,
    required this.sreymomLabel,
  });

  @override
  State<CapCutTimeline> createState() => _CapCutTimelineState();
}

class _CapCutTimelineState extends State<CapCutTimeline> {
  static const double _pxPerSec = 56.0;
  late final ScrollController _scrollCtrl;
  bool _programmaticScroll = false;
  bool _isDraggingClip = false;
  int? _draggingIndex;
  double _dragDeltaPx = 0.0;

  @override
  void initState() {
    super.initState();
    _scrollCtrl = ScrollController();
  }

  @override
  void didUpdateWidget(covariant CapCutTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((widget.playheadSec - oldWidget.playheadSec).abs() > 0.02 &&
        _scrollCtrl.hasClients &&
        !_isDraggingClip) {
      final targetOffset = (widget.playheadSec * _pxPerSec)
          .clamp(0.0, _scrollCtrl.position.maxScrollExtent);
      if ((_scrollCtrl.offset - targetOffset).abs() > 1.5) {
        _programmaticScroll = true;
        _scrollCtrl.jumpTo(targetOffset);
        _programmaticScroll = false;
      }
    }
  }

  @override
  void dispose() {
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

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final dur = widget.totalDurationSec > 0 ? widget.totalDurationSec : 30.0;
    final trackWidth = (dur * _pxPerSec).clamp(240.0, 200000.0);

    final visibleSegs = widget.segments.where((s) {
      if (widget.genderFilter == 'ALL') return true;
      return s.gender == widget.genderFilter;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Filter chips right above timeline
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _filterChip(
                label: '${widget.allLabel} (${widget.segments.length})',
                selected: widget.genderFilter == 'ALL',
                accent: AppTheme.primary,
                onTap: () => widget.onFilterChanged('ALL'),
              ),
              const SizedBox(width: 6),
              _filterChip(
                label:
                    '${widget.pisethLabel} (${widget.segments.where((s) => s.gender == 'M').length})',
                selected: widget.genderFilter == 'M',
                accent: const Color(0xFF0EA5E9),
                onTap: () => widget.onFilterChanged('M'),
              ),
              const SizedBox(width: 6),
              _filterChip(
                label:
                    '${widget.sreymomLabel} (${widget.segments.where((s) => s.gender == 'F').length})',
                selected: widget.genderFilter == 'F',
                accent: AppTheme.studioPink,
                onTap: () => widget.onFilterChanged('F'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: LiquidGlassCard(
            borderRadius: 16,
            padding: EdgeInsets.zero,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final halfW = constraints.maxWidth / 2;
                  return Stack(
                    children: [
                      NotificationListener<ScrollNotification>(
                        onNotification: (n) {
                          if (_programmaticScroll || _isDraggingClip) {
                            return false;
                          }
                          if (n is ScrollStartNotification &&
                              n.dragDetails != null) {
                            widget.onScrubStateChanged(true);
                          } else if (n is ScrollUpdateNotification &&
                              n.dragDetails != null) {
                            final sec = (_scrollCtrl.offset / _pxPerSec)
                                .clamp(0.0, dur);
                            widget.onScrubChanged(sec);
                          } else if (n is ScrollEndNotification) {
                            widget.onScrubStateChanged(false);
                          }
                          return false;
                        },
                        child: SingleChildScrollView(
                          controller: _scrollCtrl,
                          scrollDirection: Axis.horizontal,
                          physics: const ClampingScrollPhysics(),
                          child: Padding(
                            padding: EdgeInsets.symmetric(horizontal: halfW),
                            child: SizedBox(
                              width: trackWidth,
                              height: constraints.maxHeight,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Time Ruler
                                  SizedBox(
                                    height: 24,
                                    width: trackWidth,
                                    child: CustomPaint(
                                      painter: _TimeRulerPainter(
                                        durationSec: dur,
                                        pxPerSec: _pxPerSec,
                                        textColor: isLight
                                            ? Colors.black54
                                            : AppTheme.textSecondary,
                                        tickColor: isLight
                                            ? Colors.black26
                                            : Colors.white24,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  // Track 1: Video Filmstrip Bar
                                  Container(
                                    height: 34,
                                    width: trackWidth,
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: [
                                          AppTheme.studioIndigo
                                              .withValues(alpha: 0.35),
                                          AppTheme.primary
                                              .withValues(alpha: 0.22),
                                        ],
                                      ),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color:
                                            Colors.white.withValues(alpha: 0.14),
                                      ),
                                    ),
                                    child: CustomPaint(
                                      painter: _FilmstripPainter(
                                        pxPerSec: _pxPerSec,
                                        lineColor: Colors.white
                                            .withValues(alpha: 0.18),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  // Track 2: Voice / TTS Clips
                                  Expanded(
                                    child: visibleSegs.isEmpty
                                        ? Center(
                                            child: SizedBox(
                                              width: constraints.maxWidth - 32,
                                              child: Text(
                                                widget.emptyTimelineLabel,
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: isLight
                                                      ? Colors.black54
                                                      : AppTheme.textSecondary,
                                                ),
                                              ),
                                            ),
                                          )
                                        : Stack(
                                            children: visibleSegs.map((seg) {
                                              final isSelected =
                                                  widget.selectedIndex ==
                                                      seg.index;
                                              final isMale = seg.gender == 'M';
                                              final missingAudio =
                                                  _hasMissingAudio(seg);
                                              final dragOffset =
                                                  (_isDraggingClip &&
                                                          _draggingIndex ==
                                                              seg.index)
                                                      ? _dragDeltaPx
                                                      : 0.0;
                                              final left =
                                                  (seg.start * _pxPerSec +
                                                          dragOffset)
                                                      .clamp(0.0, trackWidth);
                                              final width =
                                                  (seg.duration * _pxPerSec)
                                                      .clamp(38.0, trackWidth);

                                              final fillColors = isMale
                                                  ? const [
                                                      Color(0xFF0284C7),
                                                      Color(0xFF06B6D4),
                                                    ]
                                                  : const [
                                                      Color(0xFFDB2777),
                                                      Color(0xFF9333EA),
                                                    ];

                                              final clipLabel = seg
                                                      .translatedText
                                                      .trim()
                                                      .isNotEmpty
                                                  ? seg.translatedText.trim()
                                                  : seg.text.trim();

                                              return Positioned(
                                                left: left,
                                                top: 4,
                                                bottom: 8,
                                                width: width,
                                                child: GestureDetector(
                                                  onTap: () =>
                                                      widget.onClipTapped(seg),
                                                  onHorizontalDragStart: (_) {
                                                    setState(() {
                                                      _isDraggingClip = true;
                                                      _draggingIndex =
                                                          seg.index;
                                                      _dragDeltaPx = 0.0;
                                                    });
                                                  },
                                                  onHorizontalDragUpdate: (d) {
                                                    setState(() {
                                                      _dragDeltaPx += d.delta.dx;
                                                    });
                                                  },
                                                  onHorizontalDragEnd: (_) {
                                                    final deltaSec =
                                                        _dragDeltaPx / _pxPerSec;
                                                    final newStart =
                                                        (seg.start + deltaSec)
                                                            .clamp(
                                                                0.0,
                                                                dur -
                                                                    seg.duration);
                                                    final newEnd = newStart +
                                                        seg.duration;
                                                    setState(() {
                                                      _isDraggingClip = false;
                                                      _draggingIndex = null;
                                                      _dragDeltaPx = 0.0;
                                                    });
                                                    if (deltaSec.abs() > 0.02) {
                                                      widget.onClipMoved(
                                                        seg.index,
                                                        newStart,
                                                        newEnd,
                                                      );
                                                    }
                                                  },
                                                  child: Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 6,
                                                      vertical: 4,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      gradient: LinearGradient(
                                                        colors: [
                                                          fillColors[0]
                                                              .withValues(
                                                            alpha: isSelected
                                                                ? 0.95
                                                                : 0.72,
                                                          ),
                                                          fillColors[1]
                                                              .withValues(
                                                            alpha: isSelected
                                                                ? 0.95
                                                                : 0.72,
                                                          ),
                                                        ],
                                                      ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              10),
                                                      border: Border.all(
                                                        color: missingAudio
                                                            ? AppTheme
                                                                .accentError
                                                            : (isSelected
                                                                ? Colors.white
                                                                : Colors.white
                                                                    .withValues(
                                                                        alpha:
                                                                            0.28)),
                                                        width: (missingAudio ||
                                                                isSelected)
                                                            ? 2.0
                                                            : 1.0,
                                                      ),
                                                    ),
                                                    child: Row(
                                                      children: [
                                                        if (missingAudio)
                                                          const Padding(
                                                            padding:
                                                                EdgeInsets.only(
                                                                    right: 4),
                                                            child: Icon(
                                                              Icons
                                                                  .warning_amber_rounded,
                                                              size: 13,
                                                              color:
                                                                  Colors.white,
                                                            ),
                                                          ),
                                                        Expanded(
                                                          child: Text(
                                                            clipLabel,
                                                            maxLines: 2,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style:
                                                                const TextStyle(
                                                              color:
                                                                  Colors.white,
                                                              fontSize: 10.5,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600,
                                                              height: 1.15,
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              );
                                            }).toList(),
                                          ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Fixed center vertical playhead line
                      IgnorePointer(
                        child: Center(
                          child: Column(
                            children: [
                              Container(
                                width: 10,
                                height: 10,
                                decoration: const BoxDecoration(
                                  color: AppTheme.primary,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              Expanded(
                                child: Container(
                                  width: 2,
                                  color: AppTheme.primary,
                                ),
                              ),
                            ],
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
      ],
    );
  }

  Widget _filterChip({
    required String label,
    required bool selected,
    required Color accent,
    required VoidCallback onTap,
  }) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: 0.22)
              : (isLight
                  ? Colors.white.withValues(alpha: 0.72)
                  : Colors.white.withValues(alpha: 0.06)),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected
                ? accent
                : (isLight
                    ? Colors.black.withValues(alpha: 0.10)
                    : Colors.white.withValues(alpha: 0.12)),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: selected
                ? (isLight ? accent : Colors.white)
                : (isLight ? Colors.black87 : AppTheme.textSecondary),
          ),
        ),
      ),
    );
  }
}

class _TimeRulerPainter extends CustomPainter {
  final double durationSec;
  final double pxPerSec;
  final Color textColor;
  final Color tickColor;

  _TimeRulerPainter({
    required this.durationSec,
    required this.pxPerSec,
    required this.textColor,
    required this.tickColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = tickColor
      ..strokeWidth = 1.0;

    final maxSec = durationSec.ceil();
    for (int s = 0; s <= maxSec; s++) {
      final x = s * pxPerSec;
      final isMajor = s % 5 == 0;
      canvas.drawLine(
        Offset(x, isMajor ? 10 : 16),
        Offset(x, size.height),
        paint,
      );
      if (isMajor) {
        final m = (s ~/ 60).toString().padLeft(2, '0');
        final rem = (s % 60).toString().padLeft(2, '0');
        final tp = TextPainter(
          text: TextSpan(
            text: '$m:$rem',
            style: TextStyle(
              color: textColor,
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x + 3, 2));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TimeRulerPainter oldDelegate) =>
      oldDelegate.durationSec != durationSec ||
      oldDelegate.pxPerSec != pxPerSec ||
      oldDelegate.textColor != textColor;
}

class _FilmstripPainter extends CustomPainter {
  final double pxPerSec;
  final Color lineColor;

  _FilmstripPainter({required this.pxPerSec, required this.lineColor});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = lineColor
      ..strokeWidth = 1.0;
    const stepSec = 1.0;
    final stepPx = stepSec * pxPerSec;
    for (double x = stepPx; x < size.width; x += stepPx) {
      canvas.drawLine(Offset(x, 4), Offset(x, size.height - 4), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _FilmstripPainter oldDelegate) =>
      oldDelegate.pxPerSec != pxPerSec || oldDelegate.lineColor != lineColor;
}
