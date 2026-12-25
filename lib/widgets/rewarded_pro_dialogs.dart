import 'package:material_ui/material_ui.dart';

import '../screens/paywall_sheet.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';

/// 3-Stage Rewarded Temporary PRO Loop (default 10 min, configurable via Remote Config):
/// 1. [PaywallExitOfferDialog] — Exit-intent downsell when dismissing PaywallSheet
/// 2. [TempProUnlockedDialog] — Celebration dialog confirming 10-min ad-free PRO
/// 3. [TempProExpiredDialog] — "Süren Doldu!" high-intent re-paywall / renew loop
class RewardedProDialogs {
  RewardedProDialogs._();

  /// Shows the exit-intent downsell offer when a free user closes PaywallSheet.
  /// Returns `true` if the user watched the rewarded ad and unlocked Temp PRO.
  static Future<bool> showPaywallExitOffer(
    BuildContext context, {
    required AppController controller,
  }) async {
    if (!controller.canShowPaywallExitOffer) return false;
    await controller.markPaywallExitOfferShown();
    if (!context.mounted) return false;

    final minutes = controller.remoteConfig.rewardedTempProMinutes;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => _PaywallExitOfferDialog(
        controller: controller,
        minutes: minutes,
      ),
    );
    if (result == true && context.mounted) {
      await showTempProUnlocked(context, minutes: minutes);
      return true;
    }
    return false;
  }

  /// Directly triggers Rewarded Video from Home/Profile CTA and celebrates on success.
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
        allowExitOffer: false,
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

class _PaywallExitOfferDialog extends StatefulWidget {
  const _PaywallExitOfferDialog({
    required this.controller,
    required this.minutes,
  });

  final AppController controller;
  final int minutes;

  @override
  State<_PaywallExitOfferDialog> createState() =>
      _PaywallExitOfferDialogState();
}

class _PaywallExitOfferDialogState extends State<_PaywallExitOfferDialog> {
  bool _loading = false;

  Future<void> _watchAd() async {
    setState(() => _loading = true);
    final unlocked = await widget.controller
        .activateTempProViaRewardedAd(placement: 'paywall_exit_offer');
    if (!mounted) return;
    setState(() => _loading = false);
    if (unlocked) {
      Navigator.of(context).pop(true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Ödüllü video şu anda hazır değil. Ana sayfadan tekrar deneyebilirsiniz.',
          ),
        ),
      );
      Navigator.of(context).pop(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      contentPadding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: AppTheme.amber.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Text(
              'SANA ÖZEL ÜCRETSİZ TEKLİF',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: AppTheme.amber,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.emerald.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.card_giftcard_rounded,
              size: 38,
              color: AppTheme.emerald,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            '${widget.minutes} Dakika Reklamsız PRO Dene!',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w900,
              color: AppTheme.textPrimary(context),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '1 kısa video izleyerek ${widget.minutes} dakika boyunca tüm reklamları kaldır, sınırsız 40 soruluk e-Sınav çöz ve tüm çözüm açıklamalarını aç.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              color: AppTheme.textSecondary(context),
              height: 1.45,
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _loading ? null : _watchAd,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.emerald,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              icon: _loading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.play_circle_fill_rounded, size: 20),
              label: Text(
                _loading
                    ? 'Video Yükleniyor...'
                    : '1 Video İzle → ${widget.minutes} Dk PRO Aç',
              ),
            ),
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: _loading ? null : () => Navigator.of(context).pop(false),
            child: const Text('Şimdilik Hayır'),
          ),
        ],
      ),
    );
  }
}
