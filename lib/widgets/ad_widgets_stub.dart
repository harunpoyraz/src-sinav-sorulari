import 'package:material_ui/material_ui.dart';

import '../state/app_controller.dart';

/// Web / non-mobile stub widgets so Flutter Web builds cleanly without `dart:io`.
class AdaptiveBannerAdSlot extends StatelessWidget {
  const AdaptiveBannerAdSlot({
    super.key,
    required this.controller,
    required this.placement,
  });

  final AppController controller;
  final String placement;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

enum NativeCardSize { compact, medium }

class InlineNativeAdCard extends StatelessWidget {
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
  Widget build(BuildContext context) => const SizedBox.shrink();
}
