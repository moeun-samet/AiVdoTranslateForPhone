import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/dubbing_failure.dart';

/// Abstraction for resolving API keys from secure storage, settings, or OS environment.
/// Never hardcode keys in source code.
abstract class ApiKeyProvider {
  Future<String> getGroqApiKey();
  Future<String> getGeminiApiKey();
}

/// Resolves Groq and Gemini API keys from:
/// 1) Injected settings callbacks / SharedPreferences (`settings_groq_keys`, `settings_gemini_keys`)
/// 2) Process environment variables (`GROQ_API_KEY`, `GEMINI_API_KEY`) on Windows/Linux/macOS
class EnvAndSettingsApiKeyProvider implements ApiKeyProvider {
  final Future<String?> Function()? readSettingsGroqKey;
  final Future<String?> Function()? readSettingsGeminiKey;

  const EnvAndSettingsApiKeyProvider({
    this.readSettingsGroqKey,
    this.readSettingsGeminiKey,
  });

  @override
  Future<String> getGroqApiKey() async {
    final fromCallback = (await readSettingsGroqKey?.call())?.trim() ?? '';
    if (fromCallback.isNotEmpty) return fromCallback;

    final prefs = await SharedPreferences.getInstance();
    final storedList = prefs.getStringList('settings_groq_keys') ?? const [];
    for (final k in storedList) {
      if (k.trim().isNotEmpty) return k.trim();
    }
    final single = (prefs.getString('settings_groq_key') ?? '').trim();
    if (single.isNotEmpty) return single;

    final fromEnv = (Platform.environment['GROQ_API_KEY'] ?? '').trim();
    if (fromEnv.isNotEmpty) return fromEnv;

    throw const MissingApiKeyFailure('Groq');
  }

  @override
  Future<String> getGeminiApiKey() async {
    final fromCallback = (await readSettingsGeminiKey?.call())?.trim() ?? '';
    if (fromCallback.isNotEmpty) return fromCallback;

    final prefs = await SharedPreferences.getInstance();
    final storedList = prefs.getStringList('settings_gemini_keys') ?? const [];
    for (final k in storedList) {
      if (k.trim().isNotEmpty) return k.trim();
    }
    final single = (prefs.getString('settings_gemini_key') ?? '').trim();
    if (single.isNotEmpty) return single;

    final fromEnv = (Platform.environment['GEMINI_API_KEY'] ?? '').trim();
    if (fromEnv.isNotEmpty) return fromEnv;

    throw const MissingApiKeyFailure('Gemini');
  }
}
