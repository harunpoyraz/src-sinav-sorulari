import 'package:material_ui/material_ui.dart';

import '../state/app_controller.dart';
import 'home_tab.dart';
import 'mistakes_tab.dart';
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

    return Scaffold(
      appBar: AppBar(
        title: Text(titles[_tabIndex]),
      ),
      body: SafeArea(child: pages[_tabIndex]),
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
