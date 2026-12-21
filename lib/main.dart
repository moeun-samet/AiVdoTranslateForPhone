import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'providers/translation_provider.dart';
import 'services/background_task_service.dart';
import 'services/error_log_service.dart';
import 'theme/app_theme.dart';
import 'views/home_screen.dart';
import 'views/license_gate_screen.dart';
import 'widgets/liquid_glass.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await BackgroundTaskService.instance.initialize();
  FlutterError.onError = (details) {
    ErrorLogService.instance.record('Flutter', details.exceptionAsString());
    FlutterError.presentError(details);
  };
  PlatformDispatcher.instance.onError = (error, _) {
    ErrorLogService.instance.record('Async', error);
    return false;
  };
  // Cap decoded image cache to 32MB so low-RAM phones stay smooth & avoid OOM
  PaintingBinding.instance.imageCache.maximumSizeBytes = 32 << 20;
  PaintingBinding.instance.imageCache.maximumSize = 80;
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => TranslationProvider()),
      ],
      child: Consumer<TranslationProvider>(
        builder: (context, provider, _) => MaterialApp(
          title: 'AI Video Translator',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: provider.isDarkMode ? ThemeMode.dark : ThemeMode.light,
          home: const _AppGate(),
        ),
      ),
    );
  }
}

class _AppGate extends StatelessWidget {
  const _AppGate();

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<TranslationProvider>(context);

    if (!provider.initialized) {
      return const _AnimatedSplashScreen();
    }

    if (!provider.licenseStatus.isValid) {
      return const LicenseGateScreen();
    }

    return const HomeScreen();
  }
}

class _AnimatedSplashScreen extends StatefulWidget {
  const _AnimatedSplashScreen();

  @override
  State<_AnimatedSplashScreen> createState() => _AnimatedSplashScreenState();
}

class _AnimatedSplashScreenState extends State<_AnimatedSplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _bounce;
  late final Animation<double> _fade;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
    _bounce = Tween<double>(begin: 0.94, end: 1.05).animate(
      CurvedAnimation(parent: _ctrl, curve: Curves.easeInOutSine),
    );
    _fade = Tween<double>(begin: 0.78, end: 1.0).animate(
      CurvedAnimation(parent: _ctrl, curve: Curves.easeInOutSine),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LiquidBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ScaleTransition(
                scale: _bounce,
                child: FadeTransition(
                  opacity: _fade,
                  child: LiquidGlassCard(
                    borderRadius: 28,
                    padding: const EdgeInsets.all(10),
                    tintColor: AppTheme.primary,
                    rimColor: AppTheme.primary,
                    glowing: true,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Image.asset(
                        'assets/app_icon.png',
                        width: 76,
                        height: 76,
                        cacheWidth: 152,
                        cacheHeight: 152,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'AI Video Translator',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                  color: Theme.of(context).brightness == Brightness.light
                      ? const Color(0xFF0F172A)
                      : Colors.white,
                ),
              ),
              const SizedBox(height: 14),
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.4, color: AppTheme.primary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
