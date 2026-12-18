import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ai_video_translat/config/app_config.dart';
import 'package:ai_video_translat/main.dart';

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
}
