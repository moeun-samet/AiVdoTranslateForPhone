import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../models/translation_model.dart';
import 'error_log_service.dart';

class TtsSynthesisResult {
  final String voiceId;
  final String voiceName;
  final int synthesizedCount;
  final int totalCount;
  final List<TimedSegment> segmentsWithAudio;
  final bool isSuccess;

  const TtsSynthesisResult({
    required this.voiceId,
    required this.voiceName,
    required this.synthesizedCount,
    required this.totalCount,
    required this.segmentsWithAudio,
    this.isSuccess = true,
  });
}

/// Real Microsoft Edge-TTS WebSocket synthesizer with Sec-MS-GEC v2 CS64+SHA256 DRM.
class TtsService {
  static const _trustedClientToken = '6A5AA1D4EAFF4E9FB37E23D68491D6F4';
  static const _secMsGecVersion = '2-143.0.3650.75';
  static const _wssBase =
      'wss://speech.platform.bing.com/consumer/speech/synthesize/readaloud/edge/v1';

  static const int _winEpoch = 11644473600;
  static const int _u32Mask = 0xFFFFFFFF;
  static const int _cs64Factor = 0x82893933;
  static const int _cs64Adj0 = 0xf2f90b1a;
  static const int _cs64Adj1 = 0x0b1a0000;
  static const List<List<int>> _cs64Coefficients = [
    [0xe82e91b1, 0xb32700d0],
    [0x44de24c6, 0x88dff51d],
    [0x3beb65bc, 0x29514038],
    [0xc89c5933, 0xb328cbdf],
    [0x8d1ec211, 0xd405b4d5],
    [0x314ef5d5, 0x26e55f3c],
    [0xe92491b1, 0x607801c6],
    [0xf0a5b9d5, 0x82b2c1fb],
    [0x06064cf3, 0xfa51a3da],
    [0xda79fa60, 0x207cc464],
    [0xbed20560, 0x3c3c74f3],
    [0x89f9c9f8, 0xd2d14b61],
    [0x35fa38c6, 0xbb04a2c1],
    [0xcb49e3c6, 0xc5626167],
  ];

  static const List<int> _sha256State = [
    0xfd9fbea2, 0x91243ce7, 0xbe499094, 0xcd2e1e0a,
    0x6c006f49, 0x04bd35ab, 0xfeb0a7e4, 0x03effbd2,
  ];
  static const List<int> _sha256Initial = [
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
    0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
  ];
  static const List<int> _sha256Schedule = [
    0xeb24bf9e, 0x1558691f, 0xa0c09ee2, 0x0cfa32ba,
    0xa622ee8c, 0xd1dd9491, 0xc0dd25a0, 0xf9e70ab6,
    0xf0c31573, 0x7058ce4e, 0x7188e606, 0x00e5ab33,
    0xd258b060, 0x72766564,
  ];
  static const List<int> _sha256RoundConstants = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];
  static const List<int> _sha256BlockConstants = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0xc9dc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];
  static const int _sha256Sigma1Adj = 0xb92c0;
  static const int _sha256Sigma0Adj = 0x59c0b80;
  static const int _sha256Adj = 0xc9dc06a7;

  static double clockSkewSeconds = 0.0;

  static int _rotr(int v, int n) {
    v &= _u32Mask;
    return ((v >> n) | (v << (32 - n))) & _u32Mask;
  }

  static int _sigma0(int x) => _rotr(x, 7) ^ _rotr(x, 18) ^ ((x & _u32Mask) >> 3);
  static int _sigma1(int x) => _rotr(x, 17) ^ _rotr(x, 19) ^ ((x & _u32Mask) >> 10);

  static void _expandSha256Schedule(List<int> words, [int firstWord = 16]) {
    for (int i = firstWord; i < 64; i++) {
      final s1 = _sigma1(words[i - 2]);
      final s0 = _sigma0(words[i - 15]);
      words.add((s1 + words[i - 7] + s0 + words[i - 16]) & _u32Mask);
    }
  }

  static List<int> _sha256Rounds(List<int> state, List<int> words, [int firstRound = 0]) {
    int a = state[0], b = state[1], c = state[2], d = state[3];
    int e = state[4], f = state[5], g = state[6], h = state[7];
    final constants = firstRound == 14 ? _sha256BlockConstants : _sha256RoundConstants;

    for (int i = firstRound; i < 64; i++) {
      final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
      final ch = (e & f) ^ ((~e & _u32Mask) & g);
      final temp1 = (h + s1 + ch + constants[i] + words[i]) & _u32Mask;
      final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final temp2 = (s0 + maj) & _u32Mask;
      h = g;
      g = f;
      f = e;
      e = (d + temp1) & _u32Mask;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) & _u32Mask;
    }
    return [a, b, c, d, e, f, g, h];
  }

  static List<int> _sha256Init(Uint8List data) {
    final words = List<int>.filled(14, 0, growable: true);
    words.add((data[0] << 16) | (data[1] << 8) | data[2]);
    words.add((data[3] << 24) | (data[4] << 16) | (data[5] << 8) | data[6]);
    for (int i = 16; i < 30; i++) {
      int val = _sha256Schedule[i - 16];
      if (i - 2 >= 14) {
        val += (i == 16) ? (_sigma1(words[i - 2]) ^ _sha256Sigma1Adj) : _sigma1(words[i - 2]);
      }
      if (i - 7 >= 14) {
        val += words[i - 7];
      }
      if (i - 15 >= 14) {
        val += (i == 29) ? (_sigma0(words[i - 15]) ^ _sha256Sigma0Adj) : _sigma0(words[i - 15]);
      }
      words.add(val & _u32Mask);
    }
    words.add((_sigma1(words[28]) + words[23] + _sigma0(words[15]) + words[14] + _sha256Adj - _sha256RoundConstants[14]) & _u32Mask);
    _expandSha256Schedule(words, 31);
    final working = _sha256Rounds(_sha256State, words, 14);
    return List<int>.generate(8, (i) => (_sha256Initial[i] + working[i]) & _u32Mask);
  }

  static Uint8List _v2Sha256Digest(Uint8List data) {
    final totalLength = 57 + data.length;
    final rem = data.length - 7;
    final zeroPadLen = (55 - (totalLength % 64) + 64) % 64;
    final padded = Uint8List(rem + 1 + zeroPadLen + 8);
    padded.setRange(0, rem, data.sublist(7));
    padded[rem] = 0x80;
    final bd = ByteData.sublistView(padded);
    bd.setUint64(padded.length - 8, totalLength * 8, Endian.big);

    var state = _sha256Init(data.sublist(0, 7));
    for (int offset = 0; offset < padded.length; offset += 64) {
      final words = List<int>.generate(
        16,
        (i) => bd.getUint32(offset + i * 4, Endian.big),
        growable: true,
      );
      _expandSha256Schedule(words);
      final working = _sha256Rounds(state, words);
      state = List<int>.generate(8, (i) => (state[i] + working[i]) & _u32Mask);
    }

    final out = Uint8List(32);
    final obd = ByteData.sublistView(out);
    for (int i = 0; i < 8; i++) {
      obd.setUint32(i * 4, state[i], Endian.big);
    }
    return out;
  }

  static int _rol16(int v) {
    v &= _u32Mask;
    return (((v << 16) | (v >> 16)) & _u32Mask);
  }

  /// Generates v2 Sec-MS-GEC token matching Python `edge_tts.drm.generate_sec_ms_gec_v2`.
  static String generateSecMsGec({double? unixTimestamp}) {
    double ticks = unixTimestamp ??
        (DateTime.now().toUtc().millisecondsSinceEpoch / 1000.0 + clockSkewSeconds);
    final secFloor = ticks.floor() + _winEpoch;
    final alignedSec = secFloor - (secFloor % 300);
    final ticksInt = alignedSec * 10000000;
    final strToHash = Uint8List.fromList(utf8.encode('$ticksInt$_trustedClientToken'));
    final digestBytes = _v2Sha256Digest(strToHash);
    final shaHex = digestBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();

    final bd = ByteData.sublistView(digestBytes);
    final keyA = bd.getUint32(0, Endian.little) | 1;
    final keyB = bd.getUint32(4, Endian.little) | 1;
    final factorA = (keyA * _cs64Factor) & _u32Mask;
    final factorB = (keyB * _cs64Factor) & _u32Mask;

    final terms = <int>[];
    final offsets = <int>[];
    for (int i = 0; i < _cs64Coefficients.length; i++) {
      terms.add((_cs64Coefficients[i][0] * (i.isEven ? factorA : factorB)) & _u32Mask);
      offsets.add(_cs64Coefficients[i][1]);
    }

    final prefixed = Uint8List(1 + strToHash.length);
    prefixed[0] = 0;
    prefixed.setRange(1, prefixed.length, strToHash);
    final padLen = (4 - (prefixed.length % 4)) % 4;
    final padded = Uint8List(prefixed.length + padLen);
    padded.setRange(0, prefixed.length, prefixed);
    final pbd = ByteData.sublistView(padded);
    final words = <int>[];
    for (int i = 0; i < padded.length; i += 4) {
      words.add(pbd.getUint32(i, Endian.little));
    }
    if (words.length.isOdd) {
      words.add(0);
    }

    for (int i = 0; i < words.length; i++) {
      final w = words[i];
      int term = (w * (i.isEven ? keyA : keyB)) & _u32Mask;
      int offset = (_rol16(w) * (i.isEven ? 0xEF0569FB : 0xC31713DB)) & _u32Mask;
      if (i == 0) {
        term = (term + ((_cs64Adj0 * factorA) & _u32Mask)) & _u32Mask;
        offset = (offset + _cs64Adj1) & _u32Mask;
      }
      terms.add(term);
      offsets.add(offset);
    }

    int swapAcc = 0, swapLast = 0, state = 0, acc = 0;
    for (int i = 0; i < terms.length; i += 2) {
      final x = terms[i];
      final y = terms[i + 1];

      int t = _rol16((offsets[i] + x) & _u32Mask);
      int q = (t * 0x76F50F34) & _u32Mask;
      swapAcc = (swapAcc + (((_rol16(q) * 0xC3EFEA97) + q) & _u32Mask)) & _u32Mask;

      t = _rol16((offsets[i + 1] + y) & _u32Mask);
      q = (t * 0x1881CE3C) & _u32Mask;
      swapLast = ((_rol16(q) * 0x35BD1EC9) + q) & _u32Mask;
      swapAcc = (swapAcc + swapLast) & _u32Mask;

      state = ((state * keyA) + x) & _u32Mask;
      state = (_rol16(state) * 0xCF98B111) & _u32Mask;
      state = (_rol16(state) * 0x87085B9F) & _u32Mask;
      state = (_rol16(state) * 0x12CEB96D) & _u32Mask;
      state = (_rol16(state) * 0x257E1D83) & _u32Mask;
      acc = (acc + state) & _u32Mask;

      t = ((state * keyB) + y) & _u32Mask;
      t = (_rol16(t) * 0xA27416F5) & _u32Mask;
      t = (_rol16(t) * 0xD38396FF) & _u32Mask;
      state = (_rol16((_rol16(t) * 0x7C932B89) & _u32Mask) * 0xBFA49F69) & _u32Mask;
      acc = (acc + state) & _u32Mask;
    }

    final outBytes = ByteData(8);
    outBytes.setUint32(0, (swapLast ^ state) & _u32Mask, Endian.little);
    outBytes.setUint32(4, (swapAcc ^ acc) & _u32Mask, Endian.little);
    final cs64Hex = outBytes.buffer
        .asUint8List()
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join()
        .toUpperCase();

    return '$cs64Hex-$shaHex';
  }

  static String _generateMuid() {
    final rng = Random.secure();
    return List<int>.generate(16, (_) => rng.nextInt(256))
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join()
        .toUpperCase();
  }

  static String _generateRequestId() {
    final rng = Random.secure();
    return List<int>.generate(16, (_) => rng.nextInt(256))
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  static String _escapeXml(String text) {
    return text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  /// Strips non-spoken stage tags, emojis, control chars, and ZWSP before TTS
  /// so Edge-TTS does not fail or return empty (0B) audio.
  static String sanitizeTextForTts(String raw) {
    var s = raw
        .replaceAll(RegExp(r'[\u0000-\u001F\u007F\u200B-\u200D\uFEFF\uFE0F]'), '')
        .replaceAll(RegExp(r'\[[^\]]*\]|\([^\)]*\)|【[^】]*】'), ' ')
        .replaceAll(RegExp(r'[♪♫★☆•◆◇■□●○►◀▶▲▼]'), ' ')
        .replaceAll(
          RegExp(r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]', unicode: true),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    // If only punctuation remains, treat as empty/unspoken
    if (s.replaceAll(RegExp(r'[!?.,។៕៖\-\s]+'), '').isEmpty) {
      return '';
    }
    return s;
  }

  static String buildSsml({
    required String text,
    required String voiceId,
    String rate = '+0%',
    String pitch = '+0Hz',
  }) {
    final cleaned = sanitizeTextForTts(text);
    final escaped = _escapeXml(cleaned);
    return "<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='en-US'>"
        "<voice name='$voiceId'>"
        "<prosody pitch='$pitch' rate='$rate' volume='+0%'>$escaped</prosody>"
        '</voice></speak>';
  }

  static String _escapeUnicodeForLog(String input) {
    final sb = StringBuffer();
    for (final rune in input.runes) {
      if (rune >= 0x20 && rune <= 0x7E) {
        sb.writeCharCode(rune);
      } else {
        sb.write('\\u{${rune.toRadixString(16).toUpperCase()}}');
      }
    }
    return sb.toString();
  }

  static void _logSegmentTts({
    required int index,
    required String voiceId,
    required int bytes,
    required String status,
    required String text,
    String? preservedPath,
  }) {
    // Edge-TTS outputs 48kbps CBR MP3 (~6 bytes/ms). Flag non-empty text with 0B or <100ms (<600B).
    final durationMs = bytes > 0 ? (bytes / 6.0).round() : 0;
    final flag = (text.trim().isNotEmpty && (bytes == 0 || durationMs < 100))
        ? ' [WARN:ZERO_OR_SHORT]'
        : '';
    debugPrint(
      '[TTS] [$index] | voice_id=$voiceId | status=$status$flag | '
      'byte_size=$bytes | duration_ms=$durationMs | '
      'text="$text" | unicode="${_escapeUnicodeForLog(text)}"'
      '${preservedPath != null ? ' | file=$preservedPath' : ''}',
    );
  }

  Future<TtsSynthesisResult> synthesizeSegments({
    required List<TimedSegment> segments,
    required TtsVoice defaultVoice,
    required String targetLangCode,
    bool autoGenderVoice = false,
    String speechRate = '+12%',
    void Function(double progress, String status)? onProgress,
    bool Function()? isCancelled,
    Future<String?> Function(String failedText)? onRephraseForTts,
  }) async {
    final cacheDir = await getTemporaryDirectory();
    final ttsDir = Directory('${cacheDir.path}/tts_cache');
    if (!await ttsDir.exists()) {
      await ttsDir.create(recursive: true);
    }
    final debugDir = Directory('${cacheDir.path}/tts_debug');
    if (!await debugDir.exists()) {
      await debugDir.create(recursive: true);
    }

    final results = List<TimedSegment>.from(segments);
    int completed = 0;
    int okCount = 0;
    int nextIndex = 0;
    final failedIndices = <int>[];

    final httpClient = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..maxConnectionsPerHost = 5
      ..userAgent =
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36 Edg/143.0.0.0';

    // Sliding pool of 4 workers + light 80ms pacing keeps Edge-TTS rate limits
    // happy while staying fast.
    const concurrency = 4;

    Future<void> worker() async {
      while (true) {
        if (isCancelled?.call() == true) break;
        final idx = nextIndex++;
        if (idx >= segments.length) break;

        final seg = segments[idx];
        final rawText = seg.translatedText.trim().isNotEmpty ? seg.translatedText.trim() : seg.text.trim();
        final text = sanitizeTextForTts(rawText);
        if (text.isEmpty) {
          _logSegmentTts(
            index: seg.index,
            voiceId: defaultVoice.id,
            bytes: 0,
            status: 'SKIPPED_EMPTY',
            text: rawText,
          );
          completed++;
          continue;
        }

        final voice = defaultVoice;
        final voiceId = voice.id;
        final startMs = (seg.start * 1000).round();
        final preservedPath = '${debugDir.path}/segment_${seg.index}_$startMs.mp3';

        final hash = sha1.convert(utf8.encode('$voiceId:$speechRate:$text')).toString().substring(0, 16);
        final outPath = '${ttsDir.path}/seg_tts_$hash.mp3';
        final outFile = File(outPath);

        if (await outFile.exists() && await outFile.length() > 700) {
          final cachedBytes = await outFile.length();
          await outFile.copy(preservedPath);
          _logSegmentTts(
            index: seg.index,
            voiceId: voiceId,
            bytes: cachedBytes,
            status: 'CACHED',
            text: text,
            preservedPath: preservedPath,
          );
          results[idx] = seg.copyWith(audioPath: preservedPath);
          okCount++;
          completed++;
        } else {
          // Light throttling between WebSocket requests
          await Future.delayed(const Duration(milliseconds: 80));
          final res = await _synthesizeSingleWithRetryDetailed(
            text: text,
            voiceId: voiceId,
            rate: speechRate,
            sharedClient: httpClient,
            maxAttempts: 3,
          );
          final audioBytes = res.bytes;
          if (audioBytes != null && audioBytes.length > 300) {
            await outFile.writeAsBytes(audioBytes, flush: false);
            await File(preservedPath).writeAsBytes(audioBytes, flush: false);
            _logSegmentTts(
              index: seg.index,
              voiceId: voiceId,
              bytes: audioBytes.length,
              status: 'OK(HTTP_101)',
              text: text,
              preservedPath: preservedPath,
            );
            results[idx] = seg.copyWith(audioPath: preservedPath);
            okCount++;
            completed++;
          } else {
            _logSegmentTts(
              index: seg.index,
              voiceId: voiceId,
              bytes: audioBytes?.length ?? 0,
              status: 'RETRY_QUEUED(${res.error ?? 'empty'})',
              text: text,
            );
            failedIndices.add(idx);
          }
        }
        onProgress?.call(
          completed / segments.length,
          'Synthesizing voice $completed/${segments.length} (${voice.name})...',
        );
      }
    }

    try {
      final workerCount = segments.length < concurrency ? segments.length : concurrency;
      await Future.wait(List.generate(workerCount, (_) => worker()));
    } finally {
      httpClient.close(force: true);
    }

    // Second-pass serial recovery: retry any dropped lines one-by-one with a fresh client
    // so Microsoft Edge-TTS rate-limit hiccups turn into ~0 missing/silent lines!
    if (failedIndices.isNotEmpty && isCancelled?.call() != true) {
      for (final idx in failedIndices) {
        if (isCancelled?.call() == true) break;
        final seg = segments[idx];
        final rawText = seg.translatedText.trim().isNotEmpty ? seg.translatedText.trim() : seg.text.trim();
        final text = sanitizeTextForTts(rawText);
        if (text.isEmpty) {
          completed++;
          continue;
        }
        final voice = defaultVoice;
        final voiceId = voice.id;

        await Future.delayed(const Duration(milliseconds: 300));
        // Fast 2-attempt check first; if Edge-TTS still fails, immediately & silently
        // ask Gemini (full fast-model 429 failover pool) to rephrase into simpler pure Khmer!
        final res = await _synthesizeSingleWithRetryDetailed(
          text: text,
          voiceId: voiceId,
          rate: speechRate,
          maxAttempts: 2,
        );
        Uint8List? audioBytes = res.bytes;
        String finalText = text;

        String finalStatus = 'RECOVERED_EDGE';
        if ((audioBytes == null || audioBytes.length <= 300) &&
            onRephraseForTts != null &&
            isCancelled?.call() != true) {
          final alt = await onRephraseForTts(text);
          final cleanedAlt = alt != null ? sanitizeTextForTts(alt) : '';
          if (cleanedAlt.isNotEmpty && cleanedAlt != text) {
            final altRes = await _synthesizeSingleWithRetryDetailed(
              text: cleanedAlt,
              voiceId: voiceId,
              rate: '+0%',
              maxAttempts: 3,
            );
            if (altRes.bytes != null && altRes.bytes!.length > 300) {
              audioBytes = altRes.bytes;
              finalText = cleanedAlt;
              finalStatus = 'RECOVERED_REPHRASE';
            }
          }
        }

        // Last quick Edge-TTS fallback on original text with neutral +0% if rephrase was unavailable
        if ((audioBytes == null || audioBytes.length <= 300) && isCancelled?.call() != true) {
          final finalRes = await _synthesizeSingleWithRetryDetailed(
            text: '${text.replaceAll(RegExp(r'[!?.,]+$'), '').trim()} ។',
            voiceId: voiceId,
            rate: '+0%',
            maxAttempts: 2,
          );
          if (finalRes.bytes != null && finalRes.bytes!.length > 300) {
            audioBytes = finalRes.bytes;
            finalStatus = 'RECOVERED_NEUTRAL';
          }
        }

        // True last-resort safety net: if Edge-TTS failed all attempts, use Google TTS
        // so this line is NEVER dead silent in the exported video.
        if ((audioBytes == null || audioBytes.length <= 300) && isCancelled?.call() != true) {
          final gttsBytes = await _synthesizeGoogleTtsFallback(finalText, targetLangCode);
          if (gttsBytes != null && gttsBytes.length > 300) {
            audioBytes = gttsBytes;
            finalStatus = 'RECOVERED_GTTS';
          }
        }

        if (audioBytes != null && audioBytes.length > 300) {
          final finalHash = sha1.convert(utf8.encode('$voiceId:$speechRate:$finalText')).toString().substring(0, 16);
          final finalPath = '${ttsDir.path}/seg_tts_$finalHash.mp3';
          final startMs = (seg.start * 1000).round();
          final preservedPath = '${debugDir.path}/segment_${seg.index}_$startMs.mp3';
          await File(finalPath).writeAsBytes(audioBytes, flush: false);
          await File(preservedPath).writeAsBytes(audioBytes, flush: false);
          _logSegmentTts(
            index: seg.index,
            voiceId: voiceId,
            bytes: audioBytes.length,
            status: finalStatus,
            text: finalText,
            preservedPath: preservedPath,
          );
          results[idx] = seg.copyWith(
            translatedText: finalText,
            audioPath: preservedPath,
          );
          okCount++;
        } else {
          _logSegmentTts(
            index: seg.index,
            voiceId: voiceId,
            bytes: audioBytes?.length ?? 0,
            status: 'FAILED(${res.error ?? 'empty audio'})',
            text: finalText,
          );
          ErrorLogService.instance.record(
            'Edge-TTS',
            'Failed segment #${seg.index}: $finalText (${res.error ?? 'empty audio'})',
          );
        }
        completed++;
        onProgress?.call(
          completed / segments.length,
          'Synthesizing voice $completed/${segments.length} (${voice.name})...',
        );
      }
    }

    return TtsSynthesisResult(
      voiceId: defaultVoice.id,
      voiceName: defaultVoice.name,
      synthesizedCount: okCount,
      totalCount: segments.length,
      segmentsWithAudio: results,
      isSuccess: okCount > 0,
    );
  }

  /// Last-resort TTS fallback using Google Translate TTS (`client=tw-ob`) when
  /// Edge-TTS fails all retry/rephrase attempts, preventing silent gaps.
  Future<Uint8List?> _synthesizeGoogleTtsFallback(String text, String langCode) async {
    final cleaned = text
        .replaceAll(RegExp(r'[\u200B-\u200D\uFEFF]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return null;
    final tl = langCode.trim().isEmpty ? 'km' : langCode.trim().toLowerCase();
    final clipped = cleaned.length > 180 ? cleaned.substring(0, 180) : cleaned;
    final uri = Uri.https('translate.google.com', '/translate_tts', {
      'ie': 'UTF-8',
      'client': 'tw-ob',
      'tl': tl,
      'q': clipped,
    });
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 8));
      req.headers.set(
        HttpHeaders.userAgentHeader,
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
      );
      final resp = await req.close().timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) return null;
      final builder = BytesBuilder(copy: false);
      await for (final chunk in resp) {
        builder.add(chunk);
      }
      final bytes = builder.takeBytes();
      return bytes.length > 300 ? bytes : null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<Uint8List?> synthesizeSingleBytes({
    required String text,
    required String voiceId,
  }) {
    return _synthesizeSingleWithRetry(text: text, voiceId: voiceId);
  }

  Future<Uint8List?> _synthesizeSingleWithRetry({
    required String text,
    required String voiceId,
    String rate = '+12%',
    HttpClient? sharedClient,
  }) async {
    final res = await _synthesizeSingleWithRetryDetailed(
      text: text,
      voiceId: voiceId,
      rate: rate,
      sharedClient: sharedClient,
    );
    return res.bytes;
  }

  Future<({Uint8List? bytes, String? error})> _synthesizeSingleWithRetryDetailed({
    required String text,
    required String voiceId,
    String rate = '+12%',
    HttpClient? sharedClient,
    int maxAttempts = 4,
  }) async {
    String? lastErr;
    for (int attempt = 0; attempt < maxAttempts; attempt++) {
      try {
        String useText = text;
        String useRate = rate;
        if (attempt == 2 && !text.endsWith('។') && !text.endsWith('?') && !text.endsWith('!')) {
          useText = '$text ។';
        } else if (attempt == 3) {
          useText = '${text.replaceAll(RegExp(r'[!?.,]+$'), '').trim()} ។';
          useRate = '+0%';
        } else if (attempt == 4) {
          useText = '${text.replaceAll(RegExp(r'[!?.,]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim()}។';
          useRate = '+0%';
        } else if (attempt >= 5) {
          useText = text.replaceAll(RegExp(r'[!?.,]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
          useRate = '+5%';
        }
        final bytes = await _edgeStreamBytes(
          text: useText,
          voiceId: voiceId,
          rate: useRate,
          sharedClient: sharedClient,
        );
        if (bytes.length > 300) return (bytes: bytes, error: null);
        lastErr = 'empty audio (${bytes.length}B)';
      } catch (e) {
        lastErr = e.toString();
      }
      await Future.delayed(Duration(milliseconds: 300 * (attempt + 1)));
    }
    return (bytes: null, error: lastErr);
  }

  static String _dateToString() {
    final now = DateTime.now().toUtc();
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final d = days[now.weekday - 1];
    final m = months[now.month - 1];
    final day = now.day.toString().padLeft(2, '0');
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final ss = now.second.toString().padLeft(2, '0');
    return '$d $m $day ${now.year} $hh:$mm:$ss GMT+0000 (Coordinated Universal Time)';
  }

  Future<WebSocket> _connectEdgeWebSocket(String url, {HttpClient? sharedClient}) async {
    final httpsUrl = url.replaceFirst('wss://', 'https://');
    final ownsClient = sharedClient == null;
    final client = sharedClient ??
        (HttpClient()
          ..connectionTimeout = const Duration(seconds: 10)
          ..userAgent =
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36 Edg/143.0.0.0');

    final rng = Random.secure();
    final keyBytes = List<int>.generate(16, (_) => rng.nextInt(256));
    final wsKey = base64Encode(keyBytes);

    final req = await client.getUrl(Uri.parse(httpsUrl));
    req.headers.set('Connection', 'Upgrade');
    req.headers.set('Upgrade', 'websocket');
    req.headers.set('Sec-WebSocket-Version', '13');
    req.headers.set('Sec-WebSocket-Key', wsKey);
    req.headers.set('Pragma', 'no-cache');
    req.headers.set('Cache-Control', 'no-cache');
    req.headers.set('Origin', 'chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold');
    req.headers.set('Accept-Language', 'en-US,en;q=0.9');
    req.headers.set('Cookie', 'muid=${_generateMuid()};');

    final resp = await req.close().timeout(const Duration(seconds: 15));
    if (resp.statusCode != 101) {
      final dateHdr = resp.headers.value('date');
      if (resp.statusCode == 403 && dateHdr != null) {
        try {
          final serverDt = HttpDate.parse(dateHdr).toUtc();
          final localSec = DateTime.now().toUtc().millisecondsSinceEpoch / 1000.0;
          clockSkewSeconds = (serverDt.millisecondsSinceEpoch / 1000.0) - localSec;
        } catch (_) {}
      }
      if (ownsClient) client.close(force: true);
      throw WebSocketException('HTTP status code: ${resp.statusCode}');
    }
    final socket = await resp.detachSocket();
    return WebSocket.fromUpgradedSocket(socket, serverSide: false);
  }

  Future<Uint8List> _edgeStreamBytes({
    required String text,
    required String voiceId,
    String rate = '+12%',
    HttpClient? sharedClient,
  }) async {
    final reqId = _generateRequestId();
    final gec = generateSecMsGec();
    final url =
        '$_wssBase?TrustedClientToken=$_trustedClientToken&ConnectionId=$reqId'
        '&Sec-MS-GEC=$gec&Sec-MS-GEC-Version=$_secMsGecVersion';

    final ws = await _connectEdgeWebSocket(url, sharedClient: sharedClient);

    final audioBuffer = BytesBuilder(copy: false);
    final completer = Completer<Uint8List>();

    ws.listen(
      (dynamic message) {
        if (message is String) {
          if (message.contains('Path:turn.end')) {
            if (!completer.isCompleted) {
              completer.complete(audioBuffer.toBytes());
            }
            ws.close();
          }
        } else if (message is List<int>) {
          final bytes = Uint8List.fromList(message);
          if (bytes.length > 2) {
            final headerLen = (bytes[0] << 8) | bytes[1];
            final dataStart = 2 + headerLen;
            if (dataStart < bytes.length) {
              final headerStr = utf8.decode(bytes.sublist(2, dataStart), allowMalformed: true);
              if (headerStr.contains('Path:audio')) {
                audioBuffer.add(bytes.sublist(dataStart));
              }
            }
          }
        }
      },
      onError: (Object err) {
        if (!completer.isCompleted) completer.completeError(err);
      },
      onDone: () {
        if (!completer.isCompleted) completer.complete(audioBuffer.toBytes());
      },
      cancelOnError: true,
    );

    final ts = _dateToString();
    final configMsg = 'X-Timestamp:$ts\r\n'
        'Content-Type:application/json; charset=utf-8\r\n'
        'Path:speech.config\r\n\r\n'
        '{"context":{"synthesis":{"audio":{"metadataoptions":{"sentenceBoundaryEnabled":"false","wordBoundaryEnabled":"false"},'
        '"outputFormat":"audio-24khz-48kbitrate-mono-mp3"}}}}\r\n';
    ws.add(configMsg);

    final ssml = buildSsml(text: text, voiceId: voiceId, rate: rate);
    final ssmlMsg = 'X-RequestId:$reqId\r\n'
        'Content-Type:application/ssml+xml\r\n'
        'X-Timestamp:${ts}Z\r\n'
        'Path:ssml\r\n\r\n'
        '$ssml';
    ws.add(ssmlMsg);

    return completer.future.timeout(const Duration(seconds: 18), onTimeout: () {
      ws.close();
      return audioBuffer.toBytes();
    });
  }
}
