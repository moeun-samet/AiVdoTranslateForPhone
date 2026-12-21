import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/translation_model.dart';
import '../services/background_task_service.dart';
import '../services/error_log_service.dart';
import '../services/export_service.dart';
import '../services/ffmpeg_service.dart';
import '../services/gemini_service.dart';
import '../services/groq_service.dart';
import '../services/licensing_service.dart';
import '../services/local_whisper_service.dart';
import '../services/settings_service.dart';
import '../services/tts_service.dart';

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
  final BackgroundTaskManager _backgroundTask;

  AppSettings _settings = const AppSettings();
  LicenseStatus _licenseStatus = const LicenseStatus(isValid: false, message: 'Checking...');
  Timer? _expiryWatchdog;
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

  TranslationProvider({BackgroundTaskManager? backgroundTaskManager})
      : _backgroundTask = backgroundTaskManager ?? BackgroundTaskService.instance {
    _resetSteps();
    init();
  }

  void _updateBackgroundProgress(String title, double progress, String message) {
    final pct = (progress * 100).round().clamp(0, 100);
    unawaited(_backgroundTask.updateProgress(
      title: title,
      progress: pct,
      body: message,
    ));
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
      _syncExpiryWatchdog();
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

    _syncExpiryWatchdog();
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
    _syncExpiryWatchdog();
    notifyListeners();
    if (_licenseStatus.isValid) {
      final hwid = await _licensingService.getMachineHwid();
      unawaited(_settingsService.backupKeysToNeon(hwid, _settings, licenseKey: _licenseStatus.key));
    }
    return res;
  }

  Future<void> clearLicense() async {
    _expiryWatchdog?.cancel();
    _expiryWatchdog = null;
    await _licensingService.clearLicense();
    _licenseStatus = await _licensingService.checkLicenseStatus();
    notifyListeners();
  }

  /// Watches active non-Lifetime licenses every 1s so the exact second a key expires,
  /// it clears local state, cancels any running job, and immediately jumps to LicenseGateScreen.
  void _syncExpiryWatchdog() {
    _expiryWatchdog?.cancel();
    _expiryWatchdog = null;

    if (!_licenseStatus.isValid ||
        _licenseStatus.durCode == 'LIFE' ||
        _licenseStatus.expiresAt == null) {
      return;
    }

    final expiresAt = _licenseStatus.expiresAt!;
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (nowSec >= expiresAt) {
      unawaited(_handleLicenseExpired());
      return;
    }

    _expiryWatchdog = Timer.periodic(const Duration(seconds: 1), (_) {
      final t = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      if (t >= expiresAt) {
        unawaited(_handleLicenseExpired());
      }
    });
  }

  Future<void> _handleLicenseExpired() async {
    _expiryWatchdog?.cancel();
    _expiryWatchdog = null;
    if (!_licenseStatus.isValid) return;

    _cancelled = true;
    unawaited(_backgroundTask.cancelTask());
    try {
      await _ffmpegService.cancelAll();
    } catch (_) {}
    await _licensingService.clearLicense();
    _licenseStatus = const LicenseStatus(
      isValid: false,
      message: 'Key បានផុតកំណត់ប្រើប្រាស់ហើយ! សូមបញ្ចូល Key ថ្មី។',
    );
    _status = AppStateStatus.idle;
    notifyListeners();
  }

  @override
  void dispose() {
    _expiryWatchdog?.cancel();
    super.dispose();
  }

  Future<void> selectVideo(VideoFileDetails video) async {
    _cancelled = true;
    unawaited(_backgroundTask.cancelTask());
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

    final bgTitle = tr('Translating Video', 'កំពុងបកប្រែវីដេអូ');
    await _backgroundTask.startTask(
      title: bgTitle,
      body: _statusMessage,
      progress: 2,
    );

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
    unawaited(_backgroundTask.cancelTask());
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

  /// Inserts a new script/voice segment at [startSec] and re-indexes segments by start time.
  int addSegmentAt(
    double startSec, {
    String translatedText = 'បន្ថែមអត្ថបទ...',
    String gender = 'F',
  }) {
    final maxDur = (_probeInfo?.durationSec ?? 0) > 0
        ? _probeInfo!.durationSec
        : 600.0;
    final safeStart = startSec.clamp(0.0, math.max(0.0, maxDur - 0.5)).toDouble();
    final safeEnd = (safeStart + 2.5).clamp(safeStart + 0.4, maxDur).toDouble();

    final list = List<TimedSegment>.from(_result?.segments ?? const <TimedSegment>[]);
    final newSeg = TimedSegment(
      index: list.length,
      start: safeStart,
      end: safeEnd,
      text: translatedText,
      translatedText: translatedText,
      gender: TimedSegment.normalizeGender(gender),
    );
    list.add(newSeg);
    list.sort((a, b) => a.start.compareTo(b.start));

    int insertedIndex = 0;
    final reindexed = <TimedSegment>[];
    for (int i = 0; i < list.length; i++) {
      final s = list[i];
      if (identical(s, newSeg)) insertedIndex = i;
      reindexed.add(s.copyWith(index: i));
    }

    _result = GeminiTranslationResult(
      originalText: reindexed.map((s) => s.text).join('\n'),
      translatedText: reindexed.map((s) => s.translatedText).join('\n'),
      segments: reindexed,
      attributionSource: _result?.attributionSource ?? 'Manual Edit',
    );
    notifyListeners();
    return insertedIndex;
  }

  /// Deletes the segment at [index] and re-indexes remaining segments.
  void deleteSegment(int index) {
    if (_result == null || index < 0 || index >= _result!.segments.length) return;
    final list = List<TimedSegment>.from(_result!.segments)..removeAt(index);
    final reindexed = [
      for (int i = 0; i < list.length; i++) list[i].copyWith(index: i),
    ];
    _result = GeminiTranslationResult(
      originalText: reindexed.map((s) => s.text).join('\n'),
      translatedText: reindexed.map((s) => s.translatedText).join('\n'),
      segments: reindexed,
      attributionSource: _result!.attributionSource,
    );
    notifyListeners();
  }

  /// Re-synthesizes TTS audio for a single segment using its assigned speaker voice
  /// (`Piseth` for `'M'`, `Sreymom` for `'F'` in Khmer, or matching target language voice).
  Future<bool> regenerateSegmentTts(int index) async {
    if (_result == null || index < 0 || index >= _result!.segments.length) return false;
    final seg = _result!.segments[index];
    final cleanText = TtsService.sanitizeTextForTts(
      seg.translatedText.trim().isNotEmpty ? seg.translatedText : seg.text,
    );
    if (cleanText.isEmpty) return false;

    final voice = TtsVoice.forGenderAndLanguage(
      _targetLanguage.code,
      seg.gender,
      _selectedVoice,
    );

    final bytes = await _ttsService.synthesizeSingleBytes(
      text: cleanText,
      voiceId: voice.id,
    );
    if (bytes == null || bytes.length <= 300) return false;

    final tmpDir = await getTemporaryDirectory();
    final debugDir = Directory('${tmpDir.path}/tts_debug');
    if (!await debugDir.exists()) {
      await debugDir.create(recursive: true);
    }
    final startMs = (seg.start * 1000).round();
    final outPath = '${debugDir.path}/segment_${seg.index}_${startMs}_regen.mp3';
    await File(outPath).writeAsBytes(bytes, flush: true);

    updateSegment(index, seg.copyWith(audioPath: outPath));
    return true;
  }

  Future<void> cancelProcessing() async {
    _cancelled = true;
    _isExporting = false;
    _exportProgress = 0.0;
    _status = AppStateStatus.idle;
    _statusMessage = 'Cancelled';
    notifyListeners();
    await _backgroundTask.cancelTask();
    try {
      await _ffmpegService.cancelAll();
    } catch (_) {}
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

    final bgTitle = tr('Translating Video', 'កំពុងបកប្រែវីដេអូ');
    await _backgroundTask.startTask(
      title: bgTitle,
      body: _statusMessage,
      progress: 2,
    );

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
        unawaited(_backgroundTask.completeTask(
          title: tr('Translation Complete', 'ការបកប្រែបានបញ្ចប់'),
          body: _statusMessage,
        ));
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
            _updateBackgroundProgress(bgTitle, _overallProgress, msg);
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
              _updateBackgroundProgress(bgTitle, _overallProgress, msg);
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
                _updateBackgroundProgress(bgTitle, _overallProgress, msg);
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
                _updateBackgroundProgress(bgTitle, _overallProgress, msg);
              },
            );
          }
        }
        if (_cancelled) return;
        if (sttSegments.isEmpty) {
          throw Exception('No spoken dialogue detected in this video.');
        }

        // Single-voice mode: lock all segments to the user's selected voice
        final selectedGenderCode = TimedSegment.normalizeGender(_selectedVoice.gender);
        sttSegments = sttSegments
            .map((s) => s.copyWith(gender: selectedGenderCode))
            .toList();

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
            _updateBackgroundProgress(bgTitle, _overallProgress, msg);
          },
        );
      } else {
        translatedResult = await _geminiService.translateSegments(
          segments: sttSegments,
          apiKeys: geminiKeys,
          sourceLanguage: _sourceLanguage.name,
          targetLanguage: _targetLanguage.name,
          autoGenderVoice: false,
          onProgress: (p, msg) {
            _statusMessage = msg;
            _steps[2] = _steps[2].copyWith(progress: p);
            _overallProgress = 0.45 + p * 0.25;
            notifyListeners();
            _updateBackgroundProgress(bgTitle, _overallProgress, msg);
          },
        );
      }
      if (_cancelled) return;
      final selectedGenderCode = TimedSegment.normalizeGender(_selectedVoice.gender);
      final singleVoiceSegments = translatedResult.segments
          .map((s) => s.copyWith(gender: selectedGenderCode))
          .toList();
      _result = GeminiTranslationResult(
        originalText: translatedResult.originalText,
        translatedText: translatedResult.translatedText,
        segments: singleVoiceSegments,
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
          autoGenderVoice: false,
          speechRate: '+12%',
          isCancelled: () => _cancelled,
          onRephraseForTts: geminiKeys.isNotEmpty
              ? (failedText) => _geminiService.rephraseKhmerForTts(
                    failedKhmer: failedText,
                    apiKeys: geminiKeys,
                  )
              : null,
          onProgress: (p, msg) {
            _statusMessage = msg;
            _steps[3] = _steps[3].copyWith(progress: p * 0.7);
            _overallProgress = 0.70 + p * 0.20;
            _notifyProgressThrottled();
            _updateBackgroundProgress(bgTitle, _overallProgress, msg);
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
            _updateBackgroundProgress(bgTitle, _overallProgress, msg);
          },
        );
        if (_cancelled) return;
        _statusMessage = 'Preparing instant dubbed video preview...';
        _updateBackgroundProgress(bgTitle, 0.98, _statusMessage);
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
      unawaited(_backgroundTask.completeTask(
        title: tr('Translation Complete', 'ការបកប្រែបានបញ្ចប់'),
        body: _statusMessage,
      ));
    } catch (e) {
      debugPrint('[PipelineError] $e');
      ErrorLogService.instance.record('Pipeline', e);
      if (_cancelled) {
        unawaited(_backgroundTask.cancelTask());
        return;
      }
      _status = AppStateStatus.error;
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      _statusMessage = 'Error: $_errorMessage';
      notifyListeners();
      unawaited(_backgroundTask.failTask(
        title: tr('Translation Failed', 'ការបកប្រែបានបរាជ័យ'),
        body: _errorMessage ?? 'Unknown error',
      ));
    }
  }

  Future<ExportResult?> exportVideo() async {
    if (_selectedVideo == null || _result == null) return null;
    _cancelled = false;
    _isExporting = true;
    _exportProgress = 0.0;
    _statusMessage = 'Rendering MP4 with Anti-Copyright Shield...';
    notifyListeners();
    final exportBgTitle = tr('Exporting Video', 'កំពុងនាំចេញវីដេអូ');
    await _backgroundTask.startTask(
      title: exportBgTitle,
      body: _statusMessage,
      progress: 0,
    );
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
          _updateBackgroundProgress(exportBgTitle, p, msg);
        },
      );
      if (_cancelled) {
        unawaited(_backgroundTask.cancelTask());
        return null;
      }
      _lastExportResult = res;
      await _recordExportedVideo(res);
      unawaited(_ffmpegService.cleanupTempCaches());
      unawaited(_backgroundTask.completeTask(
        title: tr('Export Complete', 'នាំចេញវីដេអូបានជោគជ័យ'),
        body: res.displayLocation ?? res.filePath.split(RegExp(r'[/\\]')).last,
      ));
      return res;
    } catch (e) {
      if (_cancelled) {
        unawaited(_backgroundTask.cancelTask());
        return null;
      }
      unawaited(_backgroundTask.failTask(
        title: tr('Export Failed', 'នាំចេញវីដេអូបានបរាជ័យ'),
        body: e.toString().replaceAll('Exception: ', ''),
      ));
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
