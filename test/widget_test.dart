import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ai_video_translat/config/app_config.dart';
import 'package:ai_video_translat/main.dart';
import 'package:ai_video_translat/models/translation_model.dart';
import 'package:ai_video_translat/services/gemini_service.dart';
import 'package:ai_video_translat/services/licensing_service.dart';
import 'package:ai_video_translat/services/voice_pitch_detector.dart';

void main() {
  testWidgets('Blocks entry with LicenseGateScreen when no active license exists',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MyApp());
    for (int i = 0; i < 15 && find.text('Activate & Unlock App').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }

    expect(find.text('Activate & Unlock App'), findsOneWidget);
    expect(find.text('Studio'), findsNothing);
  });

  testWidgets('Unlocks Studio, Script, and Settings tabs when valid license exists',
      (WidgetTester tester) async {
    const hwid = 'AABBCCDDEEFF001122334455';
    const keyStr = '${AppConfig.phoneLicensePrefix}-LIFE-12345678-0-ABCDEF123456';
    const actAt = 1700000000;
    const expAt = 4853600000;
    final payload =
        '${AppConfig.phoneLicenseSaltPrefix}:PHONE:$hwid:$actAt:$expAt:$keyStr:${AppConfig.phoneLicenseMasterKey}';
    final sig = Hmac(sha256, utf8.encode(AppConfig.phoneLicenseMasterKey))
        .convert(utf8.encode(payload))
        .toString();
    final licB64 = base64Encode(utf8.encode(jsonEncode({
      'key': keyStr,
      'dur_code': 'LIFE',
      'duration_seconds': 0,
      'activated_at': actAt,
      'expires_at': expAt,
      'bound_hwid': hwid,
      'signature': sig,
    })));

    SharedPreferences.setMockInitialValues({
      'ai_vt_device_hwid': hwid,
      'ai_vt_phone_license_data_b64': licB64,
      'settings_gemini_keys': ['AIzaTest'],
    });

    await tester.pumpWidget(const MyApp());
    for (int i = 0; i < 40 && find.text('Studio').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }

    expect(find.text('AI Video Translator'), findsOneWidget);
    expect(find.text('Studio'), findsOneWidget);
    expect(find.text('My Video'), findsOneWidget);
    expect(find.text('Script'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
  });

  test('VoicePitchDetector YIN separates male harmonics and female voices without octave bias', () {
    Uint8List synthPcm(double f0Hz, {double harmonic2Amp = 0.0}) {
      const sampleRate = 16000;
      const samples = 512;
      final bd = ByteData(samples * 2);
      for (int i = 0; i < samples; i++) {
        final t = i / sampleRate;
        final val = 0.45 * math.sin(2 * math.pi * f0Hz * t) +
            harmonic2Amp * math.sin(2 * math.pi * (f0Hz * 2) * t);
        final intSample = (val.clamp(-1.0, 1.0) * 32767).round();
        bd.setInt16(i * 2, intSample, Endian.little);
      }
      return bd.buffer.asUint8List();
    }

    final male110 = VoicePitchDetector.estimatePitchHzForTest(synthPcm(110.0));
    final maleHarmonic = VoicePitchDetector.estimatePitchHzForTest(synthPcm(115.0, harmonic2Amp: 0.35));
    final female185 = VoicePitchDetector.estimatePitchHzForTest(synthPcm(185.0));
    final female220 = VoicePitchDetector.estimatePitchHzForTest(synthPcm(220.0));

    expect(male110, isNotNull);
    expect(VoicePitchDetector.classifyPitchGender(male110!), 'M');

    expect(maleHarmonic, isNotNull);
    expect(VoicePitchDetector.classifyPitchGender(maleHarmonic!), 'M');

    expect(female185, isNotNull);
    expect(VoicePitchDetector.classifyPitchGender(female185!), 'F');

    expect(female220, isNotNull);
    expect(VoicePitchDetector.classifyPitchGender(female220!), 'F');
  });

  test('TimedSegment.normalizeGender and TtsVoice.forGenderAndLanguage map Male/male/M to Piseth', () {
    expect(TimedSegment.normalizeGender('Male'), 'M');
    expect(TimedSegment.normalizeGender('male'), 'M');
    expect(TimedSegment.normalizeGender('M'), 'M');
    expect(TimedSegment.normalizeGender('Female'), 'F');
    expect(TimedSegment.normalizeGender('F'), 'F');

    expect(TtsVoice.forGenderAndLanguage('km', 'Male', TtsVoice.sreymom).id, TtsVoice.piseth.id);
    expect(TtsVoice.forGenderAndLanguage('km', 'M', TtsVoice.sreymom).id, TtsVoice.piseth.id);
    expect(TtsVoice.forGenderAndLanguage('km', 'Female', TtsVoice.piseth).id, TtsVoice.sreymom.id);
    expect(TtsVoice.forGenderAndLanguage('km', 'F', TtsVoice.piseth).id, TtsVoice.sreymom.id);
  });

  test('GeminiService.rankModelsForPool separates Smart Multimodal vs High-Quota Free pools', () {
    const rawModels = [
      'models/gemini-2.5-flash-lite',
      'models/gemini-2.5-flash',
      'models/gemini-2.0-flash',
      'models/gemini-2.5-pro',
      'models/gemma-3-27b-it',
      'models/text-embedding-004',
      'models/gemini-3-flash-preview',
      'models/gemini-live-2.5-flash-preview',
    ];

    final mmPool = GeminiService.rankModelsForPool(rawModels, isMultimodal: true);
    expect(mmPool.first, 'gemini-2.5-flash');
    expect(mmPool, contains('gemini-2.0-flash'));
    expect(mmPool, contains('gemini-2.5-pro'));
    expect(mmPool, contains('gemini-3-flash-preview'));
    expect(mmPool, isNot(contains('gemma-3-27b-it')));
    expect(mmPool, isNot(contains('text-embedding-004')));
    expect(mmPool, isNot(contains('gemini-live-2.5-flash-preview')));

    final freePool = GeminiService.rankModelsForPool(rawModels, isMultimodal: false);
    expect(freePool.first, 'gemini-2.5-flash-lite');
    expect(freePool, contains('gemma-3-27b-it'));
    expect(freePool.indexOf('gemma-3-27b-it') < freePool.indexOf('gemini-2.5-flash'), isTrue);
  });

  test('LicensingService.parseAndVerifyKeySignature validates format and rejects tampering', () {
    const durCode = '30D';
    const sec = 30 * 86400;
    const nonce = 'A1B2C3';
    final sig = LicensingService.computeKeySignature(durCode, sec, nonce);
    final validKey = 'PHN-$durCode-$nonce-${sec.toRadixString(16).toUpperCase()}-$sig';

    final ok = LicensingService.parseAndVerifyKeySignature(validKey);
    expect(ok.valid, isTrue);
    expect(ok.durCode, durCode);
    expect(ok.sec, sec);

    expect(LicensingService.parseAndVerifyKeySignature('ACT-30D-A1B2-1234-ABCDEF123456').valid, isFalse);
    expect(LicensingService.parseAndVerifyKeySignature('PHN-30D-A1B2C3--1-$sig').valid, isFalse);
    expect(LicensingService.parseAndVerifyKeySignature('PHN-30D-A1B2C3-${sec.toRadixString(16)}-000000000000').valid, isFalse);
    expect(LicensingService.parseAndVerifyKeySignature('PHN-BAD!@#-A1B2-10-$sig').valid, isFalse);
  });
}
