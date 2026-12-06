import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';
import 'root_nav.dart';
import 'screens/welcome_screen.dart';
import 'services/prefs_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.dark,
  ));

  // Decide before the first frame so there is no flash of the wrong screen.
  final onboarded = await PrefsService.instance.isOnboardingDone();

  runApp(GainTrackApp(showWelcome: !onboarded));
}

class GainTrackApp extends StatelessWidget {
  final bool showWelcome;
  const GainTrackApp({super.key, this.showWelcome = false});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GainTrack',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: showWelcome ? const WelcomeScreen() : const RootNav(),
    );
  }
}