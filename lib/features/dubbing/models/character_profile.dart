/// Canonical speaker gender for character-aware dubbing.
enum CharacterGender {
  male,
  female,
  narrator,
  unknown;

  static CharacterGender fromWire(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'male':
      case 'm':
        return CharacterGender.male;
      case 'female':
      case 'f':
        return CharacterGender.female;
      case 'narrator':
      case 'n':
        return CharacterGender.narrator;
      default:
        return CharacterGender.unknown;
    }
  }

  String get wireValue => name;

  String get khmerLabel {
    switch (this) {
      case CharacterGender.male:
        return 'ប្រុស';
      case CharacterGender.female:
        return 'ស្រី';
      case CharacterGender.narrator:
        return 'អ្នកប្រាប់រឿង';
      case CharacterGender.unknown:
        return 'មិនទាន់កំណត់';
    }
  }
}

/// Built-in Khmer TTS voice profile defaults mapped by gender.
class KhmerVoicePresets {
  static const String piseth = 'km-KH-PisethNeural';
  static const String sreymom = 'km-KH-SreymomNeural';
  static const String narrator = piseth;

  static String defaultVoiceForGender(CharacterGender gender) {
    switch (gender) {
      case CharacterGender.male:
        return piseth;
      case CharacterGender.female:
        return sreymom;
      case CharacterGender.narrator:
        return narrator;
      case CharacterGender.unknown:
        return sreymom;
    }
  }

  /// Returns true if [voiceProfileId] is compatible with [gender] when using built-in presets.
  /// Custom cloned voice IDs (non-preset) are always allowed.
  static bool isCompatible(CharacterGender gender, String voiceProfileId) {
    final isBuiltIn = voiceProfileId == piseth || voiceProfileId == sreymom;
    if (!isBuiltIn) return voiceProfileId.trim().isNotEmpty;
    switch (gender) {
      case CharacterGender.male:
        return voiceProfileId == piseth;
      case CharacterGender.female:
        return voiceProfileId == sreymom;
      case CharacterGender.narrator:
      case CharacterGender.unknown:
        return true;
    }
  }
}

/// Persistent identity of a character across scenes/chunks in a video/drama.
class CharacterProfile {
  final String id; // e.g., "C1", "C2", "NARRATOR"
  final String name;
  final CharacterGender gender;
  final String role; // e.g., "lead", "heroine", "side", "narrator"
  final String voiceId; // Default: male -> km-KH-PisethNeural, female -> km-KH-SreymomNeural
  final bool locked;

  const CharacterProfile({
    required this.id,
    required this.name,
    required this.gender,
    this.role = 'side',
    String? voiceId,
    String? voiceProfileId,
    this.locked = false,
  }) : voiceId = voiceId ??
            voiceProfileId ??
            (gender == CharacterGender.female
                ? KhmerVoicePresets.sreymom
                : KhmerVoicePresets.piseth);

  /// Alias for callers using `voiceProfileId`.
  String get voiceProfileId => voiceId;

  CharacterProfile copyWith({
    String? id,
    String? name,
    CharacterGender? gender,
    String? role,
    String? voiceId,
    String? voiceProfileId,
    bool? locked,
  }) {
    final nextGender = gender ?? this.gender;
    final requestedVoice = voiceId ?? voiceProfileId;
    final nextVoice = requestedVoice ??
        (gender != null && gender != this.gender
            ? KhmerVoicePresets.defaultVoiceForGender(nextGender)
            : this.voiceId);
    return CharacterProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      gender: nextGender,
      role: role ?? this.role,
      voiceId: nextVoice,
      locked: locked ?? this.locked,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'gender': gender.wireValue,
        'role': role,
        'voiceId': voiceId,
        'locked': locked,
      };

  factory CharacterProfile.fromJson(Map<String, dynamic> json) {
    final gender = CharacterGender.fromWire(json['gender'] as String?);
    final rawVoice = ((json['voiceId'] ?? json['voiceProfileId']) as String?)?.trim() ?? '';
    return CharacterProfile(
      id: (json['id'] as String? ?? 'C_UNKNOWN').trim(),
      name: (json['name'] as String? ?? 'Unknown Speaker').trim(),
      gender: gender,
      role: (json['role'] as String? ?? 'side').trim(),
      voiceId: rawVoice.isNotEmpty
          ? rawVoice
          : KhmerVoicePresets.defaultVoiceForGender(gender),
      locked: json['locked'] as bool? ?? false,
    );
  }
}
