import 'character_profile.dart';

/// Maintains canonical [CharacterProfile] identities across scenes and chunks.
/// Guarantees that any character marked [CharacterProfile.locked] is never
/// overwritten by subsequent AI scene predictions.
class CharacterRegistry {
  static const String narratorId = 'NARRATOR';

  final Map<String, CharacterProfile> _profiles;

  CharacterRegistry({Map<String, CharacterProfile>? initialProfiles})
      : _profiles = Map<String, CharacterProfile>.from(initialProfiles ?? const {});

  /// Unmodifiable snapshot of all registered characters.
  Map<String, CharacterProfile> get profiles => Map.unmodifiable(_profiles);

  CharacterProfile? getById(String id) => _profiles[id];

  bool contains(String id) => _profiles.containsKey(id);

  /// Ensures a default narrator profile exists for low-confidence/unattributed fallback.
  CharacterProfile ensureNarrator() {
    return _profiles.putIfAbsent(
      narratorId,
      () => const CharacterProfile(
        id: narratorId,
        name: 'អ្នកប្រាប់រឿង (Narrator)',
        gender: CharacterGender.narrator,
        role: 'narrator',
        voiceProfileId: KhmerVoicePresets.narrator,
        locked: false,
      ),
    );
  }

  /// Inserts or updates [incoming] across scenes.
  /// If an existing profile with [incoming.id] has `locked == true`, it is
  /// strictly preserved and NOT overwritten.
  CharacterProfile mergeProfile(CharacterProfile incoming) {
    final existing = _profiles[incoming.id];
    if (existing != null && existing.locked) {
      return existing;
    }

    // Preserve user-customized voiceProfileId if incoming didn't specify a non-default one
    // and gender remained unchanged.
    final resolvedVoice = existing != null &&
            existing.gender == incoming.gender &&
            existing.voiceProfileId.isNotEmpty
        ? existing.voiceProfileId
        : (incoming.voiceProfileId.isNotEmpty
            ? incoming.voiceProfileId
            : KhmerVoicePresets.defaultVoiceForGender(incoming.gender));

    final merged = incoming.copyWith(voiceProfileId: resolvedVoice);
    _profiles[merged.id] = merged;
    return merged;
  }

  /// Batch-merges [incomingList] while honoring all locked profiles.
  void mergeAll(Iterable<CharacterProfile> incomingList) {
    for (final profile in incomingList) {
      mergeProfile(profile);
    }
  }

  /// Force-updates a character from explicit user action (e.g., UI override or lock toggle).
  void putUserOverride(CharacterProfile profile) {
    _profiles[profile.id] = profile;
  }

  /// Locks or unlocks a character across the entire story.
  CharacterProfile? setLocked(String characterId, bool locked) {
    final existing = _profiles[characterId];
    if (existing == null) return null;
    final updated = existing.copyWith(locked: locked);
    _profiles[characterId] = updated;
    return updated;
  }

  /// Locks all currently known characters to prevent any further scene drift.
  void lockAll() {
    for (final key in _profiles.keys.toList()) {
      final p = _profiles[key]!;
      if (!p.locked) {
        _profiles[key] = p.copyWith(locked: true);
      }
    }
  }

  List<Map<String, dynamic>> toJsonList() =>
      _profiles.values.map((p) => p.toJson()).toList(growable: false);

  factory CharacterRegistry.fromJsonList(List<dynamic> jsonList) {
    final map = <String, CharacterProfile>{};
    for (final item in jsonList) {
      if (item is Map<String, dynamic>) {
        final profile = CharacterProfile.fromJson(item);
        map[profile.id] = profile;
      }
    }
    return CharacterRegistry(initialProfiles: map);
  }
}
