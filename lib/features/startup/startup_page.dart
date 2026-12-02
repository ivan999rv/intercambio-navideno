import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../shared/widgets/brand_header.dart';
import '../../shared/widgets/centered_content.dart';
import '../auth/controllers/auth_controller.dart';
import '../auth/screens/auth_flow.dart';
import '../groups/repositories/workspace_repository.dart';
import '../invitations/services/invitation_platform.dart';
import '../invitations/services/pending_invitation.dart';
import '../welcome/welcome_animation.dart';

class StartupPage extends StatefulWidget {
  const StartupPage({
    required this.initialize,
    required this.createSession,
    this.createWorkspace,
    this.initialInvitationUri,
    this.loadInitialInvitation,
    this.invitationStore,
    super.key,
  });

  final Future<void> Function() initialize;
  final AuthController Function() createSession;
  final WorkspaceRepository? Function()? createWorkspace;
  final Uri? initialInvitationUri;
  final Future<Uri?> Function()? loadInitialInvitation;
  final PendingInvitationStore? invitationStore;

  @override
  State<StartupPage> createState() => _StartupPageState();
}

class _StartupPageState extends State<StartupPage> {
  late Future<void> _startup;
  AuthController? _session;
  WorkspaceRepository? _workspace;
  late final PendingInvitationController _pendingInvitation;
  late final Future<void> _invitationReady;
  late final void Function() _stopWatching;
  bool _welcomeComplete = false;
  bool _skipWelcome = false;

  @override
  void initState() {
    super.initState();
    _pendingInvitation = PendingInvitationController(widget.invitationStore)
      ..addListener(_bindInvitation);
    _stopWatching = watchInvitationLinks(
      (uri) => unawaited(_pendingInvitation.capture(uri)),
    );
    _invitationReady = _prepareInvitation();
    _startup = _initialize();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _skipWelcome = MediaQuery.disableAnimationsOf(context) || _skipWelcome;
  }

  Future<void> _prepareInvitation() async {
    final initial =
        widget.initialInvitationUri ??
        await widget.loadInitialInvitation?.call();
    await _pendingInvitation.restored;
    if (initial != null) await _pendingInvitation.capture(initial);
  }

  void _bindInvitation() {
    final session = _session;
    if (session != null &&
        (session.stage == AuthStage.verification ||
            session.stage == AuthStage.signedIn)) {
      _pendingInvitation.bind(session.user!.uid);
    }
  }

  void _finishWelcome() {
    setState(() => _welcomeComplete = true);
  }

  Future<void> _initialize() async {
    await Future.wait([widget.initialize(), _invitationReady]);
    if (!mounted) return;
    _workspace = widget.createWorkspace?.call();
    _session = widget.createSession()..addListener(_bindInvitation);
    _bindInvitation();
  }

  @override
  void dispose() {
    _stopWatching();
    _pendingInvitation.dispose();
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
        return AuthFlow(
          controller: _session!,
          workspace: _workspace,
          pendingInvitation: _pendingInvitation,
          key: const ValueKey('auth'),
        );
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
