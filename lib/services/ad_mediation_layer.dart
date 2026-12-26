import 'package:flutter/foundation.dart';

/// Future-proof Ad Mediation abstraction layer.
///
/// **CURRENT STATE: INACTIVE (`AdMediationMode.admobDirect`, `isEnabled = false`).**
/// Zero third-party mediation SDKs or network calls run until mediation is
/// explicitly enabled in a future release (e.g., AdMob Mediation with
/// AppLovin, Meta Audience Network, Unity Ads, Pangle, Mintegral, Liftoff).
///
/// Architectural hooks prepared today so turning mediation on later requires
/// ZERO UI rewrites:
/// 1. [AdPlacementUnits] separates every placement slot (App Open, Onboarding
///    Adaptive, Home Collapsible, MREC, Interstitial, Rewarded) so mediation
///    groups/waterfalls can use dedicated Ad Unit IDs per placement.
/// 2. [AdMediationAdapter] standardizes consent forwarding (UMP -> child
///    adapters), initialization, and debugger hooks.
/// 3. [AdMediationRegistry] tracks the active network adapter name (`adNetwork`)
///    per ILRD `onPaidEvent` impression for multi-network tROAS reporting.
enum AdMediationMode {
  /// Direct Google AdMob only (CURRENT ACTIVE MODE).
  admobDirect,

  /// Google AdMob Mediation (bidding + waterfall adapters inside GMA SDK).
  admobMediation,

  /// External mediation SDK (e.g., AppLovin MAX / ironSource LevelPlay).
  externalMediation,
}

/// Centralized per-placement Ad Unit registry.
///
/// Today, Adaptive Banner, Collapsible Banner, and MREC cleanly fall back to
/// the verified Banner unit ID. Once mediation groups are created in AdMob
/// Console, each placement can be given its own dedicated unit ID via
/// `--dart-define` without touching any screen or widget.
class AdPlacementUnits {
  const AdPlacementUnits({
    required this.appOpenSplashAndResume,
    required this.onboardingAdaptiveBanner,
    required this.homeTopCollapsibleBanner,
    required this.mrecBanner,
    required this.interstitial,
    required this.rewarded,
  });

  final String appOpenSplashAndResume;
  final String onboardingAdaptiveBanner;
  final String homeTopCollapsibleBanner;
  final String mrecBanner;
  final String interstitial;
  final String rewarded;

  bool get hasAnyUnit =>
      appOpenSplashAndResume.isNotEmpty ||
      onboardingAdaptiveBanner.isNotEmpty ||
      homeTopCollapsibleBanner.isNotEmpty ||
      mrecBanner.isNotEmpty ||
      interstitial.isNotEmpty ||
      rewarded.isNotEmpty;
}

/// Contract for future third-party mediation adapters (currently unused).
abstract class AdMediationAdapter {
  String get networkId;
  String get displayName;

  /// Called once after UMP consent completes if mediation is enabled.
  Future<void> initialize({required bool hasUserConsent});

  /// Propagates updated GDPR / UMP privacy preferences to the partner SDK.
  Future<void> syncConsent({
    required bool hasUserConsent,
    required bool isChildDirected,
  });
}

/// Central registry governing mediation readiness.
///
/// Remains strictly dormant (`isMediationActive == false`) unless explicitly
/// turned on in code AND Remote Config (`mediation_enabled = true`).
class AdMediationRegistry {
  AdMediationRegistry({
    this.mode = AdMediationMode.admobDirect,
    this.enabled = false,
    List<AdMediationAdapter>? adapters,
  }) : _adapters = List<AdMediationAdapter>.from(adapters ?? const []);

  AdMediationMode mode;

  /// Master gate — MUST stay `false` until mediation SDK adapters are added
  /// to `android/app/build.gradle.kts` and linked in AdMob Console.
  bool enabled;

  final List<AdMediationAdapter> _adapters;
  bool _initialized = false;
  final Map<String, String> _adapterStatuses = {};

  bool get isMediationActive =>
      enabled && mode != AdMediationMode.admobDirect;

  bool get isInitialized => _initialized;
  List<AdMediationAdapter> get adapters => List.unmodifiable(_adapters);
  Map<String, String> get adapterStatuses => Map.unmodifiable(_adapterStatuses);

  String get statusLabel {
    if (!isMediationActive) {
      return 'Arabuluculuk: Hazır (Pasif · Direkt AdMob)';
    }
    return 'Arabuluculuk Aktif (${mode.name} · ${_adapters.length} ağ)';
  }

  /// Registers a partner adapter for future activation (no-op at runtime while
  /// [isMediationActive] is false).
  void registerAdapter(AdMediationAdapter adapter) {
    if (_adapters.any((a) => a.networkId == adapter.networkId)) return;
    _adapters.add(adapter);
  }

  /// No-op while [isMediationActive] is false. When activated in the future,
  /// forwards UMP consent and initializes every registered mediation adapter.
  Future<void> initializeIfEnabled({required bool hasUserConsent}) async {
    if (!isMediationActive || _initialized) return;
    _initialized = true;
    for (final adapter in _adapters) {
      try {
        await adapter.initialize(hasUserConsent: hasUserConsent);
        _adapterStatuses[adapter.networkId] = 'ready';
      } catch (e) {
        _adapterStatuses[adapter.networkId] = 'error';
        if (kDebugMode) {
          debugPrint('[MEDIATION] ${adapter.displayName} init failed: $e');
        }
      }
    }
  }

  /// No-op while [isMediationActive] is false. Syncs updated UMP consent flags.
  Future<void> syncConsentIfEnabled({
    required bool hasUserConsent,
    bool isChildDirected = false,
  }) async {
    if (!isMediationActive) return;
    for (final adapter in _adapters) {
      try {
        await adapter.syncConsent(
          hasUserConsent: hasUserConsent,
          isChildDirected: isChildDirected,
        );
      } catch (_) {
        // Keep ad flow resilient if an optional adapter fails consent sync.
      }
    }
  }

  /// Records adapter status map reported by `MobileAds.instance.initialize()`
  /// for debug diagnostics (works passively even before mediation is enabled).
  void recordSdkAdapterStatuses(Map<String, String> statuses) {
    _adapterStatuses
      ..clear()
      ..addAll(statuses);
  }

  /// Normalizes AdMob's Java adapter class name into a compact GA4-safe
  /// network identifier (e.g., `AdMob`, `AppLovin`, `Meta`, `Unity`, `Pangle`).
  static String normalizeNetworkName(String? adapterClassName) {
    if (adapterClassName == null || adapterClassName.trim().isEmpty) {
      return 'AdMob';
    }
    final lower = adapterClassName.toLowerCase();
    // Check partner networks BEFORE 'google' since Google's official mediation
    // adapters share the `com.google.ads.mediation.<partner>` package prefix.
    if (lower.contains('applovin')) return 'AppLovin';
    if (lower.contains('facebook') || lower.contains('meta')) return 'Meta';
    if (lower.contains('unity')) return 'UnityAds';
    if (lower.contains('pangle') || lower.contains('bytedance')) {
      return 'Pangle';
    }
    if (lower.contains('vungle') || lower.contains('liftoff')) return 'Liftoff';
    if (lower.contains('mintegral')) return 'Mintegral';
    if (lower.contains('ironsource')) return 'ironSource';
    if (lower.contains('inmobi')) return 'InMobi';
    if (lower.contains('admob') || lower.contains('google')) return 'AdMob';
    final parts = adapterClassName.split('.');
    return parts.isEmpty ? 'AdMob' : parts.last;
  }
}
