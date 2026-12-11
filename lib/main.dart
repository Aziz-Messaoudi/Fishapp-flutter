import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:firebase_core/firebase_core.dart';

import 'firebase_options.dart';
import 'services/alert_notification_service.dart';
import 'services/hatchery_controller.dart';
import 'views/login_screen.dart';
import 'views/main_shell.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Object? firebaseInitializationError;
  try {
    await Firebase.initializeApp(
      options: kIsWeb ? DefaultFirebaseOptions.web : null,
    );
  } catch (error) {
    firebaseInitializationError = error;
    debugPrint('Firebase indisponible: $error');
  }
  if (firebaseInitializationError == null &&
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS)) {
    try {
      await AlertNotificationService.instance.initialize();
    } catch (error) {
      debugPrint('Notifications non initialisées: $error');
    }
  }
  final controller = HatcheryController();
  await controller.initialize();
  if (firebaseInitializationError != null) {
    controller.initializationError = firebaseInitializationError.toString();
  }
  runApp(SmartHatcheryApp(controller: controller));
}

class SmartHatcheryApp extends StatefulWidget {
  final HatcheryController controller;
  const SmartHatcheryApp({super.key, required this.controller});

  @override
  State<SmartHatcheryApp> createState() => _SmartHatcheryAppState();
}

class _SmartHatcheryAppState extends State<SmartHatcheryApp> {
  HatcheryController get _controller => widget.controller;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        return MaterialApp(
          title: 'Smart Hatchery Pro',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF0369A1),
            ),
            useMaterial3: true,
          ),
          home: _controller.initializationError != null
              ? Scaffold(
                  body: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Impossible d\'initialiser Firebase.\n'
                        '${_controller.initializationError}',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                )
              : _controller.currentUser == null
              ? LoginScreen(controller: _controller)
              : MainShell(controller: _controller),
        );
      },
    );
  }
}
