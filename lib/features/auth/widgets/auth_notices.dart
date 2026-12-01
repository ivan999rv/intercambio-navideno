import 'package:material_ui/material_ui.dart';

class AuthNotices extends StatelessWidget {
  const AuthNotices({this.message, this.busy = false, super.key});

  final String? message;
  final bool busy;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (busy)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: LinearProgressIndicator(
            semanticsLabel: 'Procesando solicitud',
          ),
        ),
      if (message case final text?)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Semantics(
            liveRegion: true,
            child: Text(text, textAlign: TextAlign.center),
          ),
        ),
    ],
  );
}
