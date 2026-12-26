import 'package:material_ui/material_ui.dart';

import '../state/app_controller.dart';

/// Web / non-mobile stub widgets so Flutter Web builds cleanly without `dart:io`.
class AdaptiveBannerAdSlot extends StatelessWidget {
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
  Widget build(BuildContext context) => const SizedBox.shrink();
}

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
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.onAdSettled?.call();
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class MrecBannerAdSlot extends StatelessWidget {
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
  Widget build(BuildContext context) => const SizedBox.shrink();
}
