import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Abstraction for long-running background execution and live progress notifications.
/// Keeps [TranslationProvider] decoupled from platform plugins and easy to unit test.
abstract class BackgroundTaskManager {
  Future<void> initialize();
  Future<bool> requestNotificationPermission();
  Future<void> startTask({
    required String title,
    String? body,
    int progress = 0,
  });
  Future<void> updateProgress({
    required String title,
    required int progress,
    String? body,
  });
  Future<void> completeTask({
    required String title,
    required String body,
  });
  Future<void> failTask({
    required String title,
    required String body,
  });
  Future<void> cancelTask();
}

/// No-op implementation for unit/widget tests or unsupported desktop/web platforms.
class NoopBackgroundTaskManager implements BackgroundTaskManager {
  @override
  Future<void> initialize() async {}

  @override
  Future<bool> requestNotificationPermission() async => true;

  @override
  Future<void> startTask({
    required String title,
    String? body,
    int progress = 0,
  }) async {}

  @override
  Future<void> updateProgress({
    required String title,
    required int progress,
    String? body,
  }) async {}

  @override
  Future<void> completeTask({
    required String title,
    required String body,
  }) async {}

  @override
  Future<void> failTask({
    required String title,
    required String body,
  }) async {}

  @override
  Future<void> cancelTask() async {}
}

/// Top-level background isolate entrypoint required by [FlutterBackgroundService]
/// (must carry `@pragma('vm:entry-point')` for AOT/release builds).
@pragma('vm:entry-point')
void _backgroundServiceOnStart(ServiceInstance service) {
  DartPluginRegistrant.ensureInitialized();

  // Keep the Android foreground service alive until the main isolate signals stop.
  service.on('stopService').listen((_) {
    service.stopSelf();
  });
}

/// Top-level iOS background fetch/processing entrypoint.
///
/// iOS Background Execution Limits:
/// Unlike Android's indefinite `dataSync` foreground service, iOS strictly limits
/// background execution. Once the user minimizes the app, iOS typically grants
/// ~30 seconds of `beginBackgroundTask` execution before suspending the process.
/// `UIBackgroundModes` (`fetch` / `processing`) allow OS-scheduled short windows
/// via `BGTaskScheduler` when charging/idle, not continuous multi-minute FFmpeg runs.
@pragma('vm:entry-point')
Future<bool> _backgroundServiceOnIosBackground(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();
  return true;
}

/// Manages the Android `dataSync` foreground service + low-importance live progress
/// notification channel, and completion/error/cancellation notifications.
class BackgroundTaskService implements BackgroundTaskManager {
  BackgroundTaskService._();

  static final BackgroundTaskService instance = BackgroundTaskService._();

  static const String progressChannelId = 'ai_video_translat_progress';
  static const String progressChannelName = 'Generation Progress';
  static const String progressChannelDesc =
      'Shows live progress while translating or exporting videos in the background.';

  static const String resultChannelId = 'ai_video_translat_status';
  static const String resultChannelName = 'Generation Status';
  static const String resultChannelDesc =
      'Notifies when video translation or export completes or fails.';

  static const int progressNotificationId = 888;
  static const int resultNotificationId = 889;

  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();
  final FlutterBackgroundService _service = FlutterBackgroundService();

  bool _initialized = false;
  bool _permissionRequested = false;
  bool _isRunning = false;
  int _lastReportedProgress = -1;
  DateTime _lastUpdateAt = DateTime.fromMillisecondsSinceEpoch(0);

  bool get _isMobilePlatform =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  @override
  Future<void> initialize() async {
    if (_initialized || !_isMobilePlatform) return;
    _initialized = true;

    try {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const darwinInit = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      const initSettings = InitializationSettings(
        android: androidInit,
        iOS: darwinInit,
      );

      await _notifications.initialize(initSettings);

      if (Platform.isAndroid) {
        final androidPlugin =
            _notifications.resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>();

        await androidPlugin?.createNotificationChannel(
          const AndroidNotificationChannel(
            progressChannelId,
            progressChannelName,
            description: progressChannelDesc,
            importance: Importance.low,
            playSound: false,
            enableVibration: false,
            showBadge: false,
          ),
        );

        await androidPlugin?.createNotificationChannel(
          const AndroidNotificationChannel(
            resultChannelId,
            resultChannelName,
            description: resultChannelDesc,
            importance: Importance.defaultImportance,
          ),
        );
      }

      await _service.configure(
        androidConfiguration: AndroidConfiguration(
          onStart: _backgroundServiceOnStart,
          autoStart: false,
          autoStartOnBoot: false,
          isForegroundMode: true,
          notificationChannelId: progressChannelId,
          initialNotificationTitle: 'AI Video Translator',
          initialNotificationContent: 'Preparing background task...',
          foregroundServiceNotificationId: progressNotificationId,
          foregroundServiceTypes: [AndroidForegroundType.dataSync],
        ),
        iosConfiguration: IosConfiguration(
          autoStart: false,
          onForeground: _backgroundServiceOnStart,
          onBackground: _backgroundServiceOnIosBackground,
        ),
      );
    } catch (e) {
      debugPrint('[BackgroundTaskService] initialize error: $e');
    }
  }

  @override
  Future<bool> requestNotificationPermission() async {
    if (!_isMobilePlatform) return true;
    await initialize();
    if (_permissionRequested) return true;
    _permissionRequested = true;

    try {
      if (Platform.isAndroid) {
        final androidPlugin =
            _notifications.resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>();
        final granted = await androidPlugin?.requestNotificationsPermission();
        return granted ?? true;
      }
      if (Platform.isIOS) {
        final iosPlugin = _notifications.resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>();
        final granted = await iosPlugin?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
        return granted ?? true;
      }
    } catch (e) {
      debugPrint('[BackgroundTaskService] permission request error: $e');
    }
    return true;
  }

  @override
  Future<void> startTask({
    required String title,
    String? body,
    int progress = 0,
  }) async {
    if (!_isMobilePlatform) return;
    await initialize();
    await requestNotificationPermission();

    final clamped = progress.clamp(0, 100);
    _lastReportedProgress = clamped;
    _lastUpdateAt = DateTime.now();

    try {
      // Clear any leftover completion/error notification from a prior run.
      await _notifications.cancel(resultNotificationId);

      final running = await _service.isRunning();
      if (!running) {
        await _service.startService();
      }
      _isRunning = true;

      await _showProgressNotification(
        title: title,
        progress: clamped,
        body: body,
      );
    } catch (e) {
      debugPrint('[BackgroundTaskService] startTask error: $e');
    }
  }

  @override
  Future<void> updateProgress({
    required String title,
    required int progress,
    String? body,
  }) async {
    if (!_isMobilePlatform || !_isRunning) return;

    final clamped = progress.clamp(0, 100);
    final now = DateTime.now();
    // Throttle notification updates to avoid flooding Android NotificationManager.
    if (clamped == _lastReportedProgress &&
        now.difference(_lastUpdateAt).inMilliseconds < 500) {
      return;
    }
    if (now.difference(_lastUpdateAt).inMilliseconds < 350 && clamped < 100) {
      return;
    }

    _lastReportedProgress = clamped;
    _lastUpdateAt = now;

    try {
      await _showProgressNotification(
        title: title,
        progress: clamped,
        body: body,
      );
    } catch (e) {
      debugPrint('[BackgroundTaskService] updateProgress error: $e');
    }
  }

  @override
  Future<void> completeTask({
    required String title,
    required String body,
  }) async {
    await _finishWithResult(title: title, body: body);
  }

  @override
  Future<void> failTask({
    required String title,
    required String body,
  }) async {
    await _finishWithResult(title: title, body: body);
  }

  @override
  Future<void> cancelTask() async {
    if (!_isMobilePlatform) return;
    _isRunning = false;
    _lastReportedProgress = -1;
    try {
      _service.invoke('stopService');
      await _notifications.cancel(progressNotificationId);
    } catch (e) {
      debugPrint('[BackgroundTaskService] cancelTask error: $e');
    }
  }

  Future<void> _finishWithResult({
    required String title,
    required String body,
  }) async {
    if (!_isMobilePlatform) return;
    _isRunning = false;
    _lastReportedProgress = -1;

    try {
      _service.invoke('stopService');
      await _notifications.cancel(progressNotificationId);

      const androidDetails = AndroidNotificationDetails(
        resultChannelId,
        resultChannelName,
        channelDescription: resultChannelDesc,
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
        ongoing: false,
        autoCancel: true,
        showProgress: false,
      );
      const darwinDetails = DarwinNotificationDetails();
      const details = NotificationDetails(
        android: androidDetails,
        iOS: darwinDetails,
      );

      await _notifications.show(
        resultNotificationId,
        title,
        body,
        details,
      );
    } catch (e) {
      debugPrint('[BackgroundTaskService] finishWithResult error: $e');
    }
  }

  Future<void> _showProgressNotification({
    required String title,
    required int progress,
    String? body,
  }) async {
    final androidDetails = AndroidNotificationDetails(
      progressChannelId,
      progressChannelName,
      channelDescription: progressChannelDesc,
      importance: Importance.low,
      priority: Priority.low,
      onlyAlertOnce: true,
      ongoing: true,
      autoCancel: false,
      showProgress: true,
      maxProgress: 100,
      progress: progress,
      silent: true,
    );
    const darwinDetails = DarwinNotificationDetails(
      presentAlert: false,
      presentSound: false,
    );
    final details = NotificationDetails(
      android: androidDetails,
      iOS: darwinDetails,
    );

    final displayBody = (body != null && body.trim().isNotEmpty)
        ? '$body ($progress%)'
        : 'Generating... $progress%';

    await _notifications.show(
      progressNotificationId,
      title,
      displayBody,
      details,
    );
  }
}
