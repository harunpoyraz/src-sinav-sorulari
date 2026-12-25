import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../models/src_models.dart';

/// Pure-Dart model describing one scheduled daily exam-countdown notification.
class StudyReminderItem {
  const StudyReminderItem({
    required this.id,
    required this.scheduledLocalTime,
    required this.daysLeft,
    required this.title,
    required this.body,
  });

  final int id;
  final DateTime scheduledLocalTime;
  final int daysLeft;
  final String title;
  final String body;
}

/// Google Play / App Store native In-App Review gateway triggered after a user's
/// first passing exam score (≥60 points) to grow 4.6+ ratings and lower CPI.
class ReviewPromptService {
  ReviewPromptService({this.enablePlatformReview = true});

  final bool enablePlatformReview;

  bool get _isSupportedPlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<bool> requestInAppReview() async {
    if (!enablePlatformReview || !_isSupportedPlatform) return false;
    try {
      final review = InAppReview.instance;
      if (!await review.isAvailable()) return false;
      await review.requestReview();
      return true;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[IN_APP_REVIEW] Skipped/failed: $e');
      }
      return false;
    }
  }
}

/// Daily Exam-Countdown Local Notifications service powered by
/// `flutter_local_notifications` using `AndroidScheduleMode.inexactAllowWhileIdle`
/// (zero Play Store exact-alarm permissions required, survives device reboots).
class StudyReminderService {
  StudyReminderService({this.enablePlatformNotifications = true});

  static const String _channelId = 'src_daily_study_reminder';
  static const String _channelName = 'Günlük SRC Sınav Hatırlatıcısı';
  static const String _channelDescription =
      'Hedef SRC sınav tarihine geri sayım ve 5 dakikalık günlük çalışma hatırlatmaları';
  static const int _baseNotificationId = 4100;

  final bool enablePlatformNotifications;
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  bool _tzInitialized = false;

  bool get _isSupportedPlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Pure-Dart planner creating up to [days] rolling local 20:00 reminders
  /// personalized with the user's [srcType] and live [examDate] countdown.
  static List<StudyReminderItem> buildSchedulePlan({
    required SrcType srcType,
    required DateTime examDate,
    DateTime? now,
    int days = 7,
    int reminderHour = 20,
  }) {
    final current = now ?? DateTime.now();
    final examDay = DateTime(examDate.year, examDate.month, examDate.day);
    final todayReminder = DateTime(
      current.year,
      current.month,
      current.day,
      reminderHour,
      0,
    );
    final firstDay = current.isBefore(todayReminder)
        ? todayReminder
        : todayReminder.add(const Duration(days: 1));

    final items = <StudyReminderItem>[];
    for (var i = 0; i < days; i++) {
      final target = DateTime(
        firstDay.year,
        firstDay.month,
        firstDay.day + i,
        reminderHour,
        0,
      );
      final targetDay = DateTime(target.year, target.month, target.day);
      final daysLeft = examDay.difference(targetDay).inDays;

      final String title;
      final String body;
      if (daysLeft > 1) {
        title = '${srcType.code} Sınavına $daysLeft Gün Kaldı!';
        body =
            '5 dakikalık Hızlı Test çözüp 60 puan barajını garantile. Bugünkü çalışma serini koru!';
      } else if (daysLeft == 1) {
        title = 'Yarın ${srcType.code} Sınavın Var — Son Tekrar!';
        body =
            'Yanlışlarım desteni ve Tuzak Soruları 10 dakikada gözden geçir, şimdiden başarılar!';
      } else {
        title = '${srcType.code} e-Sınav Hazırlık Zamanı!';
        body =
            'Güncel 40 soruluk MEB e-Sınav simülasyonu seni bekliyor. Bugünkü hedefini tamamla!';
      }

      items.add(
        StudyReminderItem(
          id: _baseNotificationId + i,
          scheduledLocalTime: target,
          daysLeft: daysLeft,
          title: title,
          body: body,
        ),
      );
    }
    return items;
  }

  Future<void> initialize() async {
    if (_initialized || !enablePlatformNotifications || !_isSupportedPlatform) {
      return;
    }
    try {
      if (!_tzInitialized) {
        tz_data.initializeTimeZones();
        _tzInitialized = true;
      }
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      );
      await _plugin.initialize(settings: settings);
      _initialized = true;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[REMINDERS] Initialization skipped/failed: $e');
      }
    }
  }

  Future<bool> requestPermission() async {
    if (!enablePlatformNotifications || !_isSupportedPlatform) return false;
    await initialize();
    if (!_initialized) return false;
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final androidPlugin = _plugin
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>();
        return await androidPlugin?.requestNotificationsPermission() ?? true;
      }
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final iosPlugin = _plugin
            .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin>();
        return await iosPlugin?.requestPermissions(
              alert: true,
              badge: true,
              sound: true,
            ) ??
            false;
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[REMINDERS] Permission request skipped: $e');
      }
    }
    return false;
  }

  Future<int> syncReminders({
    required bool enabled,
    required SrcType srcType,
    required DateTime examDate,
    bool requestPermissionIfNeeded = false,
  }) async {
    if (!enablePlatformNotifications || !_isSupportedPlatform) return 0;
    await initialize();
    if (!_initialized) return 0;

    try {
      await _plugin.cancelAll();
      if (!enabled) return 0;

      if (requestPermissionIfNeeded) {
        final granted = await requestPermission();
        if (!granted) return 0;
      }

      final plan = buildSchedulePlan(srcType: srcType, examDate: examDate);
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          channelDescription: _channelDescription,
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
        iOS: DarwinNotificationDetails(),
      );

      for (final item in plan) {
        final tzDate = tz.TZDateTime.from(
          item.scheduledLocalTime.toUtc(),
          tz.UTC,
        );
        await _plugin.zonedSchedule(
          id: item.id,
          title: item.title,
          body: item.body,
          scheduledDate: tzDate,
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
      return plan.length;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[REMINDERS] Schedule skipped/failed: $e');
      }
      return 0;
    }
  }
}
