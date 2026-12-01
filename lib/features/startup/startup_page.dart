import 'package:material_ui/material_ui.dart';

import '../../shared/widgets/brand_header.dart';
import '../../shared/widgets/centered_content.dart';
import '../auth/controllers/auth_controller.dart';
import '../auth/screens/auth_flow.dart';
import '../welcome/welcome_animation.dart';

class StartupPage extends StatefulWidget {
  const StartupPage({
    required this.initialize,
    required this.createSession,
    super.key,
  });

  final Future<void> Function() initialize;
  final AuthController Function() createSession;

  @override
  State<StartupPage> createState() => _StartupPageState();
}

class _StartupPageState extends State<StartupPage> {
  late Future<void> _startup;
  AuthController? _session;
  bool _welcomeComplete = false;
  bool _skipWelcome = false;

  @override
  void initState() {
    super.initState();
    _startup = _initialize();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _skipWelcome = MediaQuery.disableAnimationsOf(context) || _skipWelcome;
  }

  void _finishWelcome() {
    setState(() => _welcomeComplete = true);
  }

  Future<void> _initialize() async {
    await widget.initialize();
    if (mounted) _session = widget.createSession();
  }

  @override
  void dispose() {
    _session?.dispose();
    super.dispose();
  }

  void _retry() {
    setState(() {
      _skipWelcome = true;
      _startup = _initialize();
    });
  }

  Widget _content(AsyncSnapshot<void> snapshot) {
    if (snapshot.connectionState == ConnectionState.done) {
      if (snapshot.hasError) {
        return CenteredContent(
          key: const ValueKey('startup-error'),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const BrandHeader(),
              const SizedBox(height: 32),
              Semantics(
                liveRegion: true,
                child: Text(
                  'No se pudo iniciar Tocó.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: _retry, child: const Text('Reintentar')),
            ],
          ),
        );
      }

      if (_welcomeComplete || _skipWelcome) {
        return AuthFlow(controller: _session!, key: const ValueKey('auth'));
      }
    }

    if (_skipWelcome) {
      return CenteredContent(
        key: const ValueKey('startup-wait'),
        child: Semantics(label: 'Iniciando Tocó', child: const BrandHeader()),
      );
    }

    return WelcomeAnimation(
      key: const ValueKey('welcome'),
      onComplete: _finishWelcome,
    );
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Scaffold(
      body: SafeArea(
        child: FutureBuilder<void>(
          future: _startup,
          builder: (context, snapshot) {
            final content = _content(snapshot);
            if (reduceMotion) return content;

            return AnimatedSwitcher(
              duration: WelcomeAnimation.transitionDuration,
              switchInCurve: Curves.easeInOut,
              switchOutCurve: Curves.easeInOut,
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.center,
                children: [
                  for (final child in [...previous, ?current])
                    IgnorePointer(
                      key: child.key,
                      ignoring: child != current,
                      child: ExcludeSemantics(
                        excluding: child != current,
                        child: child,
                      ),
                    ),
                ],
              ),
              child: content,
            );
          },
        ),
      ),
    );
  }
}
