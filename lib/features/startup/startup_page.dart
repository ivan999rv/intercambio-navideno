import 'package:material_ui/material_ui.dart';

import '../../shared/widgets/brand_header.dart';

class StartupPage extends StatefulWidget {
  const StartupPage({required this.initialize, super.key});

  final Future<void> Function() initialize;

  @override
  State<StartupPage> createState() => _StartupPageState();
}

class _StartupPageState extends State<StartupPage> {
  late Future<void> _startup;

  @override
  void initState() {
    super.initState();
    _startup = Future<void>.sync(widget.initialize);
  }

  void _retry() {
    setState(() {
      _startup = Future<void>.sync(widget.initialize);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const BrandHeader(),
                        FutureBuilder<void>(
                          future: _startup,
                          builder: (context, snapshot) {
                            if (snapshot.connectionState !=
                                ConnectionState.done) {
                              return Padding(
                                padding: const EdgeInsets.only(top: 32),
                                child: CircularProgressIndicator(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .secondary,
                                  semanticsLabel: 'Iniciando Tocó',
                                ),
                              );
                            }
                            if (!snapshot.hasError) {
                              return const SizedBox.shrink();
                            }
                            return Padding(
                              padding: const EdgeInsets.only(top: 32),
                              child: Column(
                                children: [
                                  Semantics(
                                    liveRegion: true,
                                    child: Text(
                                      'No se pudo iniciar Tocó.',
                                      textAlign: TextAlign.center,
                                      style: Theme.of(context)
                                          .textTheme
                                          .headlineSmall,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  FilledButton(
                                    onPressed: _retry,
                                    child: const Text('Reintentar'),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
