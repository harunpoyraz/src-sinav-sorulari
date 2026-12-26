import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/ad_widgets.dart';
import '../widgets/rewarded_pro_dialogs.dart';
import 'home_tab.dart';
import 'mistakes_tab.dart';
import 'paywall_sheet.dart';
import 'profile_tab.dart';
import 'summaries_tab.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key, required this.controller});

  final AppController controller;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> with RouteAware {
  int _tabIndex = 0;
  int _summariesInitialSubTab = 0;
  bool _showingExpiredDialog = false;

  // Lazy IndexedStack keeps every visited tab (and its loaded Collapsible/MREC
  // ads + scroll position) alive so returning to Home resumes in 0ms without
  // re-requesting ads, while unvisited tabs never steal preloaded MRECs early.
  final Set<int> _visitedTabs = {0};

  // Tracks whether MainShell is the active top route (false while ExamScreen or
  // ExamResultScreen is pushed above it) so Home's Collapsible Banner stays
  // safely Offstage without bleeding corners into ExamResultScreen.
  bool _isMainRouteTop = true;
  bool _routeSubscribed = false;

  // Brief Home startup loading gate so the Top Collapsible Banner finishes
  // loading before the user sees Home (never obscures a mounted AdWidget).
  bool _homeLoadingGateActive = false;
  bool _minGateElapsed = false;
  bool _collapsibleSettled = false;
  Timer? _minGateTimer;
  Timer? _maxGateTimer;
  Completer<void>? _homeGateCompleter;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_checkTempProExpired);

    final shouldRunHomeGate = !widget.controller.isPro &&
        widget.controller.ads.enablePlatformSdk &&
        widget.controller.ads.canShowHomeTopCollapsibleBanner;

    if (shouldRunHomeGate) {
      _homeLoadingGateActive = true;
      _homeGateCompleter = Completer<void>();
      final maxMs = widget.controller.remoteConfig.homeLoadingGateMaxMs;
      _minGateTimer = Timer(const Duration(milliseconds: 1400), () {
        _minGateElapsed = true;
        _tryFinishHomeGate();
      });
      _maxGateTimer = Timer(Duration(milliseconds: maxMs), () {
        _finishHomeGate();
      });
    }

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (_homeGateCompleter != null && !_homeGateCompleter!.isCompleted) {
        await _homeGateCompleter!.future;
      }
      await _maybeShowPostOnboardingPaywall();
      await _checkTempProExpired();
      if (mounted && widget.controller.shouldRequestInAppReviewOnLaunch()) {
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        if (mounted && _isMainRouteTop) {
          await widget.controller.maybeRequestInAppReviewOnLaunch();
        }
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_routeSubscribed) {
      final route = ModalRoute.of(context);
      if (route != null) {
        appRouteObserver.subscribe(this, route);
        _routeSubscribed = true;
      }
    }
  }

  @override
  void didPushNext() {
    if (mounted && _isMainRouteTop) {
      setState(() => _isMainRouteTop = false);
    }
  }

  @override
  void didPopNext() {
    if (mounted && !_isMainRouteTop) {
      setState(() => _isMainRouteTop = true);
    }
  }

  void _onCollapsibleBannerSettled() {
    _collapsibleSettled = true;
    _tryFinishHomeGate();
  }

  void _tryFinishHomeGate() {
    if (_minGateElapsed && _collapsibleSettled) {
      _finishHomeGate();
    }
  }

  void _finishHomeGate() {
    _minGateTimer?.cancel();
    _maxGateTimer?.cancel();
    if (_homeGateCompleter != null && !_homeGateCompleter!.isCompleted) {
      _homeGateCompleter!.complete();
    }
    if (mounted && _homeLoadingGateActive) {
      setState(() => _homeLoadingGateActive = false);
    }
  }

  Future<void> _maybeShowPostOnboardingPaywall() async {
    if (!mounted) return;
    if (widget.controller.consumePendingOnboardingPaywall()) {
      await Future<void>.delayed(const Duration(milliseconds: 450));
      if (!mounted) return;
      if (!widget.controller.isPro) {
        final src = widget.controller.selectedSrcType.code;
        final days = widget.controller.daysUntilExam;
        await PaywallSheet.show(
          context,
          controller: widget.controller,
          triggerScreen: 'onboarding_auto_paywall',
          headline: '$src Sınavına $days Gün Kaldı — İlk Seferde Geç!',
        );
      }
    }
    if (!mounted) return;
    await widget.controller.requestAndSyncRemindersIfPending();
  }

  @override
  void dispose() {
    if (_routeSubscribed) {
      appRouteObserver.unsubscribe(this);
      _routeSubscribed = false;
    }
    _minGateTimer?.cancel();
    _maxGateTimer?.cancel();
    if (_homeGateCompleter != null && !_homeGateCompleter!.isCompleted) {
      _homeGateCompleter!.complete();
    }
    widget.controller.removeListener(_checkTempProExpired);
    super.dispose();
  }

  Future<void> _checkTempProExpired() async {
    if (!mounted || _showingExpiredDialog) return;
    if (!widget.controller.shouldShowTempProExpiredPrompt) return;
    _showingExpiredDialog = true;
    try {
      await RewardedProDialogs.showTempProExpired(
        context,
        controller: widget.controller,
      );
    } finally {
      _showingExpiredDialog = false;
    }
  }

  Future<void> _openVisualSigns() async {
    await widget.controller.triggerMenuInterstitial(
      placement: 'menu_visual_signs',
    );
    if (!mounted) return;
    setState(() {
      _visitedTabs.add(2);
      _summariesInitialSubTab = 1;
      _tabIndex = 2;
    });
  }

  Future<void> _onTabSelected(int idx) async {
    if (idx == _tabIndex) return;
    const tabKeys = ['home', 'mistakes', 'guide', 'profile'];
    setState(() {
      _visitedTabs.add(idx);
      if (idx == 2 && _tabIndex != 2) {
        _summariesInitialSubTab = 0;
      }
      _tabIndex = idx;
    });
    await widget.controller.triggerMenuInterstitial(
      placement: 'menu_tab_${tabKeys[idx]}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final titles = [
      'SRC e-Sınav Hazırlık',
      'Yanlışlarım & Kayıtlılar',
      'Özet, Levha & Soru Ara',
      'Profil & Ayarlar',
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(titles[_tabIndex]),
      ),
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            IndexedStack(
              index: _tabIndex,
              children: [
                Column(
                  children: [
                    Offstage(
                      offstage: !_isMainRouteTop || _tabIndex != 0,
                      child: HomeTopCollapsibleBannerSlot(
                        controller: widget.controller,
                        placement: 'home_top_collapsible',
                        revealAdWidget: !_homeLoadingGateActive,
                        onAdSettled: _onCollapsibleBannerSettled,
                      ),
                    ),
                    Expanded(
                      child: HomeTab(
                        controller: widget.controller,
                        onOpenVisualSigns: _openVisualSigns,
                      ),
                    ),
                  ],
                ),
                _visitedTabs.contains(1)
                    ? MistakesTab(controller: widget.controller)
                    : const SizedBox.shrink(),
                _visitedTabs.contains(2)
                    ? SummariesTab(
                        controller: widget.controller,
                        initialSubTab: _summariesInitialSubTab,
                      )
                    : const SizedBox.shrink(),
                _visitedTabs.contains(3)
                    ? ProfileTab(controller: widget.controller)
                    : const SizedBox.shrink(),
              ],
            ),
            if (_homeLoadingGateActive)
              Positioned.fill(
                child: ColoredBox(
                  color: Theme.of(context).scaffoldBackgroundColor,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 60,
                            height: 60,
                            decoration: BoxDecoration(
                              color: AppTheme.emerald.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: const Icon(
                              Icons.quiz_rounded,
                              color: AppTheme.emerald,
                              size: 32,
                            ),
                          ),
                          const SizedBox(height: 18),
                          const Text(
                            'Çalışma panelin hazırlanıyor...',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${widget.controller.selectedSrcType.code} güncel sorular ve günlük plan yükleniyor',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: AppTheme.textSecondary(context),
                            ),
                          ),
                          const SizedBox(height: 18),
                          const SizedBox(
                            width: 180,
                            child: LinearProgressIndicator(
                              minHeight: 5,
                              borderRadius:
                                  BorderRadius.all(Radius.circular(6)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: _onTabSelected,
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.quiz_outlined),
            selectedIcon: Icon(Icons.quiz_rounded),
            label: 'e-Sınav',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible:
                  widget.controller.activeMistakeQuestions.isNotEmpty,
              label: Text('${widget.controller.activeMistakeQuestions.length}'),
              child: const Icon(Icons.replay_circle_filled_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible:
                  widget.controller.activeMistakeQuestions.isNotEmpty,
              label: Text('${widget.controller.activeMistakeQuestions.length}'),
              child: const Icon(Icons.replay_circle_filled_rounded),
            ),
            label: 'Yanlışlarım',
          ),
          const NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            selectedIcon: Icon(Icons.menu_book_rounded),
            label: 'Rehber',
          ),
          const NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Profil',
          ),
        ],
      ),
    );
  }
}
