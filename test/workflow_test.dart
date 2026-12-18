import 'package:flutter_test/flutter_test.dart';
import 'package:ai_video_translat/models/translation_model.dart';
import 'package:ai_video_translat/services/anti_copyright_service.dart';
import 'package:ai_video_translat/services/gemini_service.dart';
import 'package:ai_video_translat/services/licensing_service.dart';
import 'package:ai_video_translat/services/settings_service.dart';
import 'package:ai_video_translat/services/tts_service.dart';

void main() {
  group('LicensingService (KeyGenerator Phone PHN parity)', () {
    test('validates 5-part PHN phone key signature', () {
      const durCode = '30D';
      const sec = 30 * 86400;
      const nonce = 'A1B2C3D4';
      final secHex = sec.toRadixString(16).toUpperCase();
      final sig = LicensingService.computeKeySignature(durCode, sec, nonce);
      expect(sig, equals('582E4DF11F33'));
      final key = 'PHN-$durCode-$nonce-$secHex-$sig';

      final parsed = LicensingService.parseAndVerifyKeySignature(key);
      expect(parsed.valid, isTrue);
      expect(parsed.durCode, durCode);
      expect(parsed.sec, sec);
    });

    test('rejects PC ACT-... key on phone app', () {
      final parsed = LicensingService.parseAndVerifyKeySignature('ACT-LIFE-CFA98D7C-0-F00A054A6D50');
      expect(parsed.valid, isFalse);
      expect(parsed.error, contains('PC'));
    });

    test('rejects tampered PHN key signature', () {
      final parsed = LicensingService.parseAndVerifyKeySignature('PHN-LIFE-12345678-0-DEADBEEF0000');
      expect(parsed.valid, isFalse);
    });
  });

  group('TtsService (Edge-TTS DRM & SSML)', () {
    test('generates v2 Sec-MS-GEC token in <16hex>-<64hex> format', () {
      final token = TtsService.generateSecMsGec(unixTimestamp: 1700000000.0);
      expect(RegExp(r'^[0-9A-F]{16}-[0-9A-F]{64}$').hasMatch(token), isTrue);
    });

    test('escapes XML entities in SSML', () {
      final ssml = TtsService.buildSsml(
        text: 'សួស្តី <test> & "Khmer"',
        voiceId: 'km-KH-SreymomNeural',
      );
      expect(ssml, contains('km-KH-SreymomNeural'));
      expect(ssml, contains('&lt;test&gt; &amp; &quot;Khmer&quot;'));
    });
  });

  group('AntiCopyrightService', () {
    test('builds non-empty video & audio filters for ultra_shield_pro', () {
      final vf = AntiCopyrightService.buildVideoFilter('ultra_shield_pro', width: 1080, height: 1920);
      final af = AntiCopyrightService.buildAudioShieldFilter('ultra_shield_pro');
      expect(vf, contains('rotate='));
      expect(vf, contains('crop='));
      expect(vf, contains('hue='));
      expect(af, contains('asetrate=44100*1.015'));
    });

    test('returns empty filters for none', () {
      expect(AntiCopyrightService.buildVideoFilter('none'), isEmpty);
      expect(AntiCopyrightService.buildAudioShieldFilter('none'), isEmpty);
    });
  });

  group('TimedSegment SRT', () {
    test('formats SRT block accurately', () {
      const seg = TimedSegment(
        index: 0,
        start: 1.25,
        end: 4.5,
        text: 'Hello',
        translatedText: 'សួស្តី',
      );
      final srt = seg.toSrtBlock(1);
      expect(srt, contains('00:00:01,250 --> 00:00:04,500'));
      expect(srt, contains('សួស្តី'));
    });
  });

  group('SettingsService encryption', () {
    test('encrypts and decrypts API keys payload with HWID', () {
      const hwid = 'AABBCCDDEEFF001122334455';
      const plain = '{"gemini":["AIzaTest123"],"groq":["gsk_Test456"]}';
      final enc = SettingsService.encryptPayload(plain, hwid);
      expect(enc, isNot(equals(plain)));
      final dec = SettingsService.decryptPayload(enc, hwid);
      expect(dec, equals(plain));
    });
  });

  group('GeminiService Thai/Lao guard', () {
    test('strips all Thai and Lao characters when pureKhmer is true', () {
      const mixed = 'សួស្តី ท่าน ศิษย์ ខ្នំ ลาว';
      final cleaned = GeminiService.sanitizeText(mixed, pureKhmer: true);
      expect(RegExp(r'[\u0e00-\u0eff]').hasMatch(cleaned), isFalse);
      expect(cleaned, contains('សួស្តី'));
    });

    test('parses SRT blocks cleanly', () {
      const srt = '''
1
00:00:01,000 --> 00:00:03,500
Hello world!

2
00:00:04,000 --> 00:00:06,200
How are you?
''';
      final segs = GeminiService.parseSrt(srt);
      expect(segs.length, equals(2));
      expect(segs[0].start, closeTo(1.0, 0.01));
      expect(segs[1].end, closeTo(6.2, 0.01));
      expect(segs[0].text, equals('Hello world!'));
    });
  });
}
