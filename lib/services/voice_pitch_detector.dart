import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:path_provider/path_provider.dart';
import '../models/translation_model.dart';

/// Fast, low-RAM (<50 KB) YIN acoustic fundamental frequency (F0) analyzer on extracted audio chunks
/// to classify each spoken segment as Male ('M', F0 <= 170 Hz) or Female ('F', F0 > 170 Hz).
class VoicePitchDetector {
  static const int _sampleRate = 16000;
  static const int _minLag = 48; // ~333 Hz
  static const int _maxLag = 200; // 80 Hz
  static const int _winSamples = 512; // 32 ms at 16 kHz
  static const double _femaleThresholdHz = 170.0;

  static Future<List<TimedSegment>> detectGendersForSegments({
    required List<TimedSegment> segments,
    required List<({String path, double offsetSec})> chunks,
    String fallbackGender = 'F',
  }) async {
    if (segments.isEmpty || chunks.isEmpty) return segments;

    final out = List<TimedSegment>.from(segments);
    final tmpDir = await getTemporaryDirectory();
    final opened = <String, ({RandomAccessFile raf, int dataLen, String pcmPath})>{};

    try {
      for (int cIdx = 0; cIdx < chunks.length; cIdx++) {
        final chunk = chunks[cIdx];
        if (!File(chunk.path).existsSync()) continue;
        final pcmPath = '${tmpDir.path}/pitch_${DateTime.now().millisecondsSinceEpoch}_$cIdx.pcm';
        final session = await FFmpegKit.execute(
          '-y -threads 1 -i "${chunk.path}" -vn -af "highpass=f=70,lowpass=f=400" -ac 1 -ar $_sampleRate -f s16le "$pcmPath"',
        );
        final rc = await session.getReturnCode();
        if (!ReturnCode.isSuccess(rc) || !File(pcmPath).existsSync()) continue;

        final file = File(pcmPath);
        final totalLen = await file.length();
        final raf = await file.open(mode: FileMode.read);
        opened[chunk.path] = (raf: raf, dataLen: totalLen, pcmPath: pcmPath);
      }

      if (opened.isEmpty) return out;

      final normalizedFallback = TimedSegment.normalizeGender(fallbackGender);
      for (int i = 0; i < out.length; i++) {
        final seg = out[i];
        ({String path, double offsetSec}) chunk = chunks.first;
        for (final c in chunks) {
          if (seg.start >= c.offsetSec - 0.05) {
            chunk = c;
          }
        }
        final info = opened[chunk.path];
        if (info == null || info.dataLen < _winSamples * 2) continue;

        final chunkDur = info.dataLen / (_sampleRate * 2);
        final localStart = (seg.start - chunk.offsetSec).clamp(0.0, chunkDur);
        final localEnd = (seg.end - chunk.offsetSec).clamp(localStart + 0.05, chunkDur);
        final dur = localEnd - localStart;

        final pitches = <double>[];
        double lowBandSum = 0.0;
        double highBandSum = 0.0;
        const probes = 9;
        for (int p = 0; p < probes; p++) {
          // Sample middle 15%-85% of the segment to skip edge breaths/silence
          final frac = 0.15 + 0.70 * (p + 0.5) / probes;
          final tSec = localStart + dur * frac;
          final sampleIdx = (tSec * _sampleRate).round();
          final bytePos = sampleIdx * 2;
          if (bytePos + _winSamples * 2 > info.dataLen) continue;

          await info.raf.setPosition(bytePos);
          final bytes = await info.raf.read(_winSamples * 2);
          if (bytes.length < _winSamples * 2) continue;

          final f0 = _estimatePitchHz(bytes);
          if (f0 != null) {
            pitches.add(f0);
            lowBandSum += _goertzelPower(bytes, 115.0) + _goertzelPower(bytes, 145.0);
            highBandSum += _goertzelPower(bytes, 215.0) + _goertzelPower(bytes, 255.0);
          }
        }

        if (pitches.length >= 2) {
          pitches.sort();
          final medianHz = pitches[pitches.length ~/ 2];
          final String detected;
          if (medianHz >= 155.0 && medianHz <= 185.0 && (lowBandSum + highBandSum) > 1e-6) {
            // Gray-zone tie-breaker: require clear band dominance (1.30x)
            if (highBandSum > lowBandSum * 1.30) {
              detected = 'F';
            } else if (lowBandSum > highBandSum * 1.30) {
              detected = 'M';
            } else {
              detected = medianHz > _femaleThresholdHz ? 'F' : 'M';
            }
          } else {
            detected = medianHz > _femaleThresholdHz ? 'F' : 'M';
          }
          out[i] = seg.copyWith(gender: detected);
        } else {
          out[i] = seg.copyWith(gender: normalizedFallback);
        }
      }
    } catch (_) {
      // Ignore pitch read errors; keep existing segments
    } finally {
      for (final entry in opened.values) {
        try {
          await entry.raf.close();
        } catch (_) {}
        try {
          final f = File(entry.pcmPath);
          if (f.existsSync()) await f.delete();
        } catch (_) {}
      }
    }
    return out;
  }

  /// Fast Goertzel single-frequency power estimator for low/high vocal band tie-breaking.
  static double _goertzelPower(Uint8List pcmBytes, double targetHz) {
    final bd = ByteData.sublistView(pcmBytes);
    final omega = 2.0 * math.pi * targetHz / _sampleRate;
    final coeff = 2.0 * math.cos(omega);
    double s1 = 0.0;
    double s2 = 0.0;
    for (int i = 0; i < _winSamples; i++) {
      final x = bd.getInt16(i * 2, Endian.little) / 32768.0;
      final s0 = x + coeff * s1 - s2;
      s2 = s1;
      s1 = s0;
    }
    return s1 * s1 + s2 * s2 - coeff * s1 * s2;
  }

  /// Public wrapper for unit testing pitch estimation on 16 kHz s16le PCM frames.
  static double? estimatePitchHzForTest(Uint8List pcmBytes) => _estimatePitchHz(pcmBytes);

  /// Public wrapper for classifying detected pitch into 'M' or 'F'.
  static String classifyPitchGender(double medianHz) =>
      medianHz > _femaleThresholdHz ? 'F' : 'M';

  static double? _estimatePitchHz(Uint8List pcmBytes) {
    if (pcmBytes.length < _winSamples * 2) return null;
    final bd = ByteData.sublistView(pcmBytes);
    final samples = Float64List(_winSamples);
    double energy = 0.0;
    double mean = 0.0;

    for (int i = 0; i < _winSamples; i++) {
      final v = bd.getInt16(i * 2, Endian.little) / 32768.0;
      samples[i] = v;
      mean += v;
    }
    mean /= _winSamples;
    for (int i = 0; i < _winSamples; i++) {
      samples[i] -= mean;
      energy += samples[i] * samples[i];
    }
    final rms = math.sqrt(energy / _winSamples);
    if (rms < 0.010) return null;

    // YIN Cumulative Mean Normalized Difference Function (CMNDF):
    // Eliminates both octave-halving (200 Hz female -> 100 Hz male) and
    // harmonic-doubling (110 Hz male -> 220 Hz female).
    final int integrateLen = _winSamples - _maxLag; // 312 samples (~19.5 ms)
    final cmndf = Float64List(_maxLag + 1);
    cmndf[0] = 1.0;
    double runningSum = 0.0;

    for (int tau = 1; tau <= _maxLag; tau++) {
      double diff = 0.0;
      for (int i = 0; i < integrateLen; i++) {
        final d = samples[i] - samples[i + tau];
        diff += d * d;
      }
      runningSum += diff;
      cmndf[tau] = runningSum > 1e-9 ? (diff * tau) / runningSum : 1.0;
    }

    // 1. Find the first local minimum below the YIN absolute threshold (0.15).
    int bestTau = 0;
    for (int tau = _minLag; tau < _maxLag; tau++) {
      if (cmndf[tau] < 0.15) {
        while (tau + 1 <= _maxLag && cmndf[tau + 1] < cmndf[tau]) {
          tau++;
        }
        bestTau = tau;
        break;
      }
    }

    // 2. Fallback: global minimum in [_minLag, _maxLag] if below 0.20 (rejects noisy BGM).
    if (bestTau == 0) {
      double minVal = 0.20;
      for (int tau = _minLag; tau <= _maxLag; tau++) {
        if (cmndf[tau] < minVal) {
          minVal = cmndf[tau];
          bestTau = tau;
        }
      }
    }

    if (bestTau == 0) return null;

    // Parabolic interpolation for sub-sample accuracy
    double refinedTau = bestTau.toDouble();
    if (bestTau > _minLag && bestTau < _maxLag) {
      final s0 = cmndf[bestTau - 1];
      final s1 = cmndf[bestTau];
      final s2 = cmndf[bestTau + 1];
      final denom = 2 * (2 * s1 - s2 - s0);
      if (denom.abs() > 1e-9) {
        refinedTau += ((s2 - s0) / denom).clamp(-0.5, 0.5);
      }
    }

    return _sampleRate / refinedTau;
  }
}
