import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ai_video_translat/config/app_config.dart';
import 'package:ai_video_translat/main.dart';
import 'package:ai_video_translat/models/translation_model.dart';
import 'package:ai_video_translat/providers/translation_provider.dart';
import 'package:ai_video_translat/services/background_task_service.dart';
import 'package:ai_video_translat/services/gemini_service.dart';
import 'package:ai_video_translat/services/licensing_service.dart';
import 'package:ai_video_translat/services/tts_service.dart';
import 'package:ai_video_translat/services/voice_mapper.dart';
import 'package:ai_video_translat/services/voice_pitch_detector.dart';
import 'package:ai_video_translat/views/script_editor_screen.dart';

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

    final singleVoicePool = GeminiService.rankModelsForPool(rawModels, isMultimodal: false);
    expect(singleVoicePool.first, 'gemini-2.5-flash-lite');
    expect(singleVoicePool, contains('gemini-2.5-flash'));
    expect(singleVoicePool, contains('gemini-2.0-flash'));
    expect(singleVoicePool, contains('gemma-3-27b-it'));
    expect(singleVoicePool, contains('gemini-3-flash-preview'));
    expect(singleVoicePool, isNot(contains('text-embedding-004')));
    expect(singleVoicePool, isNot(contains('gemini-live-2.5-flash-preview')));
    expect(singleVoicePool.indexOf('gemini-2.5-flash-lite') < singleVoicePool.indexOf('gemini-2.5-flash'), isTrue);

    final multimodalPool = GeminiService.rankModelsForPool(rawModels, isMultimodal: true);
    expect(multimodalPool.first, 'gemini-2.5-flash');
    expect(multimodalPool, isNot(contains('gemma-3-27b-it')));
    expect(multimodalPool.indexOf('gemini-2.5-flash') < multimodalPool.indexOf('gemini-2.5-flash-lite'), isTrue);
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

  test('TranslationProvider delegates cancellation to BackgroundTaskManager cleanly', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final fakeBg = _FakeBackgroundTaskManager();
    final provider = TranslationProvider(backgroundTaskManager: fakeBg);
    await provider.cancelProcessing();
    expect(fakeBg.cancelledCount, 1);
    expect(provider.status, AppStateStatus.idle);
    expect(provider.statusMessage, 'Cancelled');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    provider.dispose();
  });

  test('VoiceMapper maps male/female speakers to exact TTS voices and preserves explicit fallback', () {
    expect(
      VoiceMapper.resolveVoice(langCode: 'km', genderOrSpeaker: 'male', fallback: TtsVoice.sreymom).id,
      'km-KH-PisethNeural',
    );
    expect(
      VoiceMapper.resolveVoice(langCode: 'km', genderOrSpeaker: 'female', fallback: TtsVoice.piseth).id,
      'km-KH-SreymomNeural',
    );
    expect(
      VoiceMapper.resolveVoice(langCode: 'en', genderOrSpeaker: 'male', fallback: TtsVoice.ava).id,
      'en-US-AndrewNeural',
    );
    expect(
      VoiceMapper.resolveVoice(langCode: 'km', genderOrSpeaker: 'unknown', fallback: TtsVoice.piseth).id,
      'km-KH-PisethNeural',
    );

    const maleSeg = TimedSegment(index: 0, start: 0, end: 2, text: 'Hi', translatedText: 'សួស្តី', gender: 'M');
    const femaleSeg = TimedSegment(index: 1, start: 2, end: 4, text: 'Hello', translatedText: 'ចាស', gender: 'F');
    expect(maleSeg.speaker, 'male');
    expect(femaleSeg.speaker, 'female');
  });

  test('GeminiService.parseTranslatedSegmentGender parses male/female/speaker and respects fallback', () {
    expect(GeminiService.parseTranslatedSegmentGender({'gender': 'male'}, 'F'), 'M');
    expect(GeminiService.parseTranslatedSegmentGender({'speaker': 'female'}, 'M'), 'F');
    expect(GeminiService.parseTranslatedSegmentGender({'gender': 'M'}, 'F'), 'M');
    expect(GeminiService.parseTranslatedSegmentGender({'gender': 'unknown'}, 'M'), 'M');
    expect(GeminiService.parseTranslatedSegmentGender({'gender': 'female'}, 'M', conf: 0.45), 'M');
  });

  test('VoiceMapper.applyKhmerKeywordSafetyCheck overrides self-markers and ignores quoted speech', () {
    expect(VoiceMapper.applyKhmerKeywordSafetyCheck('បាទ អូខេបង', 'F'), 'M');
    expect(VoiceMapper.applyKhmerKeywordSafetyCheck('ខ្ញុំបាទយល់ព្រម', 'F'), 'M');
    expect(VoiceMapper.applyKhmerKeywordSafetyCheck('ចាស ទៅឥឡូវ', 'M'), 'F');
    expect(VoiceMapper.applyKhmerKeywordSafetyCheck('នាងខ្ញុំសូមអរគុណ', 'M'), 'F');
    // Quoted speech should NOT flip the speaker's gender
    expect(VoiceMapper.applyKhmerKeywordSafetyCheck('គាត់និយាយថា "ចាស" មុននេះ', 'M'), 'M');
    expect(VoiceMapper.applyKhmerKeywordSafetyCheck('នាងប្រាប់ថា "បាទ" ទេ', 'F'), 'F');
  });

  test('TtsService.sanitizeTextForTts strips tags/emojis/ZWSP and escapes XML in buildSsml', () {
    expect(TtsService.sanitizeTextForTts('[music] សួស្តី\u200b 😊 (laugh) ♪'), 'សួស្តី');
    expect(TtsService.sanitizeTextForTts('... ♪ ♫ !!!'), '');
    final ssml = TtsService.buildSsml(text: 'A & B < C > D', voiceId: 'km-KH-SreymomNeural');
    expect(ssml, contains('A &amp; B &lt; C &gt; D'));
  });

  testWidgets('ScriptEditorScreen renders CapCut-style editor & supports add/delete clips',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final provider = TranslationProvider(backgroundTaskManager: NoopBackgroundTaskManager());
    await tester.pumpWidget(
      ChangeNotifierProvider<TranslationProvider>.value(
        value: provider,
        child: const MaterialApp(home: Scaffold(body: ScriptEditorScreen())),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Export MP4'), findsOneWidget);
    expect(find.textContaining('Piseth'), findsOneWidget);
    expect(find.textContaining('Sreymom'), findsOneWidget);
    expect(find.text('+ Add Voice'), findsOneWidget);

    final idx = provider.addSegmentAt(2.0, translatedText: 'សួស្តីបង', gender: 'M');
    expect(idx, 0);
    expect(provider.result?.segments.length, 1);
    expect(provider.result?.segments.first.gender, 'M');

    provider.deleteSegment(0);
    expect(provider.result?.segments.isEmpty, isTrue);
  });
}

class _FakeBackgroundTaskManager extends NoopBackgroundTaskManager {
  int cancelledCount = 0;

  @override
  Future<void> cancelTask() async {
    cancelledCount++;
  }
}
