class AppConfig {
  // Default Gemini & Groq keys (user can override/add multiple in Settings)
  static const String defaultGeminiApiKey = '';
  static const String defaultGroqApiKey = '';

  /// Live API WebSocket models supporting TEXT modality (Unlimited RPM/RPD) tried first.
  static const List<String> geminiLiveModels = [
    'gemini-live-2.5-flash-preview',
    'gemini-2.0-flash-live-001',
  ];

  /// Unified High-Speed Single-Voice Gemini & Gemma Pool:
  /// Puts fastest, highest-quota free models first (`2.5-flash-lite` -> `2.0-flash-lite`
  /// -> `2.5-flash` -> `2.0-flash` -> `Gemma` -> `1.5`/`Pro`), rotating instantly on 429
  /// with zero heavy Audio+Vision payload overhead.
  static const List<String> geminiModels = [
    'gemini-2.5-flash-lite',
    'gemini-2.0-flash-lite',
    'gemini-flash-lite-latest',
    'gemini-2.5-flash',
    'gemini-2.0-flash',
    'gemma-3-27b-it',
    'gemma-3-12b-it',
    'gemini-flash-latest',
    'gemini-1.5-flash-8b',
    'gemini-1.5-flash',
    'gemini-2.5-pro',
    'gemini-1.5-pro',
    'gemini-pro-latest',
  ];

  /// High-quota pool for text-only translation & fast Khmer TTS rephrase.
  static const List<String> geminiHighQuotaModels = geminiModels;

  /// Smart multimodal pool for Audio+Vision speaker/gender attribution (`isMultimodal: true`).
  static const List<String> geminiMultimodalModels = [
    'gemini-2.5-flash',
    'gemini-2.0-flash',
    'gemini-flash-latest',
    'gemini-2.5-pro',
    'gemini-2.5-flash-lite',
    'gemini-2.0-flash-lite',
    'gemini-flash-lite-latest',
    'gemini-1.5-flash',
    'gemini-1.5-pro',
    'gemini-pro-latest',
  ];

  // Licensing (Settings encryption key kept stable for device_configs cloud backup)
  static const String licenseMasterKey =
      'AIVIDEO_SECURE_MASTER_SECRET_KEY_v2026_CAMBODIA_KH_ENCRYPT_998877665544332211';
  static const String licenseSaltPrefix = 'SECURE_HMAC_SALT_2026_v2_';

  // Isolated Phone-Only Licensing (synced with KeyGenerator PHN-... & phone_licenses)
  static const String phoneLicensePrefix = 'PHN';
  static const String phoneLicenseMasterKey =
      'AIVIDEO_PHONE_MOBILE_SECRET_KEY_v2026_CAMBODIA_KH_776655443322119988';
  static const String phoneLicenseSaltPrefix = 'SECURE_PHONE_HMAC_SALT_2026_v1_';
  static const String phoneNeonLicenseTable = 'phone_licenses';

  static const String neonHttpEndpoint =
      'https://ep-steep-union-b50uvcdx.c-7.us-east-2.aws.neon.tech/sql';
  static const String neonConnectionString =
      'postgresql://neondb_owner:npg_DbE7g6aRztWM@ep-steep-union-b50uvcdx-pooler.c-7.us-east-2.aws.neon.tech/neondb?sslmode=require';
}
