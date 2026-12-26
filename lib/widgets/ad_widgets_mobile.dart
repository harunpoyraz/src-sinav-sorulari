import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:material_ui/material_ui.dart';

import '../state/app_controller.dart';
import '../theme/app_theme.dart';

/// Anchored Adaptive Banner (bottom-docked under Onboarding tutorial, or
/// top-docked at the top of ExamScreen).
///
/// Automatically hides for PRO / Temp PRO users, reports ILRD (`onPaidEvent`)
/// revenue + winning adapter class name, and notifies [AdMonetizationService]
/// on click/open so returning from an ad never triggers App Open.
class AdaptiveBannerAdSlot extends StatefulWidget {
  const AdaptiveBannerAdSlot({
    super.key,
    required this.controller,
    required this.placement,
    this.isTopDocked = false,
  });

  final AppController controller;
  final String placement;
  final bool isTopDocked;

  @override
  State<AdaptiveBannerAdSlot> createState() => _AdaptiveBannerAdSlotState();
}

class _AdaptiveBannerAdSlotState extends State<AdaptiveBannerAdSlot> {
  BannerAd? _bannerAd;
  bool _loaded = false;
  bool _failed = false;
  bool _requested = false;
  double _reservedHeight = 60;

  bool get _shouldRender =>
      !widget.controller.isPro &&
      widget.controller.ads.enablePlatformSdk &&
      widget.controller.ads.canShowAdaptiveBanner(widget.placement) &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_shouldRender && !_requested) {
      _loadBanner();
    }
  }

  @override
  void didUpdateWidget(covariant AdaptiveBannerAdSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_shouldRender && (_bannerAd != null || _requested)) {
      _disposeBanner();
    } else if (_shouldRender && !_requested) {
      _loadBanner();
    }
  }

  Future<void> _loadBanner() async {
    _requested = true;
    final unitId = widget.controller.ads.units.onboardingAdaptiveBanner;
    if (unitId.isEmpty) {
      if (mounted) setState(() => _failed = true);
      return;
    }

    final width = MediaQuery.sizeOf(context).width.truncate();
    if (width <= 0) return;

    AdSize? adaptiveSize;
    try {
      adaptiveSize =
          await AdSize.getLargeAnchoredAdaptiveBannerAdSize(width);
    } catch (_) {
      adaptiveSize = null;
    }
    final size = adaptiveSize ?? AdSize.banner;
    if (!mounted || !_shouldRender) return;

    setState(() => _reservedHeight = size.height.toDouble());

    final ad = BannerAd(
      adUnitId: unitId,
      size: size,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (loadedAd) {
          if (!mounted || !_shouldRender) {
            loadedAd.dispose();
            return;
          }
          setState(() {
            _bannerAd = loadedAd as BannerAd;
            _loaded = true;
            _failed = false;
          });
        },
        onAdFailedToLoad: (failedAd, error) {
          failedAd.dispose();
          if (kDebugMode) {
            debugPrint(
              '[ADMOB] Adaptive banner failed (${widget.placement}): $error',
            );
          }
          if (mounted) {
            setState(() {
              _bannerAd = null;
              _loaded = false;
              _failed = true;
            });
          }
        },
        onAdClicked: (_) => widget.controller.ads.markExternalAdClicked(),
        onAdOpened: (_) => widget.controller.ads.markExternalAdOpened(),
        onPaidEvent: (ad, valueMicros, precision, currencyCode) {
          widget.controller.ads.recordInlinePaidImpression(
            adFormat: 'adaptive_banner',
            placement: widget.placement,
            value: valueMicros / 1000000.0,
            currencyCode: currencyCode,
            adNetworkClassName:
                ad.responseInfo?.loadedAdapterResponseInfo?.adapterClassName,
          );
        },
      ),
    );

    try {
      await ad.load();
    } catch (_) {
      ad.dispose();
      if (mounted) setState(() => _failed = true);
    }
  }

  void _disposeBanner() {
    _bannerAd?.dispose();
    _bannerAd = null;
    _loaded = false;
    _failed = false;
    _requested = false;
  }

  @override
  void dispose() {
    _disposeBanner();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_shouldRender || _failed) return const SizedBox.shrink();

    final dark = AppTheme.isDark(context);
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context),
        border: widget.isTopDocked
            ? Border(
                bottom: BorderSide(
                  color: AppTheme.borderColor(context),
                  width: 0.8,
                ),
              )
            : Border(
                top: BorderSide(
                  color: AppTheme.borderColor(context),
                  width: 0.8,
                ),
              ),
      ),
      alignment: Alignment.center,
      child: _loaded && _bannerAd != null
          ? SizedBox(
              width: _bannerAd!.size.width.toDouble(),
              height: _bannerAd!.size.height.toDouble(),
              child: AdWidget(ad: _bannerAd!),
            )
          : _AdShimmerBox(
              height: _reservedHeight,
              borderRadius: 0,
              dark: dark,
              label: 'Sponsorlu alan yükleniyor...',
            ),
    );
  }
}

/// Top-Docked Collapsible Banner for the Home screen (`extras: {'collapsible': 'top'}`).
///
/// Supports [revealAdWidget] = false during the Home startup loading screen so
/// the collapsible banner preloads in memory without ever mounting an obscured
/// `AdWidget` underneath an overlay, then appears immediately once revealed.
class HomeTopCollapsibleBannerSlot extends StatefulWidget {
  const HomeTopCollapsibleBannerSlot({
    super.key,
    required this.controller,
    this.placement = 'home_top_collapsible',
    this.revealAdWidget = true,
    this.onAdSettled,
  });

  final AppController controller;
  final String placement;
  final bool revealAdWidget;
  final VoidCallback? onAdSettled;

  @override
  State<HomeTopCollapsibleBannerSlot> createState() =>
      _HomeTopCollapsibleBannerSlotState();
}

class _HomeTopCollapsibleBannerSlotState
    extends State<HomeTopCollapsibleBannerSlot> {
  BannerAd? _bannerAd;
  bool _loaded = false;
  bool _failed = false;
  bool _requested = false;
  bool _settledNotified = false;
  double _reservedHeight = 60;

  bool get _shouldRender =>
      !widget.controller.isPro &&
      widget.controller.ads.enablePlatformSdk &&
      widget.controller.ads.canShowHomeTopCollapsibleBanner &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  void _notifySettled() {
    if (_settledNotified) return;
    _settledNotified = true;
    widget.onAdSettled?.call();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_shouldRender && !_requested) {
      _loadCollapsibleBanner();
    } else if (!_shouldRender) {
      _notifySettled();
    }
  }

  @override
  void didUpdateWidget(covariant HomeTopCollapsibleBannerSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_shouldRender && (_bannerAd != null || _requested)) {
      _disposeBanner();
      _notifySettled();
    } else if (_shouldRender && !_requested) {
      _loadCollapsibleBanner();
    }
  }

  Future<void> _loadCollapsibleBanner() async {
    _requested = true;
    final unitId = widget.controller.ads.units.homeTopCollapsibleBanner;
    if (unitId.isEmpty) {
      if (mounted) setState(() => _failed = true);
      _notifySettled();
      return;
    }

    final width = MediaQuery.sizeOf(context).width.truncate();
    if (width <= 0) {
      _notifySettled();
      return;
    }

    AdSize? adaptiveSize;
    try {
      adaptiveSize =
          await AdSize.getLargeAnchoredAdaptiveBannerAdSize(width);
    } catch (_) {
      adaptiveSize = null;
    }
    final size = adaptiveSize ?? AdSize.banner;
    if (!mounted || !_shouldRender) {
      _notifySettled();
      return;
    }

    setState(() => _reservedHeight = size.height.toDouble());

    final ad = BannerAd(
      adUnitId: unitId,
      size: size,
      request: const AdRequest(extras: {'collapsible': 'top'}),
      listener: BannerAdListener(
        onAdLoaded: (loadedAd) {
          if (!mounted || !_shouldRender) {
            loadedAd.dispose();
            _notifySettled();
            return;
          }
          setState(() {
            _bannerAd = loadedAd as BannerAd;
            _loaded = true;
            _failed = false;
          });
          _notifySettled();
        },
        onAdFailedToLoad: (failedAd, error) {
          failedAd.dispose();
          if (kDebugMode) {
            debugPrint(
              '[ADMOB] Top collapsible banner failed (${widget.placement}): $error',
            );
          }
          if (mounted) {
            setState(() {
              _bannerAd = null;
              _loaded = false;
              _failed = true;
            });
          }
          _notifySettled();
        },
        onAdClicked: (_) => widget.controller.ads.markExternalAdClicked(),
        onAdOpened: (_) => widget.controller.ads.markExternalAdOpened(),
        onPaidEvent: (ad, valueMicros, precision, currencyCode) {
          widget.controller.ads.recordInlinePaidImpression(
            adFormat: 'collapsible_banner',
            placement: widget.placement,
            value: valueMicros / 1000000.0,
            currencyCode: currencyCode,
            adNetworkClassName:
                ad.responseInfo?.loadedAdapterResponseInfo?.adapterClassName,
          );
        },
      ),
    );

    try {
      await ad.load();
    } catch (_) {
      ad.dispose();
      if (mounted) setState(() => _failed = true);
      _notifySettled();
    }
  }

  void _disposeBanner() {
    _bannerAd?.dispose();
    _bannerAd = null;
    _loaded = false;
    _failed = false;
    _requested = false;
  }

  @override
  void dispose() {
    _disposeBanner();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_shouldRender || _failed) return const SizedBox.shrink();

    // While Home startup loading overlay is active, keep the AdWidget unmounted
    // so Open Measurement / AdMob viewability never sees an obscured ad.
    if (!widget.revealAdWidget) {
      return SizedBox(height: _reservedHeight);
    }

    final dark = AppTheme.isDark(context);
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context),
        border: Border(
          bottom: BorderSide(color: AppTheme.borderColor(context), width: 0.8),
        ),
      ),
      alignment: Alignment.center,
      child: _loaded && _bannerAd != null
          ? SizedBox(
              width: _bannerAd!.size.width.toDouble(),
              height: _bannerAd!.size.height.toDouble(),
              child: AdWidget(ad: _bannerAd!),
            )
          : _AdShimmerBox(
              height: _reservedHeight,
              borderRadius: 0,
              dark: dark,
              label: 'Sponsorlu alan yükleniyor...',
            ),
    );
  }
}

/// Preloaded MREC (`AdSize.mediumRectangle`, 300x250) Banner Card.
///
/// Lifecycle:
/// 1. First claims the MREC preloaded on Splash (or preloaded after the previous
///    MREC's `onAdImpression`) for instant zero-latency rendering.
/// 2. If the preload is still in flight, waits briefly to claim it, or falls back
///    to loading a fresh 300x250 `BannerAd` directly.
/// 3. Once displayed (`onAdImpression`), triggers preloading of the NEXT MREC.
/// 4. Guards click/open callbacks so returning from an MREC click never triggers App Open.
class MrecBannerAdSlot extends StatefulWidget {
  const MrecBannerAdSlot({
    super.key,
    required this.controller,
    required this.placement,
    this.margin = const EdgeInsets.symmetric(vertical: 12),
  });

  final AppController controller;
  final String placement;
  final EdgeInsetsGeometry margin;

  @override
  State<MrecBannerAdSlot> createState() => _MrecBannerAdSlotState();
}

class _MrecBannerAdSlotState extends State<MrecBannerAdSlot> {
  BannerAd? _mrecAd;
  bool _claimedFromPool = false;
  bool _loaded = false;
  bool _failed = false;
  bool _requested = false;
  Timer? _poolWaitTimer;

  bool get _shouldRender =>
      !widget.controller.isPro &&
      widget.controller.ads.enablePlatformSdk &&
      widget.controller.ads.canShowMrecPlacement(widget.placement) &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerUpdated);
    if (_shouldRender) {
      _acquireOrLoadMrec();
    }
  }

  @override
  void didUpdateWidget(covariant MrecBannerAdSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_shouldRender && (_mrecAd != null || _requested)) {
      _disposeMrec();
    } else if (_shouldRender && !_requested && _mrecAd == null) {
      _acquireOrLoadMrec();
    }
  }

  void _onControllerUpdated() {
    if (!mounted) return;
    if (!_shouldRender && _mrecAd != null) {
      setState(_disposeMrec);
      return;
    }
    if (_shouldRender && _mrecAd == null && !_loaded && !_failed) {
      final preloaded = widget.controller.ads
          .takePreloadedMrec(placement: widget.placement) as BannerAd?;
      if (preloaded != null) {
        _poolWaitTimer?.cancel();
        _poolWaitTimer = null;
        setState(() {
          _mrecAd = preloaded;
          _claimedFromPool = true;
          _loaded = true;
          _failed = false;
        });
      }
    }
  }

  void _acquireOrLoadMrec() {
    _requested = true;
    final preloaded = widget.controller.ads
        .takePreloadedMrec(placement: widget.placement) as BannerAd?;
    if (preloaded != null) {
      _mrecAd = preloaded;
      _claimedFromPool = true;
      _loaded = true;
      _failed = false;
      return;
    }

    // If Splash/post-impression preload is already in flight, give it a brief
    // moment before issuing a direct fallback load.
    if (widget.controller.ads.isLoadingMrec) {
      _poolWaitTimer?.cancel();
      _poolWaitTimer = Timer(const Duration(milliseconds: 1400), () {
        if (!mounted || _mrecAd != null || !_shouldRender) return;
        _loadDirectFallbackMrec();
      });
      return;
    }

    _loadDirectFallbackMrec();
  }

  Future<void> _loadDirectFallbackMrec() async {
    final unitId = widget.controller.ads.units.mrecBanner;
    if (unitId.isEmpty) {
      if (mounted) setState(() => _failed = true);
      return;
    }

    final ad = BannerAd(
      adUnitId: unitId,
      size: AdSize.mediumRectangle,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (loadedAd) {
          if (!mounted || !_shouldRender || _mrecAd != null) {
            loadedAd.dispose();
            return;
          }
          setState(() {
            _mrecAd = loadedAd as BannerAd;
            _claimedFromPool = false;
            _loaded = true;
            _failed = false;
          });
        },
        onAdFailedToLoad: (failedAd, error) {
          failedAd.dispose();
          if (kDebugMode) {
            debugPrint('[ADMOB] MREC failed (${widget.placement}): $error');
          }
          if (mounted) {
            setState(() {
              _mrecAd = null;
              _loaded = false;
              _failed = true;
            });
          }
        },
        onAdImpression: (_) {
          // Preload the next MREC right after this one is shown!
          widget.controller.ads.preloadNextMrecAfterImpression(
            isPro: widget.controller.isPro,
          );
        },
        onAdClicked: (_) => widget.controller.ads.markExternalAdClicked(),
        onAdOpened: (_) => widget.controller.ads.markExternalAdOpened(),
        onPaidEvent: (ad, valueMicros, precision, currencyCode) {
          widget.controller.ads.recordInlinePaidImpression(
            adFormat: 'mrec_banner',
            placement: widget.placement,
            value: valueMicros / 1000000.0,
            currencyCode: currencyCode,
            adNetworkClassName:
                ad.responseInfo?.loadedAdapterResponseInfo?.adapterClassName,
          );
        },
      ),
    );

    try {
      await ad.load();
    } catch (_) {
      ad.dispose();
      if (mounted) setState(() => _failed = true);
    }
  }

  void _disposeMrec() {
    _poolWaitTimer?.cancel();
    _poolWaitTimer = null;
    final ad = _mrecAd;
    if (ad != null) {
      if (_claimedFromPool) {
        widget.controller.ads.releaseClaimedMrec(ad);
      }
      ad.dispose();
    }
    _mrecAd = null;
    _claimedFromPool = false;
    _loaded = false;
    _failed = false;
    _requested = false;
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerUpdated);
    _disposeMrec();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_shouldRender || _failed) return const SizedBox.shrink();

    final dark = AppTheme.isDark(context);
    return Padding(
      padding: widget.margin,
      child: Center(
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: AppTheme.cardBg(context),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.borderColor(context)),
          ),
          child: _loaded && _mrecAd != null
              ? SizedBox(
                  width: _mrecAd!.size.width.toDouble(),
                  height: _mrecAd!.size.height.toDouble(),
                  child: AdWidget(ad: _mrecAd!),
                )
              : SizedBox(
                  width: 300,
                  height: 250,
                  child: _AdShimmerBox(
                    height: 250,
                    borderRadius: 10,
                    dark: dark,
                    label: 'Sponsorlu alan yükleniyor...',
                  ),
                ),
        ),
      ),
    );
  }
}

class _AdShimmerBox extends StatefulWidget {
  const _AdShimmerBox({
    required this.height,
    required this.borderRadius,
    required this.dark,
    required this.label,
  });

  final double height;
  final double borderRadius;
  final bool dark;
  final String label;

  @override
  State<_AdShimmerBox> createState() => _AdShimmerBoxState();
}

class _AdShimmerBoxState extends State<_AdShimmerBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.dark
        ? const Color(0xFF1F2B42)
        : const Color(0xFFEFF3F8);
    final hi = widget.dark
        ? const Color(0xFF283652)
        : const Color(0xFFE2E8F0);

    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) {
        final color = Color.lerp(base, hi, _pulse.value)!;
        return Container(
          height: widget.height,
          width: double.infinity,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(widget.borderRadius),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          alignment: Alignment.center,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppTheme.emerald.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text(
                  'AD',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.emerald,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.textSecondary(context),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
