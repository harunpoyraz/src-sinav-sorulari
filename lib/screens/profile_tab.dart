import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../models/src_models.dart';
import '../services/firebase_bootstrap.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/rewarded_pro_dialogs.dart';
import 'paywall_sheet.dart';

class ProfileTab extends StatelessWidget {
  const ProfileTab({super.key, required this.controller});

  final AppController controller;

  Future<void> _pickExamDate(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: controller.examDate.isBefore(now) ? now : controller.examDate,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked != null) {
      await controller.setExamDate(picked);
    }
  }

  Future<void> _showReviewerAccessDialog(BuildContext context) async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _ReviewerAccessDialog(controller: controller),
    );
    if (!context.mounted || result == null) return;
    if (result == 'activated') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppTheme.emerald,
          content: Text('SRC PRO (İnceleme Erişimi) aktif edildi.'),
        ),
      );
    } else if (result == 'deactivated') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('İnceleme PRO oturumu kapatıldı.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final history = controller.examHistory;
    final passedCount = history.where((e) => e.passed).length;
    final logs = controller.analytics.recentLogs;
    final totalQuestionsInArchive = controller.repository.allQuestions.length;
    final tempRemMinutes =
        (controller.tempProRemaining.inSeconds / 60).ceil().clamp(1, 999);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        // Pro Status Card
        Card(
          color: controller.isPro
              ? (AppTheme.isDark(context)
                  ? AppTheme.emerald.withValues(alpha: 0.2)
                  : AppTheme.emeraldSoft)
              : AppTheme.navy,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      controller.isTempProActive
                          ? Icons.timer_rounded
                          : Icons.workspace_premium_rounded,
                      color: controller.isPro ? AppTheme.emerald : AppTheme.amber,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      controller.hasPermanentPro
                          ? 'SRC PRO Aktif'
                          : controller.isTempProActive
                              ? 'Geçici PRO Aktif ($tempRemMinutes dk kaldı)'
                              : 'SRC PRO\'ya Geç',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: controller.isPro
                            ? AppTheme.textPrimary(context)
                            : Colors.white,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  controller.hasPermanentPro
                      ? 'Sınırsız 40 soruluk e-Sınav, $totalQuestionsInArchive doğrulanmış soru arşivi ve PRO reklamsız deneyim aktif.'
                      : controller.isTempProActive
                          ? 'Ödüllü video ile açılan reklamsız & sınırsız deneme süren devam ediyor. Kalıcı PRO\'ya geçerek tüm reklamları kalıcı olarak kapatabilirsin.'
                          : 'PRO ile reklamları kaldır; $totalQuestionsInArchive doğrulanmış soru, sınırsız e-Sınav simülasyonu ve tüm çözüm açıklamalarını aç.',
                  style: TextStyle(
                    fontSize: 13,
                    color: controller.isPro
                        ? AppTheme.textSecondary(context)
                        : Colors.white70,
                  ),
                ),
                if (!controller.hasPermanentPro) ...[
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () => PaywallSheet.show(
                        context,
                        controller: controller,
                        triggerScreen: 'profile_pro_card',
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.emerald,
                      ),
                      child: Text(
                        controller.isTempProActive
                            ? 'Kalıcı SRC PRO\'ya Geç'
                            : 'Paketleri İncele',
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        // Appearance, Accessibility & Study Settings
        Card(
          child: Column(
            children: [
              SwitchListTile(
                secondary: Icon(
                  controller.isDarkMode
                      ? Icons.dark_mode_rounded
                      : Icons.light_mode_rounded,
                  color: AppTheme.amber,
                ),
                title: Text(
                  'Gece Modu (Koyu Tema)',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary(context),
                  ),
                ),
                subtitle: Text(
                  'Gece sürüş/mola arası göz yormayan tema',
                  style: TextStyle(color: AppTheme.textSecondary(context)),
                ),
                value: controller.isDarkMode,
                onChanged: (_) => controller.toggleDarkMode(),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.format_size_rounded,
                    color: AppTheme.emerald),
                title: Text(
                  'Yazı Boyutu',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary(context),
                  ),
                ),
                subtitle: Text(
                  'Ölçek: %${(controller.fontScale * 100).round()}',
                  style: TextStyle(color: AppTheme.textSecondary(context)),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      onPressed: controller.fontScale <= 0.91
                          ? null
                          : () => controller.adjustFontScale(-0.1),
                      icon: const Icon(Icons.remove_circle_outline_rounded),
                      tooltip: 'Yazıyı Küçült',
                    ),
                    IconButton(
                      onPressed: controller.fontScale >= 1.29
                          ? null
                          : () => controller.adjustFontScale(0.1),
                      icon: const Icon(Icons.add_circle_outline_rounded),
                      tooltip: 'Yazıyı Büyüt',
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: Icon(
                  Icons.event_rounded,
                  color: AppTheme.isDark(context)
                      ? const Color(0xFF60A5FA)
                      : AppTheme.navy,
                ),
                title: Text(
                  'Hedef Sınav Tarihi',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary(context),
                  ),
                ),
                subtitle: Text(
                  '${controller.examDate.day.toString().padLeft(2, '0')}.${controller.examDate.month.toString().padLeft(2, '0')}.${controller.examDate.year} (${controller.daysUntilExam} gün kaldı)',
                  style: TextStyle(color: AppTheme.textSecondary(context)),
                ),
                trailing: const Text(
                  'Değiştir',
                  style: TextStyle(
                    color: AppTheme.emerald,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                onTap: () => _pickExamDate(context),
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary: Icon(
                  controller.dailyRemindersEnabled
                      ? Icons.notifications_active_rounded
                      : Icons.notifications_off_outlined,
                  color: controller.dailyRemindersEnabled
                      ? AppTheme.emerald
                      : AppTheme.textSecondary(context),
                ),
                title: Text(
                  'Günlük Sınav Hatırlatıcısı (20:00)',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary(context),
                  ),
                ),
                subtitle: Text(
                  controller.dailyRemindersEnabled
                      ? '${controller.selectedSrcType.code} geri sayım & 5 dk test hatırlatması aktif'
                      : 'Kapalı — sınav tarihine geri sayım bildirimi al',
                  style: TextStyle(color: AppTheme.textSecondary(context)),
                ),
                value: controller.dailyRemindersEnabled,
                onChanged: (v) => controller.setDailyRemindersEnabled(v),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.restore_rounded,
                    color: AppTheme.emerald),
                title: Text(
                  'Satın Almaları Geri Yükle',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary(context),
                  ),
                ),
                subtitle: Text(
                  controller.subscriptions.storeStatusLabel,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.textSecondary(context),
                  ),
                ),
                onTap: () async {
                  final outcome = await controller.restorePurchases();
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(outcome.message)),
                  );
                },
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(
                  Icons.vpn_key_outlined,
                  color: AppTheme.emerald,
                ),
                title: Text(
                  'Erişim Kodu',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary(context),
                  ),
                ),
                subtitle: Text(
                  controller.isReviewerProSession
                      ? 'Özel erişim oturumu aktif (kapatmak için dokunun)'
                      : 'Kurs / inceleme erişim kodunuz varsa girin',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.textSecondary(context),
                  ),
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _showReviewerAccessDialog(context),
              ),
              if (controller.ads.isPrivacyOptionsRequired) ...[
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(
                    Icons.privacy_tip_outlined,
                    color: AppTheme.emerald,
                  ),
                  title: Text(
                    'Gizlilik ve Reklam Tercihleri',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary(context),
                    ),
                  ),
                  subtitle: Text(
                    'Google UMP reklam kişiselleştirme ayarlarını yönet',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSecondary(context),
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => controller.ads.showPrivacyOptionsForm(),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        // Exam History Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Geçmiş Denemelerim (${history.length})',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                        color: AppTheme.textPrimary(context),
                      ),
                    ),
                    Text(
                      '$passedCount Geçti',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                        color: AppTheme.emerald,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (history.isEmpty)
                  Text(
                    'Henüz tamamladığın bir deneme yok. Ana sayfadan ilk 40 soruluk e-Sınavını veya 10 soruluk Hızlı Testi çöz!',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppTheme.textSecondary(context),
                    ),
                  )
                else
                  ...history.take(8).map((item) {
                    final srcType = SrcType.fromKey(item.srcTypeKey);
                    final scoreStr =
                        item.score.toStringAsFixed(1).replaceAll('.', ',');
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.softSurface(context),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            item.passed
                                ? Icons.check_circle_rounded
                                : Icons.cancel_rounded,
                            color: item.passed
                                ? AppTheme.emerald
                                : AppTheme.danger,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${srcType.code} · ${item.correctCount}/${item.totalQuestions} Doğru',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5,
                                    color: AppTheme.textPrimary(context),
                                  ),
                                ),
                                Text(
                                  item.passed ? '60 Puan Barajı Geçildi' : 'Baraj Altı',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: AppTheme.textSecondary(context),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            '$scoreStr P',
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 15,
                              color: item.passed
                                  ? AppTheme.emerald
                                  : AppTheme.danger,
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        // Mandatory Google Play Government Affiliations Disclaimer
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.info_outline_rounded,
                        size: 19, color: AppTheme.textPrimary(context)),
                    const SizedBox(width: 8),
                    Text(
                      'Resmi Kurum Feragatnamesi',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14.5,
                        color: AppTheme.textPrimary(context),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Bu uygulama Millî Eğitim Bakanlığı (MEB), Ulaştırma ve Altyapı Bakanlığı (UAB) veya herhangi bir resmi devlet kurumu ile bağlantılı değildir; SRC 1-5 ve SRC Kurye sınavlarına hazırlık amacıyla geliştirilmiş bağımsız bir eğitim aracıdır.\n\nResmi mevzuat ve sınav takvimi kaynakları: meb.gov.tr ve uab.gov.tr',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppTheme.textSecondary(context),
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (kDebugMode && controller.isDebugOverridesEnabled) ...[
          const SizedBox(height: 14),
          // Developer ROAS & tROAS Analytics Inspector (Debug builds only)
          Card(
            child: ExpansionTile(
              leading:
                  const Icon(Icons.analytics_outlined, color: AppTheme.amber),
              title: const Text(
                'ROAS & tROAS Analitik Kontrol Paneli',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
              ),
              subtitle: Text(
                'A/B Paywall Varyantı: ${controller.abPaywallVariant} · ${logs.length} canlı olay',
                style: const TextStyle(fontSize: 12),
              ),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: AppTheme.softSurface(context),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Firebase: ${FirebaseBootstrap.isReady ? "Canlı Bağlı" : FirebaseBootstrap.statusDetail}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: FirebaseBootstrap.isReady
                              ? AppTheme.emerald
                              : AppTheme.textPrimary(context),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Faturalandırma: ${controller.subscriptions.storeStatusLabel}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: controller.subscriptions.isLiveStoreAvailable
                              ? AppTheme.emerald
                              : AppTheme.textSecondary(context),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'AdMob: ${controller.ads.adStatusLabel}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: controller.ads.adsEnabled
                              ? AppTheme.emerald
                              : AppTheme.textSecondary(context),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Remote Config: ${controller.remoteConfig.isRemoteSynced ? "Canlı" : "Varsayılan"} · '
                        'Banner: ${controller.remoteConfig.bannerModeLabel} · '
                        'Geçici PRO: ${controller.remoteConfig.rewardedTempProMinutes} dk',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.textSecondary(context),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        controller.ads.mediation.statusLabel,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.textSecondary(context),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Taichi tROAS: ${controller.analytics.taichiAccumulatedRevenueNative.toStringAsFixed(4)} '
                        '${controller.analytics.taichiCurrencyCode} '
                        '(~\$${controller.analytics.taichiAccumulatedRevenueUsd.toStringAsFixed(4)} / '
                        '\$${controller.remoteConfig.taichiRevenueThresholdUsd.toStringAsFixed(2)}) · '
                        '${controller.analytics.taichiAdImpressionCount}/${controller.remoteConfig.taichiAdCountThreshold} reklam',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.textSecondary(context),
                        ),
                      ),
                    ],
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: () =>
                          controller.setDebugPro(!controller.hasPermanentPro),
                      child: Text(
                        controller.hasPermanentPro
                            ? 'Test: Free Moda Dön'
                            : 'Test: Pro Aktif Et',
                      ),
                    ),
                    OutlinedButton(
                      onPressed: () => controller.toggleDebugAbVariant(),
                      child: Text(
                        'Paywall A/B Değiştir (${controller.abPaywallVariant})',
                      ),
                    ),
                    OutlinedButton(
                      onPressed: () async {
                        await controller.grantTempProDuration(
                          Duration(
                            minutes:
                                controller.remoteConfig.rewardedTempProMinutes,
                          ),
                          sourcePlacement: 'debug_panel',
                        );
                        if (!context.mounted) return;
                        await RewardedProDialogs.showTempProUnlocked(
                          context,
                          minutes:
                              controller.remoteConfig.rewardedTempProMinutes,
                        );
                      },
                      child: Text(
                        'Test: ${controller.remoteConfig.rewardedTempProMinutes} Dk Geçici PRO',
                      ),
                    ),
                    OutlinedButton(
                      onPressed: () =>
                          controller.ads.debugTestEeaConsentForm(),
                      child: const Text('Test: GDPR (UMP) Formu'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (logs.isEmpty)
                  Text(
                    'Henüz kaydedilmiş ROAS olayı yok.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSecondary(context),
                    ),
                  )
                else
                  ...logs.take(10).map(
                        (e) => Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppTheme.softSurface(context),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${e.name}  ${e.params}',
                            style: TextStyle(
                              fontSize: 11,
                              fontFamily: 'monospace',
                              color: AppTheme.textPrimary(context),
                            ),
                          ),
                        ),
                      ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        Center(
          child: Text(
            'Sürüm ${AppController.appVersionLabel}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppTheme.textSecondary(context),
            ),
          ),
        ),
      ],
    );
  }
}

class _ReviewerAccessDialog extends StatefulWidget {
  const _ReviewerAccessDialog({required this.controller});

  final AppController controller;

  @override
  State<_ReviewerAccessDialog> createState() => _ReviewerAccessDialogState();
}

class _ReviewerAccessDialogState extends State<_ReviewerAccessDialog> {
  final TextEditingController _textController = TextEditingController();
  String? _errorText;

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.controller.isReviewerProSession;
    return AlertDialog(
      title: const Text('İnceleme Erişimi / Reviewer Access'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            active
                ? 'İnceleme PRO oturumu aktif. Standart ücretsiz moda dönebilirsiniz.'
                : 'Mağaza inceleme ekibi için verilen erişim kodunu girin:',
            style: const TextStyle(fontSize: 13),
          ),
          if (!active) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _textController,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: 'Erişim Kodu / Access Code',
                errorText: _errorText,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Vazgeç'),
        ),
        if (active)
          ElevatedButton(
            onPressed: () async {
              await widget.controller.deactivateReviewerPro();
              if (!context.mounted) return;
              Navigator.of(context).pop('deactivated');
            },
            child: const Text('Oturumu Kapat'),
          )
        else
          ElevatedButton(
            onPressed: () async {
              final ok =
                  await widget.controller.activateReviewerPro(_textController.text);
              if (!context.mounted) return;
              if (ok) {
                Navigator.of(context).pop('activated');
              } else {
                setState(() {
                  _errorText = 'Geçersiz kod / Invalid code';
                });
              }
            },
            child: const Text('Doğrula'),
          ),
      ],
    );
  }
}
