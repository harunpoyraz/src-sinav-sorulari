import 'package:material_ui/material_ui.dart';

import '../state/app_controller.dart';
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

class _MainShellState extends State<MainShell> {
  int _tabIndex = 0;
  int _summariesInitialSubTab = 0;
  bool _showingExpiredDialog = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_checkTempProExpired);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _maybeShowPostOnboardingPaywall();
      await _checkTempProExpired();
    });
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

  void _openVisualSigns() {
    setState(() {
      _summariesInitialSubTab = 1;
      _tabIndex = 2;
    });
  }

  @override
  Widget build(BuildContext context) {
    final titles = [
      'SRC e-Sınav Hazırlık',
      'Yanlışlarım & Kayıtlılar',
      'Özet, Levha & Soru Ara',
      'Profil & Ayarlar',
    ];

    final pages = [
      HomeTab(
        controller: widget.controller,
        onOpenVisualSigns: _openVisualSigns,
      ),
      MistakesTab(controller: widget.controller),
      SummariesTab(
        controller: widget.controller,
        initialSubTab: _summariesInitialSubTab,
      ),
      ProfileTab(controller: widget.controller),
    ];

    // Keep ProfileTab clean; display bottom Adaptive/Collapsible banner on study tabs
    final showBottomBanner = _tabIndex != 3;

    return Scaffold(
      appBar: AppBar(
        title: Text(titles[_tabIndex]),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(child: pages[_tabIndex]),
            if (showBottomBanner)
              AdaptiveBannerAdSlot(
                controller: widget.controller,
                placement: 'main_shell_bottom',
              ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) => setState(() {
          if (idx == 2 && _tabIndex != 2) {
            _summariesInitialSubTab = 0;
          }
          _tabIndex = idx;
        }),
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
