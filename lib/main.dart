import 'package:material_ui/material_ui.dart';

import 'data/question_repository.dart';
import 'screens/main_shell.dart';
import 'screens/onboarding_screen.dart';
import 'services/firebase_bootstrap.dart';
import 'services/roas_services.dart';
import 'state/app_controller.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await FirebaseBootstrap.initialize();
  final analytics = RoasAnalyticsService();
  final controller = AppController(
    repository: QuestionRepository(),
    analytics: analytics,
    ads: AdMonetizationService(analytics),
    subscriptions: SubscriptionService(analytics),
  );
  runApp(SrcSinavApp(controller: controller));
}

class SrcSinavApp extends StatefulWidget {
  const SrcSinavApp({super.key, required this.controller});

  final AppController controller;

  @override
  State<SrcSinavApp> createState() => _SrcSinavAppState();
}

class _SrcSinavAppState extends State<SrcSinavApp> {
  @override
  void initState() {
    super.initState();
    widget.controller.initialize();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        return MaterialApp(
          title: 'SRC 1-5 & Kurye Sınav Soruları',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode:
              widget.controller.isDarkMode ? ThemeMode.dark : ThemeMode.light,
          builder: (context, child) {
            final media = MediaQuery.of(context);
            return MediaQuery(
              data: media.copyWith(
                textScaler: TextScaler.linear(widget.controller.fontScale),
              ),
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: !widget.controller.isInitialized
              ? const Scaffold(
                  body: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 14),
                        Text(
                          '620+ SRC 1-5 & Kurye soru arşivi yükleniyor...',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                )
              : !widget.controller.hasCompletedOnboarding
                  ? OnboardingScreen(controller: widget.controller)
                  : MainShell(controller: widget.controller),
        );
      },
    );
  }
}
