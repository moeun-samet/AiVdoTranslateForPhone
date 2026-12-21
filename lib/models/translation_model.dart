import '../services/voice_mapper.dart';

enum TranslationStepStatus { pending, processing, completed, failed }

class Language {
  final String code;
  final String name;
  final String nativeName;

  const Language({
    required this.code,
    required this.name,
    required this.nativeName,
  });

  static const List<Language> supportedLanguages = [
    Language(code: 'auto', name: 'Auto Detect', nativeName: 'Auto Detect'),
    Language(code: 'km', name: 'Khmer', nativeName: 'ភាសាខ្មែរ'),
    Language(code: 'en', name: 'English', nativeName: 'English'),
    Language(code: 'zh', name: 'Chinese', nativeName: '中文'),
    Language(code: 'ja', name: 'Japanese', nativeName: '日本語'),
    Language(code: 'ko', name: 'Korean', nativeName: '한국어'),
    Language(code: 'th', name: 'Thai', nativeName: 'ไทย'),
    Language(code: 'vi', name: 'Vietnamese', nativeName: 'Tiếng Việt'),
    Language(code: 'fr', name: 'French', nativeName: 'Français'),
    Language(code: 'es', name: 'Spanish', nativeName: 'Español'),
  ];
}

class TtsVoice {
  final String id;
  final String name;
  final String gender;
  final String locale;

  const TtsVoice({
    required this.id,
    required this.name,
    required this.gender,
    required this.locale,
  });

  static const TtsVoice sreymom = TtsVoice(
    id: 'km-KH-SreymomNeural',
    name: 'ស្រីមុំ (Sreymom)',
    gender: 'Female',
    locale: 'km-KH',
  );

  static const TtsVoice piseth = TtsVoice(
    id: 'km-KH-PisethNeural',
    name: 'ពិសិដ្ឋ (Piseth)',
    gender: 'Male',
    locale: 'km-KH',
  );

  static const TtsVoice ava = TtsVoice(
    id: 'en-US-AvaNeural',
    name: 'Ava (US)',
    gender: 'Female',
    locale: 'en-US',
  );

  static const TtsVoice andrew = TtsVoice(
    id: 'en-US-AndrewNeural',
    name: 'Andrew (US)',
    gender: 'Male',
    locale: 'en-US',
  );

  static const TtsVoice xiaoxiao = TtsVoice(
    id: 'zh-CN-XiaoxiaoNeural',
    name: 'Xiaoxiao (CN)',
    gender: 'Female',
    locale: 'zh-CN',
  );

  static const TtsVoice yunxi = TtsVoice(
    id: 'zh-CN-YunxiNeural',
    name: 'Yunxi (CN)',
    gender: 'Male',
    locale: 'zh-CN',
  );

  static const TtsVoice premwadee = TtsVoice(
    id: 'th-TH-PremwadeeNeural',
    name: 'Premwadee (TH)',
    gender: 'Female',
    locale: 'th-TH',
  );

  static const TtsVoice niwat = TtsVoice(
    id: 'th-TH-NiwatNeural',
    name: 'Niwat (TH)',
    gender: 'Male',
    locale: 'th-TH',
  );

  static const List<TtsVoice> defaultKhmerVoices = [sreymom, piseth];
  static const List<TtsVoice> defaultEnglishVoices = [ava, andrew];
  static const List<TtsVoice> allVoices = [
    sreymom,
    piseth,
    ava,
    andrew,
    xiaoxiao,
    yunxi,
    premwadee,
    niwat,
  ];

  static TtsVoice forGenderAndLanguage(String langCode, String gender, TtsVoice fallback) {
    return VoiceMapper.resolveVoice(
      langCode: langCode,
      genderOrSpeaker: gender,
      fallback: fallback,
    );
  }
}

class TimedSegment {
  /// Normalizes 'M'/'m'/'Male'/'male' -> 'M', everything else -> 'F'.
  static String normalizeGender(String? raw) {
    return VoiceMapper.tryNormalizeSpeaker(raw) == 'male' ? 'M' : 'F';
  }

  /// Normalizes 'M'/'m'/'Male'/'male' -> 'male', everything else -> 'female'.
  static String normalizeSpeaker(String? raw) {
    return VoiceMapper.tryNormalizeSpeaker(raw) ?? 'female';
  }

  String get speaker => normalizeSpeaker(gender);
  final int index;
  final double start;
  final double end;
  final String text;
  final String translatedText;
  final String gender; // 'M' or 'F'
  final String? speakerId;
  final String? audioPath;

  const TimedSegment({
    required this.index,
    required this.start,
    required this.end,
    required this.text,
    required this.translatedText,
    this.gender = 'F',
    this.speakerId,
    this.audioPath,
  });

  double get duration => (end - start).clamp(0.1, 3600.0);

  TimedSegment copyWith({
    int? index,
    double? start,
    double? end,
    String? text,
    String? translatedText,
    String? gender,
    String? speakerId,
    String? audioPath,
  }) {
    return TimedSegment(
      index: index ?? this.index,
      start: start ?? this.start,
      end: end ?? this.end,
      text: text ?? this.text,
      translatedText: translatedText ?? this.translatedText,
      gender: gender ?? this.gender,
      speakerId: speakerId ?? this.speakerId,
      audioPath: audioPath ?? this.audioPath,
    );
  }

  String toSrtBlock(int number) {
    return '$number\n${_formatSrtTime(start)} --> ${_formatSrtTime(end)}\n$translatedText\n';
  }

  static String _formatSrtTime(double seconds) {
    final msTotal = (seconds * 1000).round().clamp(0, 359999999);
    final h = msTotal ~/ 3600000;
    final m = (msTotal % 3600000) ~/ 60000;
    final s = (msTotal % 60000) ~/ 1000;
    final ms = msTotal % 1000;
    return '${h.toString().padLeft(2, '0')}:'
        '${m.toString().padLeft(2, '0')}:'
        '${s.toString().padLeft(2, '0')},'
        '${ms.toString().padLeft(3, '0')}';
  }
}

class ProcessingStep {
  final String id;
  final String title;
  final String description;
  final TranslationStepStatus status;
  final double progress;

  const ProcessingStep({
    required this.id,
    required this.title,
    required this.description,
    this.status = TranslationStepStatus.pending,
    this.progress = 0.0,
  });

  ProcessingStep copyWith({
    TranslationStepStatus? status,
    double? progress,
    String? description,
  }) {
    return ProcessingStep(
      id: id,
      title: title,
      description: description ?? this.description,
      status: status ?? this.status,
      progress: progress ?? this.progress,
    );
  }
}

class VideoFileDetails {
  final String path;
  final String name;
  final int sizeInBytes;
  final Duration? duration;
  final int? width;
  final int? height;

  const VideoFileDetails({
    required this.path,
    required this.name,
    required this.sizeInBytes,
    this.duration,
    this.width,
    this.height,
  });

  VideoFileDetails copyWith({
    Duration? duration,
    int? width,
    int? height,
  }) {
    return VideoFileDetails(
      path: path,
      name: name,
      sizeInBytes: sizeInBytes,
      duration: duration ?? this.duration,
      width: width ?? this.width,
      height: height ?? this.height,
    );
  }

  String get formattedSize {
    if (sizeInBytes < 1024 * 1024) {
      return '${(sizeInBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(sizeInBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  String get formattedDuration {
    if (duration == null) return '--:--';
    final totalSec = duration!.inSeconds;
    final m = totalSec ~/ 60;
    final s = totalSec % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
}
