import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../models/src_models.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/rewarded_pro_dialogs.dart';

class PaywallSheet extends StatefulWidget {
  const PaywallSheet({
    super.key,
    required this.controller,
    required this.triggerScreen,
    this.headline,
    this.rewardedFallbackLabel,
    this.onRewardedFallback,
  });

  final AppController controller;
  final String triggerScreen;
  final String? headline;
  final String? rewardedFallbackLabel;
  final Future<bool> Function()? onRewardedFallback;

  static Future<bool> show(
    BuildContext context, {
    required AppController controller,
    required String triggerScreen,
    String? headline,
    String? rewardedFallbackLabel,
    Future<bool> Function()? onRewardedFallback,
    bool allowExitOffer = false,
  }) async {
    await controller.logPaywallViewed(triggerScreen);
    if (!context.mounted) return false;
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => PaywallSheet(
        controller: controller,
        triggerScreen: triggerScreen,
        headline: headline,
        rewardedFallbackLabel: rewardedFallbackLabel,
        onRewardedFallback: onRewardedFallback,
      ),
    );
    final unlocked = result ?? false;
    if (!unlocked &&
        allowExitOffer &&
        context.mounted &&
        controller.canShowPaywallExitOffer) {
      final unlockedViaOffer = await RewardedProDialogs.showPaywallExitOffer(
        context,
        controller: controller,
      );
      return unlockedViaOffer;
    }
    return unlocked;
  }

  @override
  State<PaywallSheet> createState() => _PaywallSheetState();
}

class _PaywallSheetState extends State<PaywallSheet> {
  late List<PaywallPackage> _packages;
  late String _selectedPackageId;
  bool _processing = false;

  @override
  void initState() {
    super.initState();
    _packages = widget.controller.subscriptions
        .packagesForVariant(widget.controller.abPaywallVariant);
    _selectedPackageId = _packages
        .firstWhere((p) => p.isRecommended, orElse: () => _packages.first)
        .id;
  }

  PaywallPackage get _selectedPackage =>
      _packages.firstWhere((p) => p.id == _selectedPackageId);

  Future<void> _handlePurchase() async {
    setState(() => _processing = true);
    final outcome = await widget.controller.purchasePro(
      package: _selectedPackage,
      triggerScreen: widget.triggerScreen,
    );
    if (!mounted) return;
    setState(() => _processing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(outcome.message),
        backgroundColor: outcome.success
            ? AppTheme.emerald
            : (outcome.isPending ? AppTheme.amber : AppTheme.danger),
      ),
    );
    if (outcome.success) {
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _handleRestore() async {
    setState(() => _processing = true);
    final outcome = await widget.controller.restorePurchases();
    if (!mounted) return;
    setState(() => _processing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(outcome.message),
        backgroundColor: outcome.success ? AppTheme.emerald : AppTheme.navy,
      ),
    );
    if (outcome.success && widget.controller.hasPermanentPro) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final days = widget.controller.daysUntilExam;
    final srcCode = widget.controller.selectedSrcType.code;
    final showMatrix =
        widget.controller.remoteConfig.paywallShowComparisonMatrix;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.92,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: AppTheme.border,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.amberSoft,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: AppTheme.amber.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.workspace_premium_rounded,
                                size: 16,
                                color: AppTheme.amber,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'SRC PRO · SINAVA $days GÜN',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.amber,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: _processing
                              ? null
                              : () => Navigator.of(context).pop(false),
                          icon: const Icon(
                            Icons.close_rounded,
                            color: AppTheme.ink,
                          ),
                          tooltip: 'Kapat',
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      widget.headline ??
                          'Tekrar Sınav Harcı Yakma — $srcCode Sınavını İlk Seferde Geç!',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.ink,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'SRC PRO ile doğrulanmış ${widget.controller.repository.allQuestions.length} soru arşivi, sıfır hatalı çözüm açıklamaları, görsel ADR/trafik levhaları ve reklamsız çalışma deneyimi ile 60 puan barajını güvenle aş.',
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: AppTheme.muted,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (showMatrix)
                      _ComparisonMatrix(
                        totalQuestions:
                            widget.controller.repository.allQuestions.length,
                      )
                    else ...[
                      const _FeatureRow(
                        icon: Icons.all_inclusive_rounded,
                        text: 'Sınırsız 40 soruluk MEB e-Sınav simülasyonu',
                      ),
                      const _FeatureRow(
                        icon: Icons.fact_check_rounded,
                        text:
                            'Tüm soruların adım adım doğrulanmış çözüm açıklamaları',
                      ),
                      _FeatureRow(
                        icon: Icons.replay_circle_filled_rounded,
                        text:
                            '"Sadece Yanlışlarım" akıllı tekrar ve ${widget.controller.repository.allQuestions.where((q) => q.isTrap).length} Tuzak Soru modu',
                      ),
                      const _FeatureRow(
                        icon: Icons.block_rounded,
                        text:
                            'PRO ile reklamları tamamen kaldır · SRC 1-5 (ADR) & Kurye',
                      ),
                    ],
                    const SizedBox(height: 16),
                    ..._packages.map((pkg) {
                      final selected = pkg.id == _selectedPackageId;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: InkWell(
                          onTap: _processing
                              ? null
                              : () =>
                                  setState(() => _selectedPackageId = pkg.id),
                          borderRadius: BorderRadius.circular(16),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: selected
                                  ? AppTheme.navy.withValues(alpha: 0.05)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color:
                                    selected ? AppTheme.navy : AppTheme.border,
                                width: selected ? 2.2 : 1.2,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (pkg.badge != null) ...[
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: pkg.isRecommended
                                          ? AppTheme.emerald
                                          : AppTheme.navy,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      pkg.badge!,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                ],
                                Row(
                                  children: [
                                    Icon(
                                      selected
                                          ? Icons.radio_button_checked_rounded
                                          : Icons.radio_button_off_rounded,
                                      color: selected
                                          ? AppTheme.navy
                                          : AppTheme.muted,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            pkg.title,
                                            style: const TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w800,
                                              color: AppTheme.ink,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            pkg.subtitle,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: AppTheme.muted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          pkg.formattedPrice,
                                          style: const TextStyle(
                                            fontSize: 17,
                                            fontWeight: FontWeight.w900,
                                            color: AppTheme.navy,
                                          ),
                                        ),
                                        Text(
                                          pkg.periodLabel,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: AppTheme.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                    const SizedBox(height: 8),
                    ElevatedButton(
                      onPressed: _processing ? null : _handlePurchase,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.emerald,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                      child: _processing
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              '${_selectedPackage.title} Al · ${_selectedPackage.formattedPrice}',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                    ),
                    if (widget.rewardedFallbackLabel != null &&
                        widget.onRewardedFallback != null) ...[
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: _processing
                            ? null
                            : () async {
                                setState(() => _processing = true);
                                final earned =
                                    await widget.onRewardedFallback!();
                                if (!context.mounted) return;
                                setState(() => _processing = false);
                                if (earned) {
                                  Navigator.of(context).pop(true);
                                } else {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Ödüllü video şu anda hazır değil. Lütfen tekrar deneyin veya SRC PRO ile devam edin.',
                                      ),
                                    ),
                                  );
                                }
                              },
                        icon: const Icon(
                          Icons.play_circle_fill_rounded,
                          color: AppTheme.amber,
                        ),
                        label: Text(widget.rewardedFallbackLabel!),
                      ),
                    ],
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: _processing ? null : _handleRestore,
                      style: TextButton.styleFrom(
                        foregroundColor: AppTheme.navy,
                      ),
                      icon: const Icon(Icons.restore_rounded, size: 17),
                      label: const Text(
                        'Önceki Satın Almaları Geri Yükle',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      () {
                        final store =
                            defaultTargetPlatform == TargetPlatform.iOS
                                ? 'App Store'
                                : 'Google Play';
                        final isSim = widget.controller.subscriptions
                                .isSimulatorFallbackEnabled &&
                            !widget.controller.subscriptions
                                .isLiveStoreAvailable;
                        return isSim
                            ? 'Debug test modu: Release sürümde yalnızca $store Faturalandırma aktiftir. Haftalık abonelik otomatik yenilenir; $store ayarlarından dilediğin zaman iptal edebilirsin. Resmi MEB uygulaması değildir.'
                            : 'Ödemeler $store Faturalandırma güvencesiyle işlenir. Haftalık abonelik dönem sonunda otomatik yenilenir; $store ayarlarından dilediğin zaman iptal edebilirsin. Resmi MEB uygulaması değildir.';
                      }(),
                      textAlign: TextAlign.center,
                      style:
                          const TextStyle(fontSize: 11, color: AppTheme.muted),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// High-converting PRO vs Ücretsiz comparison matrix inspired by Lite Media's
/// `activity_subscription.xml` paywall layout.
class _ComparisonMatrix extends StatelessWidget {
  const _ComparisonMatrix({required this.totalQuestions});

  final int totalQuestions;

  @override
  Widget build(BuildContext context) {
    final rows = [
      (
        icon: Icons.library_books_rounded,
        label: '$totalQuestions+ SRC 1-5 & Kurye Sorusu',
        proText: null,
        freeIncluded: true,
        freeText: null,
      ),
      (
        icon: Icons.all_inclusive_rounded,
        label: '40 Soruluk MEB e-Sınav',
        proText: 'Sınırsız',
        freeIncluded: false,
        freeText: '2 / gün',
      ),
      (
        icon: Icons.fact_check_rounded,
        label: 'Tüm Çözüm Açıklamaları',
        proText: null,
        freeIncluded: false,
        freeText: 'İlk 3',
      ),
      (
        icon: Icons.block_rounded,
        label: 'Tamamen Reklamsız Deneyim',
        proText: null,
        freeIncluded: false,
        freeText: null,
      ),
    ];

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      decoration: BoxDecoration(
        color: AppTheme.canvas,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        children: [
          const Row(
            children: [
              Expanded(
                child: Text(
                  'ÖZELLİKLER',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.muted,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              SizedBox(
                width: 66,
                child: Text(
                  'PRO',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    color: AppTheme.emerald,
                  ),
                ),
              ),
              SizedBox(
                width: 66,
                child: Text(
                  'ÜCRETSİZ',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.muted,
                  ),
                ),
              ),
            ],
          ),
          const Divider(height: 14, color: AppTheme.border),
          ...rows.map((row) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: Row(
                children: [
                  Icon(row.icon, size: 17, color: AppTheme.navy),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      row.label,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.ink,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 66,
                    child: row.proText != null
                        ? Text(
                            row.proText!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w900,
                              color: AppTheme.emerald,
                            ),
                          )
                        : const Icon(
                            Icons.check_circle_rounded,
                            size: 19,
                            color: AppTheme.emerald,
                          ),
                  ),
                  SizedBox(
                    width: 66,
                    child: row.freeText != null
                        ? Text(
                            row.freeText!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.muted,
                            ),
                          )
                        : Icon(
                            row.freeIncluded
                                ? Icons.check_circle_rounded
                                : Icons.remove_rounded,
                            size: 19,
                            color: row.freeIncluded
                                ? AppTheme.emerald
                                : AppTheme.muted,
                          ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}

class _FeatureRow extends StatelessWidget {
  const _FeatureRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: AppTheme.emerald),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
