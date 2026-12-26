import 'package:material_ui/material_ui.dart';

import '../screens/paywall_sheet.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';

/// Rewarded Temporary PRO dialogs (default 10 min, triggered only when the user
/// opts in from Home's subtle option row — never forced as an exit popup):
/// 1. [showTempProUnlocked] — Confirmation dialog after watching a rewarded ad
/// 2. [showTempProExpired] — "Süren Doldu!" renew / PRO dialog
class RewardedProDialogs {
  RewardedProDialogs._();

  /// Directly triggers Rewarded Video from Home's subtle option and celebrates on success.
  static Future<bool> runDirectTempProUnlock(
    BuildContext context, {
    required AppController controller,
    required String placement,
  }) async {
    final minutes = controller.remoteConfig.rewardedTempProMinutes;
    final unlocked =
        await controller.activateTempProViaRewardedAd(placement: placement);
    if (!context.mounted) return false;
    if (unlocked) {
      await showTempProUnlocked(context, minutes: minutes);
      return true;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Ödüllü video şu anda yükleniyor. Birkaç saniye sonra tekrar deneyebilir veya SRC PRO\'ya geçebilirsiniz.',
        ),
      ),
    );
    return false;
  }

  /// Celebration confirmation dialog once Temp PRO is granted.
  static Future<void> showTempProUnlocked(
    BuildContext context, {
    required int minutes,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        contentPadding: const EdgeInsets.fromLTRB(22, 24, 22, 18),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.emerald.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.workspace_premium_rounded,
                size: 40,
                color: AppTheme.emerald,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Tebrikler! $minutes Dk PRO Aktif',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w900,
                color: AppTheme.textPrimary(ctx),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Önümüzdeki $minutes dakika boyunca tüm reklamlar kapatıldı; sınırsız 40 soruluk e-Sınav ve tüm çözüm açıklamaları açık!',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                color: AppTheme.textSecondary(ctx),
                height: 1.45,
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.emerald,
                ),
                child: const Text('Çalışmaya Başla'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// "Time's Up!" high-intent dialog shown once the Temp PRO window expires.
  static Future<void> showTempProExpired(
    BuildContext context, {
    required AppController controller,
  }) async {
    await controller.markTempProExpiredNotified();
    if (!context.mounted) return;
    final minutes = controller.remoteConfig.rewardedTempProMinutes;
    final canWatchAgain = controller.ads.isTempProRewardFeatureEnabled;

    final action = await showDialog<String>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        contentPadding: const EdgeInsets.fromLTRB(22, 24, 22, 18),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.amber.withValues(alpha: 0.16),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.timer_off_rounded,
                size: 38,
                color: AppTheme.amber,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Ücretsiz PRO Süren Doldu!',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w900,
                color: AppTheme.textPrimary(ctx),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Reklamsız ve sınırsız 40 soruluk e-Sınav deneyimine kesintisiz devam etmek ister misin?',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                color: AppTheme.textSecondary(ctx),
                height: 1.45,
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () => Navigator.of(ctx).pop('buy_pro'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.emerald,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                icon: const Icon(Icons.workspace_premium_rounded, size: 20),
                label: const Text('Kalıcı SRC PRO\'ya Geç'),
              ),
            ),
            if (canWatchAgain) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.of(ctx).pop('watch_ad'),
                  icon: const Icon(
                    Icons.play_circle_fill_rounded,
                    color: AppTheme.amber,
                    size: 20,
                  ),
                  label: Text('1 Video İzle (+$minutes Dk Daha)'),
                ),
              ),
            ],
            const SizedBox(height: 6),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('dismiss'),
              child: const Text('Ücretsiz Devam Et'),
            ),
          ],
        ),
      ),
    );

    if (!context.mounted) return;
    if (action == 'buy_pro') {
      await PaywallSheet.show(
        context,
        controller: controller,
        triggerScreen: 'temp_pro_expired',
      );
    } else if (action == 'watch_ad') {
      await runDirectTempProUnlock(
        context,
        controller: controller,
        placement: 'temp_pro_expired_renew',
      );
    }
  }
}
