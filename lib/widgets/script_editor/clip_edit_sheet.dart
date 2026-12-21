import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../models/translation_model.dart';
import '../../theme/app_theme.dart';

/// Quick Edit Bottom Sheet opened when tapping a clip on the timeline or "Edit Text".
class ClipEditSheet extends StatefulWidget {
  final TimedSegment segment;
  final double maxDurationSec;
  final Future<bool> Function(int index) onRegenerateTts;
  final void Function(TimedSegment updated) onSave;

  const ClipEditSheet({
    super.key,
    required this.segment,
    required this.maxDurationSec,
    required this.onRegenerateTts,
    required this.onSave,
  });

  @override
  State<ClipEditSheet> createState() => _ClipEditSheetState();
}

class _ClipEditSheetState extends State<ClipEditSheet> {
  late final TextEditingController _textCtrl;
  late String _gender;
  late double _start;
  late double _end;
  bool _regenerating = false;
  bool _previewing = false;
  VideoPlayerController? _audioCtrl;

  @override
  void initState() {
    super.initState();
    _textCtrl = TextEditingController(
      text: widget.segment.translatedText.trim().isNotEmpty
          ? widget.segment.translatedText
          : widget.segment.text,
    );
    _gender = TimedSegment.normalizeGender(widget.segment.gender);
    _start = widget.segment.start;
    _end = widget.segment.end;
  }

  @override
  void dispose() {
    _audioCtrl?.dispose();
    _textCtrl.dispose();
    super.dispose();
  }

  Future<void> _togglePreviewAudio() async {
    if (_previewing && _audioCtrl != null) {
      await _audioCtrl!.pause();
      setState(() => _previewing = false);
      return;
    }

    final path = widget.segment.audioPath;
    if (path == null || !File(path).existsSync()) return;

    try {
      await _audioCtrl?.dispose();
      final ctrl = VideoPlayerController.file(File(path));
      await ctrl.initialize();
      ctrl.addListener(() {
        if (mounted &&
            ctrl.value.isInitialized &&
            !ctrl.value.isPlaying &&
            ctrl.value.position >= ctrl.value.duration) {
          setState(() => _previewing = false);
        }
      });
      await ctrl.play();
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      setState(() {
        _audioCtrl = ctrl;
        _previewing = true;
      });
    } catch (_) {
      if (mounted) setState(() => _previewing = false);
    }
  }

  String _fmt(double sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toStringAsFixed(1).padLeft(4, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final hasAudio = widget.segment.audioPath != null &&
        File(widget.segment.audioPath!).existsSync() &&
        File(widget.segment.audioPath!).lengthSync() > 300;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      padding: EdgeInsets.fromLTRB(18, 14, 18, 18 + bottomInset),
      decoration: BoxDecoration(
        color: AppTheme.surface.withValues(alpha: 0.96),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border.all(color: AppTheme.surfaceBorder),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Text(
                'Clip #${widget.segment.index + 1}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textPrimary,
                ),
              ),
              const Spacer(),
              IconButton(
                onPressed: hasAudio ? _togglePreviewAudio : null,
                tooltip: _previewing ? 'Stop' : 'Preview Audio',
                icon: Icon(
                  _previewing
                      ? Icons.stop_circle_rounded
                      : Icons.play_circle_fill_rounded,
                  color: hasAudio ? AppTheme.primary : Colors.white24,
                  size: 28,
                ),
              ),
            ],
          ),
          if (widget.segment.text.trim().isNotEmpty &&
              widget.segment.text.trim() != _textCtrl.text.trim())
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                widget.segment.text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
              ),
            ),
          TextField(
            controller: _textCtrl,
            maxLines: 3,
            style: const TextStyle(color: AppTheme.textPrimary, fontSize: 14),
            decoration: const InputDecoration(
              labelText: 'Khmer / Dubbed Text',
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'Voice:',
                style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
              ),
              ChoiceChip(
                label: const Text('Piseth (M)'),
                selected: _gender == 'M',
                selectedColor: const Color(0xFF0284C7).withValues(alpha: 0.35),
                onSelected: (_) => setState(() => _gender = 'M'),
              ),
              ChoiceChip(
                label: const Text('Sreymom (F)'),
                selected: _gender == 'F',
                selectedColor: AppTheme.studioPink.withValues(alpha: 0.35),
                onSelected: (_) => setState(() => _gender = 'F'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _timeStepper(
                  label: 'Start ${_fmt(_start)}',
                  onMinus: () => setState(() {
                    _start = (_start - 0.2).clamp(0.0, _end - 0.4);
                  }),
                  onPlus: () => setState(() {
                    _start = (_start + 0.2).clamp(0.0, _end - 0.4);
                  }),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _timeStepper(
                  label: 'End ${_fmt(_end)}',
                  onMinus: () => setState(() {
                    _end = (_end - 0.2).clamp(_start + 0.4, widget.maxDurationSec);
                  }),
                  onPlus: () => setState(() {
                    _end = (_end + 0.2).clamp(_start + 0.4, widget.maxDurationSec);
                  }),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _regenerating
                      ? null
                      : () async {
                          setState(() => _regenerating = true);
                          widget.onSave(
                            widget.segment.copyWith(
                              translatedText: _textCtrl.text.trim(),
                              gender: _gender,
                              start: _start,
                              end: _end,
                            ),
                          );
                          await widget.onRegenerateTts(widget.segment.index);
                          if (mounted) setState(() => _regenerating = false);
                        },
                  icon: _regenerating
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(_regenerating ? 'Generating...' : 'Regenerate TTS'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  onPressed: () {
                    widget.onSave(
                      widget.segment.copyWith(
                        translatedText: _textCtrl.text.trim(),
                        gender: _gender,
                        start: _start,
                        end: _end,
                      ),
                    );
                    Navigator.pop(context);
                  },
                  child: const Text('Save'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _timeStepper({
    required String label,
    required VoidCallback onMinus,
    required VoidCallback onPlus,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.surfaceBorder),
      ),
      child: Row(
        children: [
          InkWell(
            onTap: onMinus,
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(Icons.remove_rounded, size: 16, color: AppTheme.textSecondary),
            ),
          ),
          Expanded(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPrimary,
              ),
            ),
          ),
          InkWell(
            onTap: onPlus,
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(Icons.add_rounded, size: 16, color: AppTheme.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}
