import 'package:material_ui/material_ui.dart';

import 'data/question_repository.dart';
import 'screens/main_shell.dart';
import 'screens/onboarding_screen.dart';
import 'services/firebase_bootstrap.dart';
import 'services/remote_monetization_config.dart';
import 'services/roas_services.dart';
import 'state/app_controller.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await FirebaseBootstrap.initialize();
  final remoteConfig = RemoteMonetizationConfig();
  final analytics = RoasAnalyticsService();
  final controller = AppController(
    repository: QuestionRepository(),
    analytics: analytics,
    remoteConfig: remoteConfig,
    ads: AdMonetizationService(analytics, config: remoteConfig),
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

class _SrcSinavAppState extends State<SrcSinavApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.initialize();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      widget.controller.ads.onAppBackgrounded();
    } else if (state == AppLifecycleState.resumed) {
      if (widget.controller.isInitialized &&
          widget.controller.hasCompletedOnboarding) {
        widget.controller.ads.onAppResumed(isPro: widget.controller.isPro);
      }
    }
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
