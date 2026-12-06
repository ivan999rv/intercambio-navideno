import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';

class AuthNotices extends StatelessWidget {
  const AuthNotices({
    this.message,
    this.busy = false,
    this.informational = false,
    super.key,
  });

  final String? message;
  final bool busy;
  final bool informational;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (busy)
        const Padding(
          padding: EdgeInsets.only(bottom: TocoSpace.lg),
          child: LinearProgressIndicator(
            semanticsLabel: 'Procesando solicitud',
          ),
        ),
      if (message case final text?)
        Padding(
          padding: const EdgeInsets.only(bottom: TocoSpace.lg),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: informational
                  ? TocoPalette.goldSoft
                  : TocoPalette.cherrySoft,
              borderRadius: BorderRadius.circular(TocoRadius.control),
            ),
            child: Padding(
              padding: const EdgeInsets.all(TocoSpace.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    informational ? Icons.info_outline : Icons.error_outline,
                    color: informational
                        ? TocoPalette.goldInk
                        : TocoPalette.error,
                    size: 20,
                  ),
                  const SizedBox(width: TocoSpace.sm),
                  Expanded(
                    child: Semantics(liveRegion: true, child: Text(text)),
                  ),
                ],
              ),
            ),
          ),
        ),
    ],
  );
}
