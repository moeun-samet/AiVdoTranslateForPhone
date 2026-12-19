import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../features/dubbing/dubbing.dart';
import '../models/translation_model.dart';
import '../services/export_service.dart';
import '../services/ffmpeg_service.dart';
import '../services/gemini_service.dart';
import '../services/groq_service.dart';
import '../services/licensing_service.dart';
import '../services/local_whisper_service.dart';
import '../services/settings_service.dart';
import '../services/tts_service.dart';
import '../services/voice_pitch_detector.dart';

enum AppStateStatus { idle, processing, completed, error }

class ExportedVideoItem {
  final String filePath;
  final String displayLocation;
  final String fileName;
  final int sizeBytes;
  final int createdAtMs;

  const ExportedVideoItem({
    required this.filePath,
    required this.displayLocation,
    required this.fileName,
    required this.sizeBytes,
    required this.createdAtMs,
  });

  String get formattedSize {
    if (sizeBytes < 1024 * 1024) return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Map<String, dynamic> toJson() => {
        'filePath': filePath,
        'displayLocation': displayLocation,
        'fileName': fileName,
        'sizeBytes': sizeBytes,
        'createdAtMs': createdAtMs,
      };

  factory ExportedVideoItem.fromJson(Map<String, dynamic> m) => ExportedVideoItem(
        filePath: m['filePath'] as String,
        displayLocation: (m['displayLocation'] as String?) ?? (m['filePath'] as String),
        fileName: m['fileName'] as String,
        sizeBytes: (m['sizeBytes'] as num?)?.toInt() ?? 0,
        createdAtMs: (m['createdAtMs'] as num?)?.toInt() ?? 0,
      );
}

class TranslationProvider extends ChangeNotifier {
  final FfmpegService _ffmpegService = FfmpegService();
  final GroqService _groqService = GroqService();
  final GeminiService _geminiService = GeminiService();
  final TtsService _ttsService = TtsService();
  final ExportService _exportService = ExportService();
  final SettingsService _settingsService = SettingsService();
  final LicensingService _licensingService = LicensingService();
  final LocalWhisperService _localWhisperService = LocalWhisperService();

  AppSettings _settings = const AppSettings();
  LicenseStatus _licenseStatus = const LicenseStatus(isValid: false, message: 'Checking...');
  String _deviceId = 'DEV-LOADING';
  bool _initialized = false;

  VideoFileDetails? _selectedVideo;
  VideoProbeInfo? _probeInfo;
  Language _sourceLanguage = Language.supportedLanguages[0]; // Auto Detect
  Language _targetLanguage = Language.supportedLanguages[1]; // Khmer
  TtsVoice _selectedVoice = TtsVoice.sreymom;

  bool _generateSubtitles = false;
  bool _generateVoiceover = true;
  List<ExportedVideoItem> _myVideos = [];

  AppStateStatus _status = AppStateStatus.idle;
  String? _errorMessage;
  String _statusMessage = '';
  double _overallProgress = 0.0;
  double _exportProgress = 0.0;
  bool _cancelled = false;
  DateTime _lastProgressNotify = DateTime.fromMillisecondsSinceEpoch(0);

  void _notifyProgressThrottled() {
    final now = DateTime.now();
    if (now.difference(_lastProgressNotify).inMilliseconds >= 250) {
      _lastProgressNotify = now;
      notifyListeners();
    }
  }
  bool _isExporting = false;

  GeminiTranslationResult? _result;
  TtsSynthesisResult? _voiceResult;
  String? _dubbedAudioPath;
  String? _previewVideoPath;
  ExportResult? _lastExportResult;
  List<ProcessingStep> _steps = [];
  String? _importedSrtName;
  List<TimedSegment>? _importedSrtSegments;
  String? _importedAudioPath;
  String? _importedAudioName;
  bool _isDarkMode = true;
  String _uiLang = 'en'; // 'en' or 'km'

  // Getters
  bool get isDarkMode => _isDarkMode;
  String get uiLang => _uiLang;
  bool get isKhmerUi => _uiLang == 'km';
  String tr(String en, String km) => _uiLang == 'km' ? km : en;
  AppSettings get settings => _settings;
  LicenseStatus get licenseStatus => _licenseStatus;
  String get deviceId => _deviceId;
  bool get initialized => _initialized;
  VideoFileDetails? get selectedVideo => _selectedVideo;
  VideoProbeInfo? get probeInfo => _probeInfo;
  Language get sourceLanguage => _sourceLanguage;
  Language get targetLanguage => _targetLanguage;
  TtsVoice get selectedVoice => _selectedVoice;
  bool get generateSubtitles => _generateSubtitles;
  bool get generateVoiceover => _generateVoiceover;
  AppStateStatus get status => _status;
  String? get errorMessage => _errorMessage;
  String get statusMessage => _statusMessage;
  double get overallProgress => _overallProgress;
  double get exportProgress => _exportProgress;
  List<ProcessingStep> get steps => List.unmodifiable(_steps);
  bool get isProcessing => _status == AppStateStatus.processing;
  bool get isExporting => _isExporting;
  GeminiTranslationResult? get result => _result;
  TtsSynthesisResult? get voiceResult => _voiceResult;
  String? get dubbedAudioPath => _dubbedAudioPath;
  String? get previewVideoPath => _previewVideoPath;
  ExportResult? get lastExportResult => _lastExportResult;
  List<ExportedVideoItem> get myVideos => List.unmodifiable(_myVideos);
  String? get importedSrtName => _importedSrtName;
  String? get importedAudioName => _importedAudioName;

  TranslationProvider() {
    _resetSteps();
    init();
  }

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _isDarkMode = prefs.getBool('ui_dark_mode') ?? true;
    _uiLang = prefs.getString('ui_lang') ?? 'en';
    _settings = await _settingsService.load();
    final hwid = await _licensingService.getMachineHwid();
    _deviceId = await _licensingService.getFormattedDeviceId();
    _licenseStatus = await _licensingService.checkLicenseStatus();

    // Unlock UI immediately when local license is valid (<100ms startup);
    // load MyVideos & cloud backup asynchronously in background so low-RAM phones never hang on splash.
    if (_licenseStatus.isValid) {
      _initialized = true;
      notifyListeners();
      unawaited(loadMyVideos());
      if (_settings.geminiApiKeys.isEmpty && _settings.groqApiKeys.isEmpty) {
        unawaited(_settingsService.restoreAllFromNeon(hwid).then((cloudBackup) {
          if (cloudBackup != null &&
              _settings.geminiApiKeys.isEmpty &&
              _settings.groqApiKeys.isEmpty) {
            _settings = cloudBackup.settings;
            notifyListeners();
          }
        }).catchError((_) {}));
      }
      return;
    }

    await loadMyVideos();

    // Auto-restore License & API Keys from Neon device backup BEFORE unlocking UI
    if (!_licenseStatus.isValid || (_settings.geminiApiKeys.isEmpty && _settings.groqApiKeys.isEmpty)) {
      try {
        final cloudBackup = await _settingsService.restoreAllFromNeon(hwid).timeout(const Duration(seconds: 4));
        if (_settings.geminiApiKeys.isEmpty && _settings.groqApiKeys.isEmpty && cloudBackup != null) {
          _settings = cloudBackup.settings;
        }
        if (!_licenseStatus.isValid) {
          final restoredLic = await _licensingService.restoreLicenseFromNeon().timeout(const Duration(seconds: 4));
          if (restoredLic != null && restoredLic.isValid) {
            _licenseStatus = restoredLic;
          } else if (cloudBackup?.licenseKey != null && cloudBackup!.licenseKey!.isNotEmpty) {
            final reactivated = await _licensingService.verifyAndBindKey(cloudBackup.licenseKey!).timeout(const Duration(seconds: 4));
            if (reactivated.isValid) {
              _licenseStatus = reactivated;
            }
          }
        }
      } catch (_) {}
    }

    _initialized = true;
    notifyListeners();
  }

  Future<void> toggleThemeMode() async {
    _isDarkMode = !_isDarkMode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('ui_dark_mode', _isDarkMode);
  }

  Future<void> toggleUiLang() async {
    _uiLang = _uiLang == 'en' ? 'km' : 'en';
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('ui_lang', _uiLang);
  }

  Future<void> updateSettings(AppSettings updated) async {
    _settings = updated;
    await _settingsService.save(updated);
    notifyListeners();
    final hwid = await _licensingService.getMachineHwid();
    unawaited(_settingsService.backupKeysToNeon(hwid, updated, licenseKey: _licenseStatus.key));
  }

  Future<bool> backupAndRestoreNow() async {
    final hwid = await _licensingService.getMachineHwid();
    bool anyOk = false;

    if (!_licenseStatus.isValid) {
      final restoredLic = await _licensingService.restoreLicenseFromNeon();
      if (restoredLic != null && restoredLic.isValid) {
        _licenseStatus = restoredLic;
        anyOk = true;
      }
    }

    if (_settings.geminiApiKeys.isEmpty && _settings.groqApiKeys.isEmpty) {
      final cloudBackup = await _settingsService.restoreAllFromNeon(hwid);
      if (cloudBackup != null) {
        _settings = cloudBackup.settings;
        anyOk = true;
        if (!_licenseStatus.isValid && cloudBackup.licenseKey != null && cloudBackup.licenseKey!.isNotEmpty) {
          final reactivated = await _licensingService.verifyAndBindKey(cloudBackup.licenseKey!);
          if (reactivated.isValid) {
            _licenseStatus = reactivated;
          }
        }
      }
    } else {
      final backedUp = await _settingsService.backupKeysToNeon(
        hwid,
        _settings,
        licenseKey: _licenseStatus.key,
      );
      if (backedUp) anyOk = true;
    }

    notifyListeners();
    return anyOk;
  }

  Future<LicenseStatus> activateLicenseKey(String key) async {
    final res = await _licensingService.verifyAndBindKey(key);
    _licenseStatus = await _licensingService.checkLicenseStatus();
    notifyListeners();
    if (_licenseStatus.isValid) {
      final hwid = await _licensingService.getMachineHwid();
      unawaited(_settingsService.backupKeysToNeon(hwid, _settings, licenseKey: _licenseStatus.key));
    }
    return res;
  }

  Future<void> clearLicense() async {
    await _licensingService.clearLicense();
    _licenseStatus = await _licensingService.checkLicenseStatus();
    notifyListeners();
  }

  Future<void> selectVideo(VideoFileDetails video) async {
    _cancelled = true;
    _selectedVideo = video;
    _probeInfo = null;
    _status = AppStateStatus.idle;
    _errorMessage = null;
    _statusMessage = '';
    _overallProgress = 0.0;
    _result = null;
    _voiceResult = null;
    _dubbedAudioPath = null;
    _previewVideoPath = null;
    _lastExportResult = null;
    _importedSrtName = null;
    _importedSrtSegments = null;
    _importedAudioName = null;
    _importedAudioPath = null;
    _resetSteps();
    notifyListeners();

    try {
      final probe = await _ffmpegService.probeVideo(video.path);
      _probeInfo = probe;
      _selectedVideo = video.copyWith(
        duration: Duration(milliseconds: (probe.durationSec * 1000).round()),
        width: probe.width,
        height: probe.height,
      );
      notifyListeners();
    } catch (_) {}
  }

  void clearVideo() {
    _cancelled = true;
    _selectedVideo = null;
    _probeInfo = null;
    _status = AppStateStatus.idle;
    _errorMessage = null;
    _statusMessage = '';
    _overallProgress = 0.0;
    _result = null;
    _voiceResult = null;
    _dubbedAudioPath = null;
    _previewVideoPath = null;
    _lastExportResult = null;
    _importedSrtName = null;
    _importedSrtSegments = null;
    _importedAudioName = null;
    _importedAudioPath = null;
    _resetSteps();
    notifyListeners();
  }

  void setSourceLanguage(Language lang) {
    _sourceLanguage = lang;
    notifyListeners();
  }

  void setTargetLanguage(Language lang) {
    _targetLanguage = lang;
    if (lang.code == 'km') {
      _selectedVoice = TtsVoice.sreymom;
    } else if (lang.code == 'zh') {
      _selectedVoice = TtsVoice.xiaoxiao;
    } else if (lang.code == 'th') {
      _selectedVoice = TtsVoice.premwadee;
    } else {
      _selectedVoice = TtsVoice.ava;
    }
    notifyListeners();
  }

  void setVoice(TtsVoice voice) {
    _selectedVoice = voice;
    notifyListeners();
  }

  void swapLanguages() {
    if (_sourceLanguage.code == 'auto') return;
    final temp = _sourceLanguage;
    _sourceLanguage = _targetLanguage;
    _targetLanguage = temp;
    notifyListeners();
  }

  void toggleSubtitles(bool value) {
    _generateSubtitles = value;
    notifyListeners();
  }

  void toggleVoiceover(bool value) {
    _generateVoiceover = value;
    _resetSteps();
    notifyListeners();
  }

  void updateSegment(int index, TimedSegment updated) {
    if (_result == null || index < 0 || index >= _result!.segments.length) return;
    final list = List<TimedSegment>.from(_result!.segments);
    list[index] = updated;
    _result = GeminiTranslationResult(
      originalText: list.map((s) => s.text).join('\n'),
      translatedText: list.map((s) => s.translatedText).join('\n'),
      segments: list,
      attributionSource: _result!.attributionSource,
    );
    notifyListeners();
  }

  Future<void> cancelProcessing() async {
    _cancelled = true;
    _isExporting = false;
    _exportProgress = 0.0;
    _status = AppStateStatus.idle;
    _statusMessage = 'Cancelled';
    notifyListeners();
    await _ffmpegService.cancelAll();
  }

  Future<int> importSrtFile(String path, String name) async {
    final content = await File(path).readAsString();
    final segs = GeminiService.parseSrt(content);
    _importedSrtName = name;
    _importedSrtSegments = segs;
    notifyListeners();
    return segs.length;
  }

  void clearImportedSrt() {
    _importedSrtName = null;
    _importedSrtSegments = null;
    notifyListeners();
  }

  void importExternalAudio(String path, String name) {
    _importedAudioPath = path;
    _importedAudioName = name;
    notifyListeners();
  }

  void clearImportedAudio() {
    _importedAudioPath = null;
    _importedAudioName = null;
    notifyListeners();
  }

  Future<void> startTranslation() async {
    if (_selectedVideo == null) {
      _errorMessage = 'Please select a video file first.';
      _status = AppStateStatus.error;
      notifyListeners();
      return;
    }

    final useKeylessSyncVoice = _settings.enableSyncVoice;
    final geminiKeys = _settings.geminiApiKeys.isNotEmpty
        ? _settings.geminiApiKeys
        : (_settings.primaryGeminiKey != null ? [_settings.primaryGeminiKey!] : <String>[]);
    if (!useKeylessSyncVoice && geminiKeys.isEmpty) {
      _errorMessage = 'Please add your Gemini API Key in Settings (or enable Sync Voice for keyless mode).';
      _status = AppStateStatus.error;
      notifyListeners();
      return;
    }

    _cancelled = false;
    _status = AppStateStatus.processing;
    _errorMessage = null;
    _statusMessage = 'Starting pipeline...';
    _overallProgress = 0.02;
    _result = null;
    _voiceResult = null;
    _dubbedAudioPath = null;
    _previewVideoPath = null;
    _lastExportResult = null;
    _resetSteps();
    notifyListeners();

    try {
      // Remove stale temporary run artifacts so cache stays lean on low-RAM phones
      await _ffmpegService.cleanupRunArtifacts();
      // Step 1: Probe & Extract 16kHz Audio
      _steps[0] = _steps[0].copyWith(status: TranslationStepStatus.processing, progress: 0.1);
      notifyListeners();

      final probe = _probeInfo ?? await _ffmpegService.probeVideo(_selectedVideo!.path);
      _probeInfo = probe;

      // Keyless Sync Voice: External Dubbed Audio Fast-Path (0 API keys)
      if (useKeylessSyncVoice && _importedAudioPath != null && File(_importedAudioPath!).existsSync()) {
        _statusMessage = 'Syncing imported voice audio to video...';
        _steps[0] = _steps[0].copyWith(status: TranslationStepStatus.completed, progress: 1.0);
        _steps[1] = _steps[1].copyWith(status: TranslationStepStatus.completed, progress: 1.0);
        _steps[2] = _steps[2].copyWith(status: TranslationStepStatus.completed, progress: 1.0);
        _steps[3] = _steps[3].copyWith(status: TranslationStepStatus.processing, progress: 0.6);
        _overallProgress = 0.80;
        notifyListeners();

        _dubbedAudioPath = _importedAudioPath;
        _result = GeminiTranslationResult(
          originalText: _importedAudioName ?? 'Imported Voice',
          translatedText: _importedAudioName ?? 'Imported Voice',
          segments: [
            TimedSegment(
              index: 0,
              start: 0.0,
              end: probe.durationSec > 0 ? probe.durationSec : 5.0,
              text: _importedAudioName ?? 'Imported Voice',
              translatedText: _importedAudioName ?? 'Imported Voice',
              audioPath: _importedAudioPath,
            ),
          ],
        );
        _steps[3] = _steps[3].copyWith(status: TranslationStepStatus.completed, progress: 1.0);
        _overallProgress = 1.0;
        _statusMessage = 'External voice synced & ready to export!';
        _status = AppStateStatus.completed;
        notifyListeners();
        return;
      }

      List<TimedSegment> sttSegments;
      List<({String path, double offsetSec})> chunks = const [];
      if (useKeylessSyncVoice && _importedSrtSegments != null && _importedSrtSegments!.isNotEmpty) {
        _steps[0] = _steps[0].copyWith(status: TranslationStepStatus.completed, progress: 1.0);
        _steps[1] = _steps[1].copyWith(status: TranslationStepStatus.completed, progress: 1.0);
        sttSegments = _importedSrtSegments!;
        _overallProgress = 0.45;
        notifyListeners();
      } else {
        chunks = await _ffmpegService.extractAudioChunks(
          videoPath: _selectedVideo!.path,
          totalDurationSec: probe.durationSec,
          onProgress: (p, msg) {
            _statusMessage = msg;
            _steps[0] = _steps[0].copyWith(progress: p);
            _overallProgress = 0.02 + p * 0.18;
            notifyListeners();
          },
        );
        if (_cancelled) return;
        _steps[0] = _steps[0].copyWith(status: TranslationStepStatus.completed, progress: 1.0);
        _overallProgress = 0.20;
        notifyListeners();

        // Step 2: Speech-to-Text
        _steps[1] = _steps[1].copyWith(status: TranslationStepStatus.processing, progress: 0.1);
        notifyListeners();

        if (useKeylessSyncVoice) {
          sttSegments = await _localWhisperService.transcribeAudioChunks(
            chunks: chunks,
            sourceLanguage: _sourceLanguage.code,
            onProgress: (p, msg) {
              _statusMessage = msg;
              _steps[1] = _steps[1].copyWith(progress: p);
              _overallProgress = 0.20 + p * 0.25;
              notifyListeners();
            },
          );
        } else {
          final groqKeys = _settings.groqApiKeys.isNotEmpty
              ? _settings.groqApiKeys
              : (_settings.primaryGroqKey != null ? [_settings.primaryGroqKey!] : <String>[]);

          if (groqKeys.isNotEmpty) {
            sttSegments = await _groqService.transcribeAudioChunks(
              chunks: chunks,
              apiKeys: groqKeys,
              sourceLanguage: _sourceLanguage.code,
              onProgress: (p, msg) {
                _statusMessage = msg;
                _steps[1] = _steps[1].copyWith(progress: p);
                _overallProgress = 0.20 + p * 0.25;
                notifyListeners();
              },
            );
          } else {
            sttSegments = await _geminiService.transcribeAudioFallback(
              audioPath: chunks.first.path,
              apiKeys: geminiKeys,
              sourceLanguage: _sourceLanguage.name,
              onProgress: (p, msg) {
                _statusMessage = msg;
                _steps[1] = _steps[1].copyWith(progress: p);
                _overallProgress = 0.20 + p * 0.25;
                notifyListeners();
              },
            );
          }
        }
        if (_cancelled) return;
        if (sttSegments.isEmpty) {
          throw Exception('No spoken dialogue detected in this video.');
        }

        // Acoustic vocal pitch detection (F0) on extracted WAV chunks:
        // API Key mode + Auto Gender ON -> classify each line M/F by real voice pitch
        // Sync Voice mode (or Auto Gender OFF) -> use 1 pure selected voice gender
        final selectedGenderCode = TimedSegment.normalizeGender(_selectedVoice.gender);
        if (!useKeylessSyncVoice && _settings.autoGenderVoice && chunks.isNotEmpty) {
          sttSegments = await VoicePitchDetector.detectGendersForSegments(
            segments: sttSegments,
            chunks: chunks,
            fallbackGender: selectedGenderCode,
          );
        } else {
          sttSegments = sttSegments
              .map((s) => s.copyWith(gender: selectedGenderCode))
              .toList();
        }

        _steps[1] = _steps[1].copyWith(status: TranslationStepStatus.completed, progress: 1.0);
        _overallProgress = 0.45;
        notifyListeners();
      }

      // Step 3: Translation (Keyless GTX in Sync Voice mode, Gemini otherwise)
      _steps[2] = _steps[2].copyWith(status: TranslationStepStatus.processing, progress: 0.1);
      notifyListeners();

      final GeminiTranslationResult translatedResult;
      if (useKeylessSyncVoice) {
        translatedResult = await _geminiService.translateSegmentsWithGtx(
          segments: sttSegments,
          targetLanguageCode: _targetLanguage.code,
          onProgress: (p, msg) {
            _statusMessage = msg;
            _steps[2] = _steps[2].copyWith(progress: p);
            _overallProgress = 0.45 + p * 0.25;
            notifyListeners();
          },
        );
      } else {
        List<({List<String> framePaths, double offsetSec})> visionKeyframes = const [];
        if (_settings.autoGenderVoice) {
          try {
            visionKeyframes = await _ffmpegService.extractVisionKeyframes(
              videoPath: _selectedVideo!.path,
              totalDurationSec: probe.durationSec,
              chunkOffsets: chunks.map((c) => c.offsetSec).toList(),
              onProgress: (p, msg) {
                _statusMessage = msg;
                _steps[2] = _steps[2].copyWith(progress: 0.05 + p * 0.10);
                _overallProgress = 0.45 + p * 0.03;
                notifyListeners();
              },
            );
          } catch (_) {
            visionKeyframes = const [];
          }
        }
        try {
          translatedResult = await _geminiService.translateSegments(
            segments: sttSegments,
            apiKeys: geminiKeys,
            sourceLanguage: _sourceLanguage.name,
            targetLanguage: _targetLanguage.name,
            audioChunks: _settings.autoGenderVoice ? chunks : null,
            visionKeyframeChunks: visionKeyframes,
            autoGenderVoice: _settings.autoGenderVoice,
            onProgress: (p, msg) {
              _statusMessage = msg;
              _steps[2] = _steps[2].copyWith(progress: 0.15 + p * 0.85);
              _overallProgress = 0.48 + p * 0.22;
              notifyListeners();
            },
          );
        } finally {
          for (final vc in visionKeyframes) {
            for (final fp in vc.framePaths) {
              try {
                final f = File(fp);
                if (f.existsSync()) await f.delete();
              } catch (_) {}
            }
          }
        }
      }
      if (_cancelled) return;
      final stabilizedSegments = (!useKeylessSyncVoice && _settings.autoGenderVoice)
          ? _stabilizeSegmentGenders(translatedResult.segments, pitchSegments: sttSegments)
          : translatedResult.segments;
      _result = GeminiTranslationResult(
        originalText: translatedResult.originalText,
        translatedText: translatedResult.translatedText,
        segments: stabilizedSegments,
        attributionSource: translatedResult.attributionSource,
      );
      _steps[2] = _steps[2].copyWith(status: TranslationStepStatus.completed, progress: 1.0);
      _overallProgress = 0.70;
      notifyListeners();

      // Step 4: Edge-TTS Synthesis & Dubbed Track Assembly
      _steps[3] = _steps[3].copyWith(status: TranslationStepStatus.processing, progress: 0.1);
      notifyListeners();

      if (_generateVoiceover) {
        final ttsRes = await _ttsService.synthesizeSegments(
          segments: _result!.segments,
          defaultVoice: _selectedVoice,
          targetLangCode: _targetLanguage.code,
          autoGenderVoice: !_settings.enableSyncVoice && _settings.autoGenderVoice,
          speechRate: _settings.enableSyncVoice ? '+8%' : '+10%',
          isCancelled: () => _cancelled,
          onProgress: (p, msg) {
            _statusMessage = msg;
            _steps[3] = _steps[3].copyWith(progress: p * 0.7);
            _overallProgress = 0.70 + p * 0.20;
            _notifyProgressThrottled();
          },
        );
        if (_cancelled) return;
        if (ttsRes.synthesizedCount == 0) {
          throw Exception('Edge-TTS could not synthesize any voiceover audio. Check internet connection and try again.');
        }
        _voiceResult = ttsRes;
        _result = GeminiTranslationResult(
          originalText: translatedResult.originalText,
          translatedText: translatedResult.translatedText,
          segments: ttsRes.segmentsWithAudio,
          attributionSource: translatedResult.attributionSource,
        );

        _dubbedAudioPath = await _ffmpegService.buildDubbedAudioTrack(
          segments: ttsRes.segmentsWithAudio,
          totalDurationSec: probe.durationSec,
          voiceSpeed: 1.0,
          enableSyncVoice: _settings.enableSyncVoice,
          onProgress: (p, msg) {
            _statusMessage = msg;
            _steps[3] = _steps[3].copyWith(progress: 0.7 + p * 0.25);
            _overallProgress = 0.90 + p * 0.07;
            _notifyProgressThrottled();
          },
        );
        if (_cancelled) return;
        _statusMessage = 'Preparing instant dubbed video preview...';
        _previewVideoPath = await _ffmpegService.buildPreviewDubbedVideo(
          sourceVideoPath: _selectedVideo!.path,
          dubbedAudioPath: _dubbedAudioPath!,
          hasOriginalAudio: probe.hasAudio,
          vocalRemovalMode: _settings.vocalRemovalMode,
          bgmVolume: 0.0,
        );
      }

      if (_cancelled) return;
      _steps[3] = _steps[3].copyWith(status: TranslationStepStatus.completed, progress: 1.0);
      _overallProgress = 1.0;
      _statusMessage = 'Ready to preview & export!';
      _status = AppStateStatus.completed;
      notifyListeners();
    } catch (e) {
      debugPrint('[PipelineError] $e');
      if (_cancelled) return;
      _status = AppStateStatus.error;
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      _statusMessage = 'Error: $_errorMessage';
      notifyListeners();
    }
  }

  Future<ExportResult?> exportVideo() async {
    if (_selectedVideo == null || _result == null) return null;
    _cancelled = false;
    _isExporting = true;
    _exportProgress = 0.0;
    _statusMessage = 'Rendering MP4 with Anti-Copyright Shield...';
    notifyListeners();
    try {
      final probe = _probeInfo ?? await _ffmpegService.probeVideo(_selectedVideo!.path);
      if (_cancelled) return null;
      final res = await _exportService.exportTranslatedVideo(
        sourceVideoPath: _selectedVideo!.path,
        sourceVideoName: _selectedVideo!.name,
        targetLanguage: _targetLanguage.code,
        probeInfo: probe,
        segments: _result!.segments,
        dubbedAudioPath: _generateVoiceover ? _dubbedAudioPath : null,
        antiCopyrightStyle: _settings.antiCopyrightStyle,
        vocalRemovalMode: _settings.vocalRemovalMode,
        bgmVolume: 0.0,
        muxSubtitles: _generateSubtitles && _settings.muxSubtitles,
        fast720pRender: _settings.fast720pRender,
        enableBlurMask: _settings.enableBlurMask,
        blurMaskY: _settings.blurMaskY,
        blurMaskHeight: _settings.blurMaskHeight,
        logoPath: _settings.logoPath,
        logoPosition: _settings.logoPosition,
        logoScale: _settings.logoScale,
        logoX: _settings.logoX,
        logoY: _settings.logoY,
        onProgress: (p, msg) {
          if (_cancelled) return;
          _exportProgress = p;
          _statusMessage = msg;
          _notifyProgressThrottled();
        },
      );
      if (_cancelled) return null;
      _lastExportResult = res;
      await _recordExportedVideo(res);
      unawaited(_ffmpegService.cleanupTempCaches());
      return res;
    } catch (e) {
      if (_cancelled) return null;
      rethrow;
    } finally {
      _isExporting = false;
      notifyListeners();
    }
  }

  /// Returns temp cache bytes and Whisper model bytes for Settings Storage & Clear Data card.
  Future<({int tempBytes, int whisperBytes})> getStorageStats() async {
    int tempBytes = 0;
    try {
      final tmpDir = await getTemporaryDirectory();
      await for (final entity in tmpDir.list(recursive: true, followLinks: false)) {
        if (entity is File) {
          tempBytes += await entity.length().catchError((_) => 0);
        }
      }
    } catch (_) {}

    int whisperBytes = 0;
    try {
      final supDir = await getApplicationSupportDirectory();
      await for (final entity in supDir.list(followLinks: false)) {
        if (entity is File && entity.path.endsWith('.bin')) {
          whisperBytes += await entity.length().catchError((_) => 0);
        }
      }
    } catch (_) {}

    return (tempBytes: tempBytes, whisperBytes: whisperBytes);
  }

  /// Clears temp cache (keeping License, API keys, and saved My Video exports).
  Future<void> clearAppCache({bool includeWhisperModel = false}) async {
    try {
      final tmpDir = await getTemporaryDirectory();
      await for (final entity in tmpDir.list(followLinks: false)) {
        try {
          await entity.delete(recursive: true);
        } catch (_) {}
      }
    } catch (_) {}

    if (includeWhisperModel) {
      try {
        final supDir = await getApplicationSupportDirectory();
        await for (final entity in supDir.list(followLinks: false)) {
          if (entity is File && entity.path.endsWith('.bin')) {
            try {
              await entity.delete();
            } catch (_) {}
          }
        }
      } catch (_) {}
    }
    _previewVideoPath = null;
    notifyListeners();
  }

  static const _kMyVideosKey = 'ai_vt_my_videos_json';

  Future<void> loadMyVideos() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kMyVideosKey);
      final items = <ExportedVideoItem>[];
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as List<dynamic>;
        for (final entry in decoded) {
          final item = ExportedVideoItem.fromJson(entry as Map<String, dynamic>);
          if (File(item.filePath).existsSync()) {
            items.add(item);
          }
        }
      }
      // Also scan exports/ folder for any MP4s not yet in prefs
      final ext = await getExternalStorageDirectory() ?? await getApplicationDocumentsDirectory();
      final exportDir = Directory('${ext.path}/exports');
      if (await exportDir.exists()) {
        final knownPaths = items.map((e) => e.filePath).toSet();
        await for (final entity in exportDir.list()) {
          if (entity is File && entity.path.toLowerCase().endsWith('.mp4') && !knownPaths.contains(entity.path)) {
            final stat = await entity.stat();
            items.add(ExportedVideoItem(
              filePath: entity.path,
              displayLocation: entity.path,
              fileName: entity.uri.pathSegments.last,
              sizeBytes: stat.size,
              createdAtMs: stat.modified.millisecondsSinceEpoch,
            ));
          }
        }
      }
      items.sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
      _myVideos = items;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _recordExportedVideo(ExportResult res) async {
    final file = File(res.filePath);
    final size = await file.exists() ? await file.length() : 0;
    final item = ExportedVideoItem(
      filePath: res.filePath,
      displayLocation: res.displayLocation ?? res.filePath,
      fileName: file.uri.pathSegments.last,
      sizeBytes: size,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _myVideos = [item, ..._myVideos.where((e) => e.filePath != item.filePath)];
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kMyVideosKey, jsonEncode(_myVideos.map((e) => e.toJson()).toList()));
    notifyListeners();
  }

  Future<void> deleteMyVideo(ExportedVideoItem item) async {
    try {
      final f = File(item.filePath);
      if (await f.exists()) {
        await f.delete();
      }
    } catch (_) {}
    _myVideos = _myVideos.where((e) => e.filePath != item.filePath).toList();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kMyVideosKey, jsonEncode(_myVideos.map((e) => e.toJson()).toList()));
    notifyListeners();
  }

  Future<ExportResult?> exportSrt() async {
    if (_selectedVideo == null || _result == null) return null;
    final res = await _exportService.exportSrtSubtitles(
      sourceVideoName: _selectedVideo!.name,
      targetLanguage: _targetLanguage.code,
      segments: _result!.segments,
    );
    _lastExportResult = res;
    notifyListeners();
    return res;
  }

  void _resetSteps() {
    _steps = [
      const ProcessingStep(
        id: '1',
        title: 'Audio Extraction',
        description: 'Extracting 16kHz audio chunks via FFmpeg',
      ),
      const ProcessingStep(
        id: '2',
        title: 'Speech-to-Text (Groq / Gemini)',
        description: 'Transcribing timestamped dialogue segments',
      ),
      const ProcessingStep(
        id: '3',
        title: 'Neural Translation',
        description: 'Translating dialogue with gender & slot-timing',
      ),
      ProcessingStep(
        id: '4',
        title: _generateVoiceover ? 'Edge-TTS Dubbing & Sync' : 'Subtitle Preparation',
        description: _generateVoiceover
            ? 'Synthesizing ${_selectedVoice.name} & aligning audio'
            : 'Preparing timed SRT subtitles',
      ),
    ];
  }

  /// Uses [CharacterRegistry], [SpeakerLockEngine], and acoustic YIN pitch consensus
  /// to prevent sudden speaker/gender drift or isolated short-line flickers.
  List<TimedSegment> _stabilizeSegmentGenders(
    List<TimedSegment> segments, {
    List<TimedSegment>? pitchSegments,
  }) {
    if (segments.isEmpty) return segments;
    final pitchByIdx = <int, String>{
      if (pitchSegments != null)
        for (final p in pitchSegments) p.index: TimedSegment.normalizeGender(p.gender),
    };

    final registry = CharacterRegistry();
    const lockEngine = SpeakerLockEngine(confidenceThreshold: 0.70, maxMergePauseMs: -1);

    final dubSegments = <DialogueSegment>[];
    for (int i = 0; i < segments.length; i++) {
      final s = segments[i];
      var gUpper = TimedSegment.normalizeGender(s.gender);
      final pitchG = pitchByIdx[s.index];

      // Consensus flicker guard: if a short (<1.2s) line disagrees with YIN pitch AND
      // both immediate neighbors agree with YIN pitch (gap < 0.6s), smooth out the flicker.
      if (s.duration < 1.2 && pitchG != null && pitchG != gUpper && i > 0 && i + 1 < segments.length) {
        final prev = segments[i - 1];
        final next = segments[i + 1];
        final prevG = TimedSegment.normalizeGender(prev.gender);
        final nextG = TimedSegment.normalizeGender(next.gender);
        if (prevG == pitchG &&
            nextG == pitchG &&
            (s.start - prev.end) < 0.6 &&
            (next.start - s.end) < 0.6) {
          gUpper = pitchG;
        }
      }

      final isMale = gUpper == 'M';
      final charId = isMale ? 'C_MALE' : 'C_FEMALE';
      dubSegments.add(
        DialogueSegment(
          id: 'seg_${s.index}',
          startMs: (s.start * 1000).round(),
          endMs: (s.end * 1000).round(),
          speakerLabel: charId,
          characterId: charId,
          gender: isMale ? CharacterGender.male : CharacterGender.female,
          sourceText: s.text,
          translatedKhmerText: s.translatedText,
          confidence: (pitchG == null || pitchG == gUpper) ? 0.92 : 0.78,
        ),
      );
    }

    final stabilized = lockEngine.stabilize(segments: dubSegments, registry: registry);
    final byId = <String, DialogueSegment>{for (final d in stabilized) d.id: d};

    return segments.map((s) {
      final hit = byId['seg_${s.index}'];
      if (hit == null) return s;
      final g = hit.gender == CharacterGender.male ? 'M' : 'F';
      return s.copyWith(gender: g);
    }).toList();
  }

  void reset() {
    _status = AppStateStatus.idle;
    _errorMessage = null;
    _statusMessage = '';
    _overallProgress = 0.0;
    _result = null;
    _voiceResult = null;
    _dubbedAudioPath = null;
    _previewVideoPath = null;
    _lastExportResult = null;
    _resetSteps();
    notifyListeners();
  }
}
