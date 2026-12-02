import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'screens/app_shell.dart';
import 'screens/login_screen.dart';
import 'state/session_controller.dart';
import 'theme/app_theme.dart';
import 'widgets/brand_logo.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  runApp(const QingzhouDeckApp());
}

class QingzhouDeckApp extends StatefulWidget {
  const QingzhouDeckApp({super.key, this.session});

  final SessionController? session;

  @override
  State<QingzhouDeckApp> createState() => _QingzhouDeckAppState();
}

class _QingzhouDeckAppState extends State<QingzhouDeckApp> {
  late final SessionController _session;
  late final bool _ownsSession;

  @override
  void initState() {
    super.initState();
    _ownsSession = widget.session == null;
    _session = widget.session ?? SessionController();
    _session.init();
  }

  @override
  void dispose() {
    if (_ownsSession) {
      _session.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '轻舟影院 · Qingzhou Deck',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: ListenableBuilder(
        listenable: _session,
        builder: (context, _) {
          if (!_session.initialized || _session.isRestoring) {
            return const _SplashScreen();
          }
          if (!_session.isAuthenticated) {
            return LoginScreen(session: _session);
          }
          return AppShell(session: _session);
        },
      ),
    );
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const BrandLogo(size: 72, borderRadius: 20),
            const SizedBox(height: 18),
            const Text(
              '轻舟影院',
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
          ],
        ),
      ),
    );
  }
}
