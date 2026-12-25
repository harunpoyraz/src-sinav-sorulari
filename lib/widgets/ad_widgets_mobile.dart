import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:material_ui/material_ui.dart';

import '../state/app_controller.dart';
import '../theme/app_theme.dart';

enum NativeCardSize { compact, medium }

/// Bottom Anchored Adaptive Banner — remotely switchable to Collapsible Banner
/// via Firebase Remote Config (`home_banner_mode`: 0=off, 1=adaptive, 2=collapsible).
///
/// Automatically hides for PRO & Temporary Rewarded PRO users, renders a
/// subtle fixed-height shimmer skeleton while loading (zero layout shift), and
/// reports exact ILRD (`onPaidEvent`) revenue to `RoasAnalyticsService` / Taichi.
class AdaptiveBannerAdSlot extends StatefulWidget {
  const AdaptiveBannerAdSlot({
    super.key,
    required this.controller,
    required this.placement,
  });

  final AppController controller;
  final String placement;

  @override
  State<AdaptiveBannerAdSlot> createState() => _AdaptiveBannerAdSlotState();
}

class _AdaptiveBannerAdSlotState extends State<AdaptiveBannerAdSlot> {
  BannerAd? _bannerAd;
  bool _loaded = false;
  bool _failed = false;
  bool _requested = false;
  bool _isCollapsibleRequest = false;
  double _reservedHeight = 60;

  bool get _shouldRender =>
      !widget.controller.isPro &&
      widget.controller.ads.enablePlatformSdk &&
      widget.controller.ads.canShowMainBanner &&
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
    final unitId = widget.controller.ads.bannerUnitId;
    if (unitId.isEmpty) {
      if (mounted) setState(() => _failed = true);
      return;
    }

    final width = MediaQuery.sizeOf(context).width.truncate();
    if (width <= 0) return;

    AdSize? adaptiveSize;
    try {
      adaptiveSize = await AdSize.getLargeAnchoredAdaptiveBannerAdSize(width);
    } catch (_) {
      adaptiveSize = null;
    }
    final size = adaptiveSize ?? AdSize.banner;
    if (!mounted || !_shouldRender) return;

    setState(() => _reservedHeight = size.height.toDouble());

    final useCollapsible = widget.controller.ads.shouldUseCollapsibleBanner();
    _isCollapsibleRequest = useCollapsible;

    final ad = BannerAd(
      adUnitId: unitId,
      size: size,
      request: useCollapsible
          ? const AdRequest(extras: {'collapsible': 'bottom'})
          : const AdRequest(),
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
            debugPrint('[ADMOB] Banner failed (${widget.placement}): $error');
          }
          if (mounted) {
            setState(() {
              _bannerAd = null;
              _loaded = false;
              _failed = true;
            });
          }
        },
        onPaidEvent: (ad, valueMicros, precision, currencyCode) {
          widget.controller.ads.recordInlinePaidImpression(
            adFormat: _isCollapsibleRequest ? 'collapsible_banner' : 'banner',
            placement: widget.placement,
            value: valueMicros / 1000000.0,
            currencyCode: currencyCode,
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
        border: Border(
          top: BorderSide(color: AppTheme.borderColor(context), width: 0.8),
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

/// Material 3 styled Inline Native Ad Card using AdMob's built-in Native Templates
/// (`TemplateType.small` or `TemplateType.medium`) — styled to blend cleanly with
/// SRC cards, with shimmer loading placeholder and exact ILRD revenue reporting.
class InlineNativeAdCard extends StatefulWidget {
  const InlineNativeAdCard({
    super.key,
    required this.controller,
    required this.placement,
    this.size = NativeCardSize.compact,
    this.margin = const EdgeInsets.symmetric(vertical: 10),
  });

  final AppController controller;
  final String placement;
  final NativeCardSize size;
  final EdgeInsetsGeometry margin;

  @override
  State<InlineNativeAdCard> createState() => _InlineNativeAdCardState();
}

class _InlineNativeAdCardState extends State<InlineNativeAdCard> {
  NativeAd? _nativeAd;
  bool _loaded = false;
  bool _failed = false;
  bool _requested = false;
  bool? _loadedDarkMode;

  bool get _shouldRender =>
      !widget.controller.isPro &&
      widget.controller.ads.enablePlatformSdk &&
      widget.controller.ads.canShowNativePlacement(widget.placement) &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  double get _minHeight => widget.size == NativeCardSize.medium ? 320 : 108;
  double get _maxHeight => widget.size == NativeCardSize.medium ? 360 : 124;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dark = AppTheme.isDark(context);
    if (_shouldRender && (!_requested || _loadedDarkMode != dark)) {
      _disposeNative();
      _loadNative(dark: dark);
    }
  }

  @override
  void didUpdateWidget(covariant InlineNativeAdCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_shouldRender && (_nativeAd != null || _requested)) {
      _disposeNative();
    } else if (_shouldRender && !_requested) {
      _loadNative(dark: AppTheme.isDark(context));
    }
  }

  Future<void> _loadNative({required bool dark}) async {
    _requested = true;
    _loadedDarkMode = dark;
    final unitId = widget.controller.ads.nativeUnitIdFor(widget.placement);
    if (unitId.isEmpty) {
      if (mounted) setState(() => _failed = true);
      return;
    }

    final bgColor = dark ? AppTheme.darkCard : Colors.white;
    final primaryText = dark ? AppTheme.darkInk : AppTheme.ink;
    final secondaryText = dark ? AppTheme.darkMuted : AppTheme.muted;

    final ad = NativeAd(
      adUnitId: unitId,
      request: const AdRequest(),
      nativeTemplateStyle: NativeTemplateStyle(
        templateType: widget.size == NativeCardSize.medium
            ? TemplateType.medium
            : TemplateType.small,
        mainBackgroundColor: bgColor,
        cornerRadius: 14,
        callToActionTextStyle: NativeTemplateTextStyle(
          textColor: Colors.white,
          backgroundColor: AppTheme.emerald,
          style: NativeTemplateFontStyle.bold,
          size: 14,
        ),
        primaryTextStyle: NativeTemplateTextStyle(
          textColor: primaryText,
          backgroundColor: bgColor,
          style: NativeTemplateFontStyle.bold,
          size: 14,
        ),
        secondaryTextStyle: NativeTemplateTextStyle(
          textColor: secondaryText,
          backgroundColor: bgColor,
          style: NativeTemplateFontStyle.normal,
          size: 12,
        ),
        tertiaryTextStyle: NativeTemplateTextStyle(
          textColor: secondaryText,
          backgroundColor: bgColor,
          style: NativeTemplateFontStyle.normal,
          size: 11,
        ),
      ),
      listener: NativeAdListener(
        onAdLoaded: (loadedAd) {
          if (!mounted || !_shouldRender) {
            loadedAd.dispose();
            return;
          }
          setState(() {
            _nativeAd = loadedAd as NativeAd;
            _loaded = true;
            _failed = false;
          });
        },
        onAdFailedToLoad: (failedAd, error) {
          failedAd.dispose();
          if (kDebugMode) {
            debugPrint('[ADMOB] Native failed (${widget.placement}): $error');
          }
          if (mounted) {
            setState(() {
              _nativeAd = null;
              _loaded = false;
              _failed = true;
            });
          }
        },
        onPaidEvent: (ad, valueMicros, precision, currencyCode) {
          widget.controller.ads.recordInlinePaidImpression(
            adFormat: 'native_${widget.size.name}',
            placement: widget.placement,
            value: valueMicros / 1000000.0,
            currencyCode: currencyCode,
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

  void _disposeNative() {
    _nativeAd?.dispose();
    _nativeAd = null;
    _loaded = false;
    _failed = false;
    _requested = false;
  }

  @override
  void dispose() {
    _disposeNative();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_shouldRender || _failed) return const SizedBox.shrink();

    final dark = AppTheme.isDark(context);
    return Padding(
      padding: widget.margin,
      child: Container(
        decoration: BoxDecoration(
          color: AppTheme.cardBg(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.borderColor(context)),
        ),
        clipBehavior: Clip.antiAlias,
        child: _loaded && _nativeAd != null
            ? ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: double.infinity,
                  minHeight: _minHeight,
                  maxHeight: _maxHeight,
                ),
                child: AdWidget(ad: _nativeAd!),
              )
            : _AdShimmerBox(
                height: _minHeight,
                borderRadius: 16,
                dark: dark,
                label: 'Önerilen içerik yükleniyor...',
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
          alignment: Alignment.centerLeft,
          child: Row(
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
              Expanded(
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
