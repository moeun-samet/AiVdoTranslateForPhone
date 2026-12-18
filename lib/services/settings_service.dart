import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config/app_config.dart';

class AppSettings {
  final List<String> geminiApiKeys;
  final List<String> groqApiKeys;
  final String antiCopyrightStyle;
  final String vocalRemovalMode; // 'acoustic_suppress', 'duck_only', 'mute_original'
  final bool autoGenderVoice;
  final bool muxSubtitles;
  final double voiceSpeed;
  final double bgmVolume;
  final bool fast720pRender;
  final bool enableSyncVoice;
  final bool enableBlurMask;
  final double blurMaskY;
  final double blurMaskHeight;
  final String? logoPath;
  final String logoPosition; // 'top_right', 'top_left', 'bottom_right', 'bottom_left'
  final double logoScale;
  final double logoX;
  final double logoY;

  const AppSettings({
    this.geminiApiKeys = const [],
    this.groqApiKeys = const [],
    this.antiCopyrightStyle = 'ultra_shield_pro',
    this.vocalRemovalMode = 'mute_original',
    this.autoGenderVoice = false,
    this.muxSubtitles = false,
    this.voiceSpeed = 1.0,
    this.bgmVolume = 0.35,
    this.fast720pRender = true,
    this.enableSyncVoice = false,
    this.enableBlurMask = false,
    this.blurMaskY = 0.78,
    this.blurMaskHeight = 0.14,
    this.logoPath,
    this.logoPosition = 'top_right',
    this.logoScale = 0.16,
    this.logoX = 0.78,
    this.logoY = 0.04,
  });

  String? get primaryGeminiKey =>
      geminiApiKeys.isNotEmpty ? geminiApiKeys.first : (AppConfig.defaultGeminiApiKey.isNotEmpty ? AppConfig.defaultGeminiApiKey : null);

  String? get primaryGroqKey =>
      groqApiKeys.isNotEmpty ? groqApiKeys.first : (AppConfig.defaultGroqApiKey.isNotEmpty ? AppConfig.defaultGroqApiKey : null);

  AppSettings copyWith({
    List<String>? geminiApiKeys,
    List<String>? groqApiKeys,
    String? antiCopyrightStyle,
    String? vocalRemovalMode,
    bool? autoGenderVoice,
    bool? muxSubtitles,
    double? voiceSpeed,
    double? bgmVolume,
    bool? fast720pRender,
    bool? enableSyncVoice,
    bool? enableBlurMask,
    double? blurMaskY,
    double? blurMaskHeight,
    String? logoPath,
    bool clearLogo = false,
    String? logoPosition,
    double? logoScale,
    double? logoX,
    double? logoY,
  }) {
    return AppSettings(
      geminiApiKeys: geminiApiKeys ?? this.geminiApiKeys,
      groqApiKeys: groqApiKeys ?? this.groqApiKeys,
      antiCopyrightStyle: antiCopyrightStyle ?? this.antiCopyrightStyle,
      vocalRemovalMode: vocalRemovalMode ?? this.vocalRemovalMode,
      autoGenderVoice: autoGenderVoice ?? this.autoGenderVoice,
      muxSubtitles: muxSubtitles ?? this.muxSubtitles,
      voiceSpeed: voiceSpeed ?? this.voiceSpeed,
      bgmVolume: bgmVolume ?? this.bgmVolume,
      fast720pRender: fast720pRender ?? this.fast720pRender,
      enableSyncVoice: enableSyncVoice ?? this.enableSyncVoice,
      enableBlurMask: enableBlurMask ?? this.enableBlurMask,
      blurMaskY: blurMaskY ?? this.blurMaskY,
      blurMaskHeight: blurMaskHeight ?? this.blurMaskHeight,
      logoPath: clearLogo ? null : (logoPath ?? this.logoPath),
      logoPosition: logoPosition ?? this.logoPosition,
      logoScale: logoScale ?? this.logoScale,
      logoX: logoX ?? this.logoX,
      logoY: logoY ?? this.logoY,
    );
  }
}

class SettingsService {
  static const _kGeminiKeys = 'settings_gemini_keys';
  static const _kGroqKeys = 'settings_groq_keys';
  static const _kAntiCopyright = 'settings_anti_copyright';
  static const _kVocalMode = 'settings_vocal_mode';
  static const _kAutoGender = 'settings_auto_gender';
  static const _kMuxSubs = 'settings_mux_subs';
  static const _kVoiceSpeed = 'settings_voice_speed';
  static const _kBgmVolume = 'settings_bgm_volume';
  static const _kFast720p = 'settings_fast_720p';
  static const _kSyncVoice = 'settings_sync_voice';
  static const _kEnableBlur = 'settings_enable_blur';
  static const _kBlurY = 'settings_blur_y';
  static const _kBlurH = 'settings_blur_h';
  static const _kLogoPath = 'settings_logo_path';
  static const _kLogoPos = 'settings_logo_pos';
  static const _kLogoScale = 'settings_logo_scale';
  static const _kLogoX = 'settings_logo_x';
  static const _kLogoY = 'settings_logo_y';

  Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    return AppSettings(
      geminiApiKeys: prefs.getStringList(_kGeminiKeys) ?? const [],
      groqApiKeys: prefs.getStringList(_kGroqKeys) ?? const [],
      antiCopyrightStyle: prefs.getString(_kAntiCopyright) ?? 'ultra_shield_pro',
      vocalRemovalMode: prefs.getString(_kVocalMode) ?? 'mute_original',
      autoGenderVoice: prefs.getBool(_kAutoGender) ?? false,
      muxSubtitles: prefs.getBool(_kMuxSubs) ?? false,
      voiceSpeed: prefs.getDouble(_kVoiceSpeed) ?? 1.0,
      bgmVolume: prefs.getDouble(_kBgmVolume) ?? 0.35,
      fast720pRender: prefs.getBool(_kFast720p) ?? true,
      enableSyncVoice: prefs.getBool(_kSyncVoice) ?? false,
      enableBlurMask: prefs.getBool(_kEnableBlur) ?? false,
      blurMaskY: prefs.getDouble(_kBlurY) ?? 0.78,
      blurMaskHeight: prefs.getDouble(_kBlurH) ?? 0.14,
      logoPath: prefs.getString(_kLogoPath),
      logoPosition: prefs.getString(_kLogoPos) ?? 'top_right',
      logoScale: prefs.getDouble(_kLogoScale) ?? 0.16,
      logoX: prefs.getDouble(_kLogoX) ?? 0.78,
      logoY: prefs.getDouble(_kLogoY) ?? 0.04,
    );
  }

  Future<void> save(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _kGeminiKeys,
      settings.geminiApiKeys.map((e) => e.trim()).where((e) => e.isNotEmpty).toList(),
    );
    await prefs.setStringList(
      _kGroqKeys,
      settings.groqApiKeys.map((e) => e.trim()).where((e) => e.isNotEmpty).toList(),
    );
    await prefs.setString(_kAntiCopyright, settings.antiCopyrightStyle);
    await prefs.setString(_kVocalMode, settings.vocalRemovalMode);
    await prefs.setBool(_kAutoGender, settings.autoGenderVoice);
    await prefs.setBool(_kMuxSubs, settings.muxSubtitles);
    await prefs.setDouble(_kVoiceSpeed, settings.voiceSpeed);
    await prefs.setDouble(_kBgmVolume, settings.bgmVolume);
    await prefs.setBool(_kFast720p, settings.fast720pRender);
    await prefs.setBool(_kSyncVoice, settings.enableSyncVoice);
    await prefs.setBool(_kEnableBlur, settings.enableBlurMask);
    await prefs.setDouble(_kBlurY, settings.blurMaskY);
    await prefs.setDouble(_kBlurH, settings.blurMaskHeight);
    if (settings.logoPath != null && settings.logoPath!.isNotEmpty) {
      await prefs.setString(_kLogoPath, settings.logoPath!);
    } else {
      await prefs.remove(_kLogoPath);
    }
    await prefs.setString(_kLogoPos, settings.logoPosition);
    await prefs.setDouble(_kLogoScale, settings.logoScale);
    await prefs.setDouble(_kLogoX, settings.logoX);
    await prefs.setDouble(_kLogoY, settings.logoY);
  }

  /// Symmetric XOR-SHA256 encryption keyed by device HWID + master secret.
  static String encryptPayload(String plainJson, String hwid) {
    final plainBytes = utf8.encode(plainJson);
    final keySeed = utf8.encode('$hwid::${AppConfig.licenseMasterKey}');
    final out = List<int>.filled(plainBytes.length, 0);
    List<int> block = sha256.convert(keySeed).bytes;
    for (int i = 0; i < plainBytes.length; i++) {
      if (i > 0 && i % 32 == 0) {
        block = sha256.convert([...block, ...keySeed]).bytes;
      }
      out[i] = plainBytes[i] ^ block[i % 32];
    }
    return base64Encode(out);
  }

  static String decryptPayload(String b64, String hwid) {
    final cipherBytes = base64Decode(b64);
    final keySeed = utf8.encode('$hwid::${AppConfig.licenseMasterKey}');
    final out = List<int>.filled(cipherBytes.length, 0);
    List<int> block = sha256.convert(keySeed).bytes;
    for (int i = 0; i < cipherBytes.length; i++) {
      if (i > 0 && i % 32 == 0) {
        block = sha256.convert([...block, ...keySeed]).bytes;
      }
      out[i] = cipherBytes[i] ^ block[i % 32];
    }
    return utf8.decode(out);
  }

  Future<List<Map<String, dynamic>>> _queryNeon(String sql) async {
    final resp = await http
        .post(
          Uri.parse(AppConfig.neonHttpEndpoint),
          headers: {
            'Neon-Connection-String': AppConfig.neonConnectionString,
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'query': sql}),
        )
        .timeout(const Duration(seconds: 10));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('Neon HTTP ${resp.statusCode}');
    }
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    return (decoded['rows'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
  }

  String _esc(String s) => "'${s.replaceAll("'", "''")}'";

  Future<bool> backupKeysToNeon(String hwid, AppSettings settings, {String? licenseKey}) async {
    try {
      await _queryNeon('''
        CREATE TABLE IF NOT EXISTS device_configs (
          hwid VARCHAR(64) PRIMARY KEY,
          payload TEXT NOT NULL,
          updated_at BIGINT NOT NULL
        );
      ''');
      final Map<String, dynamic> data = {
        'gemini': settings.geminiApiKeys,
        'groq': settings.groqApiKeys,
        'shield': settings.antiCopyrightStyle,
        'vocal': settings.vocalRemovalMode,
        'autoGender': settings.autoGenderVoice,
        'muxSubs': settings.muxSubtitles,
        'voiceSpeed': settings.voiceSpeed,
        'bgmVolume': settings.bgmVolume,
        'syncVoice': settings.enableSyncVoice,
      };
      if (licenseKey != null && licenseKey.isNotEmpty) {
        data['licenseKey'] = licenseKey;
      }
      final jsonStr = jsonEncode(data);
      final enc = encryptPayload(jsonStr, hwid);
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await _queryNeon(
        'INSERT INTO device_configs (hwid, payload, updated_at) '
        'VALUES (${_esc(hwid)}, ${_esc(enc)}, $now) '
        'ON CONFLICT (hwid) DO UPDATE SET payload = EXCLUDED.payload, updated_at = EXCLUDED.updated_at;',
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<({AppSettings settings, String? licenseKey})?> restoreAllFromNeon(String hwid) async {
    try {
      final rows = await _queryNeon(
        'SELECT payload FROM device_configs WHERE hwid = ${_esc(hwid)} LIMIT 1;',
      );
      if (rows.isEmpty) return null;
      final enc = rows.first['payload'] as String?;
      if (enc == null || enc.isEmpty) return null;
      final decoded = jsonDecode(decryptPayload(enc, hwid)) as Map<String, dynamic>;
      final restored = AppSettings(
        geminiApiKeys: (decoded['gemini'] as List<dynamic>? ?? const []).map((e) => e.toString()).toList(),
        groqApiKeys: (decoded['groq'] as List<dynamic>? ?? const []).map((e) => e.toString()).toList(),
        antiCopyrightStyle: decoded['shield'] as String? ?? 'ultra_shield_pro',
        vocalRemovalMode: decoded['vocal'] as String? ?? 'mute_original',
        autoGenderVoice: decoded['autoGender'] as bool? ?? false,
        muxSubtitles: decoded['muxSubs'] as bool? ?? false,
        voiceSpeed: (decoded['voiceSpeed'] as num?)?.toDouble() ?? 1.0,
        bgmVolume: (decoded['bgmVolume'] as num?)?.toDouble() ?? 0.35,
        enableSyncVoice: decoded['syncVoice'] as bool? ?? false,
      );
      await save(restored);
      final licKey = decoded['licenseKey'] as String?;
      return (settings: restored, licenseKey: licKey);
    } catch (_) {
      return null;
    }
  }

  Future<AppSettings?> restoreKeysFromNeon(String hwid) async {
    final res = await restoreAllFromNeon(hwid);
    return res?.settings;
  }
}
